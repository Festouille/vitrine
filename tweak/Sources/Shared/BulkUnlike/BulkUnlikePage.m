// Bulk Unlike UI: dark modal manager for removing tracks from Liked Songs in bulk,
// either grouped by artist (with one-tap full-artist selection and per-artist track drill-down)
// or by individual track selection, with live search, confirmation, and batched progress.
#import "Core/SGCore.h"
#import "Settings/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "BulkUnlike.h"

typedef NS_ENUM(NSInteger, SGBulkUnlikeMode) {
    SGBulkUnlikeModeArtists = 0,
    SGBulkUnlikeModeSongs = 1,
};

static NSString *songCountText(NSUInteger count) {
    return [NSString stringWithFormat:count == 1 ? SGL(@"%lu song") : SGL(@"%lu songs"), (unsigned long)count];
}

static NSString *removeButtonTitle(NSUInteger count) {
    if (count == 0) return SGL(@"Select songs to remove");
    return [NSString stringWithFormat:count == 1 ? SGL(@"Remove %lu song") : SGL(@"Remove %lu songs"), (unsigned long)count];
}

static void fillSelectionCell(UITableViewCell *cell, NSString *title, NSString *subtitle, NSInteger state) {
    // state: 0 = none, 1 = partial, 2 = all
    NSString *symbolName = state == 2 ? @"checkmark.circle.fill" : (state == 1 ? @"minus.circle.fill" : @"circle");
    UIColor *tint = state == 2 ? SGRed() : (state == 1 ? UIColor.systemOrangeColor : SGGrey());
    SGFillLiteralCell(cell, title, subtitle, nil, symbolName);
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    content.image = [UIImage systemImageNamed:symbolName
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium]];
    content.imageProperties.tintColor = tint;
    cell.contentConfiguration = content;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
}

#pragma mark - Artist drill-down controller

@interface SGBulkUnlikeArtistTracksController : UITableViewController
@property (nonatomic, readonly) NSString *artistKey;
- (instancetype)initWithGroup:(SGLikedArtistGroup *)group
                  selectedIDs:(NSMutableSet<NSString *> *)selectedIDs
                    onChanged:(dispatch_block_t)onChanged;
- (void)updateGroup:(SGLikedArtistGroup *)group;
@end

@implementation SGBulkUnlikeArtistTracksController {
    SGLikedArtistGroup *_group;
    NSMutableSet<NSString *> *_selectedIDs;
    dispatch_block_t _onChanged;
}

- (instancetype)initWithGroup:(SGLikedArtistGroup *)group
                  selectedIDs:(NSMutableSet<NSString *> *)selectedIDs
                    onChanged:(dispatch_block_t)onChanged {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _group = group;
    _selectedIDs = selectedIDs;
    _onChanged = [onChanged copy];
    self.title = group.artistName;
    return self;
}

- (NSString *)artistKey {
    return _group.artistKey;
}

- (void)updateGroup:(SGLikedArtistGroup *)group {
    if (!group) return;
    _group = group;
    self.title = group.artistName;
    if (self.isViewLoaded) {
        [self updateToggleAllButton];
        [self.tableView reloadData];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.backgroundColor = SGPageBackground();
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.1];
    self.tableView.sectionHeaderTopPadding = 8;
    [self updateToggleAllButton];
}

- (BOOL)allSelected {
    if (!_group.tracks.count) return NO;
    for (SGLikedTrack *track in _group.tracks) {
        if (![_selectedIDs containsObject:track.trackID]) return NO;
    }
    return YES;
}

- (void)updateToggleAllButton {
    NSString *title = [self allSelected] ? SGL(@"Clear") : SGL(@"Select all");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:title
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(toggleAll)];
}

- (void)toggleAll {
    BOOL select = ![self allSelected];
    for (SGLikedTrack *track in _group.tracks) {
        if (select) [_selectedIDs addObject:track.trackID];
        else [_selectedIDs removeObject:track.trackID];
    }
    [self updateToggleAllButton];
    [self.tableView reloadData];
    if (_onChanged) _onChanged();
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_group.tracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = SGDequeueCell(tableView, @"artist-track");
    SGLikedTrack *track = _group.tracks[(NSUInteger)indexPath.row];
    BOOL selected = [_selectedIDs containsObject:track.trackID];
    NSString *sub = track.albumName.length
        ? [NSString stringWithFormat:@"%@ · %@", track.artistDisplay, track.albumName]
        : track.artistDisplay;
    fillSelectionCell(cell, track.title, sub, selected ? 2 : 0);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SGLikedTrack *track = _group.tracks[(NSUInteger)indexPath.row];
    if ([_selectedIDs containsObject:track.trackID]) [_selectedIDs removeObject:track.trackID];
    else [_selectedIDs addObject:track.trackID];
    [self updateToggleAllButton];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    if (_onChanged) _onChanged();
}

@end

#pragma mark - Main Bulk Unlike Manager

@interface SGBulkUnlikeManagerController : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
- (instancetype)initWithBackend:(id<SGBulkUnlikeBackend>)backend;
@end

@implementation SGBulkUnlikeManagerController {
    id<SGBulkUnlikeBackend> _backend;
    SGBulkUnlikeMode _mode;
    NSString *_searchQuery;

    NSMutableArray<SGLikedTrack *> *_allTracks;
    NSArray<SGLikedArtistGroup *> *_allArtists;
    NSArray<SGLikedTrack *> *_filteredTracks;
    NSArray<SGLikedArtistGroup *> *_filteredArtists;
    NSMutableSet<NSString *> *_selectedIDs;

    BOOL _loading;
    BOOL _removing;
    NSUInteger _fetchTotal;
    NSString *_errorMessage;
    NSString *_statusBannerText;
    BOOL _statusBannerIsError;

    UISegmentedControl *_modeControl;
    UISearchBar *_searchBar;
    UILabel *_summaryLabel;
    UIButton *_selectAllButton;
    UIButton *_clearButton;
    UILabel *_bannerLabel;
    UITableView *_tableView;
    UIView *_bottomBar;
    UIButton *_removeButton;
    UIButton *_cancelActionButton;
    UIActivityIndicatorView *_spinner;
    UILabel *_emptyLabel;
    UIButton *_retryButton;
    NSLayoutConstraint *_bannerHeight;
}

- (instancetype)initWithBackend:(id<SGBulkUnlikeBackend>)backend {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _backend = backend ?: SGBulkUnlikeLiveBackend();
    _allTracks = [NSMutableArray array];
    _allArtists = @[];
    _filteredTracks = @[];
    _filteredArtists = @[];
    _selectedIDs = [NSMutableSet set];
    _searchQuery = @"";
    self.title = SGL(@"Bulk unlike");
    return self;
}

- (void)dealloc {
    [_backend cancelFetch];
    [_backend cancelRemoval];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = SGPageBackground();

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"Close")
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                           target:self
                                                                                           action:@selector(refreshTapped)];

    [self buildControls];
    [self buildTableAndBottomBar];
    [self updateUIState];
    [self startFetch];
}

- (void)buildControls {
    _modeControl = [[UISegmentedControl alloc] initWithItems:@[SGL(@"By artist"), SGL(@"Songs")]];
    _modeControl.selectedSegmentIndex = SGBulkUnlikeModeArtists;
    _modeControl.translatesAutoresizingMaskIntoConstraints = NO;
    [_modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];

    _searchBar = [[UISearchBar alloc] init];
    _searchBar.searchBarStyle = UISearchBarStyleMinimal;
    _searchBar.barStyle = UIBarStyleBlack;
    _searchBar.delegate = self;
    _searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    _searchBar.placeholder = SGL(@"Search artists…");
    _searchBar.returnKeyType = UIReturnKeyDone;

    _summaryLabel = [[UILabel alloc] init];
    _summaryLabel.font = SGSubtitleFont();
    _summaryLabel.textColor = SGGrey();
    _summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;

    _selectAllButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _selectAllButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [_selectAllButton setTitle:SGL(@"Select all") forState:UIControlStateNormal];
    [_selectAllButton setTitleColor:SGGreen() forState:UIControlStateNormal];
    _selectAllButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_selectAllButton addTarget:self action:@selector(selectAllVisibleTapped) forControlEvents:UIControlEventTouchUpInside];

    _clearButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _clearButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [_clearButton setTitle:SGL(@"Clear") forState:UIControlStateNormal];
    [_clearButton setTitleColor:SGGrey() forState:UIControlStateNormal];
    _clearButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_clearButton addTarget:self action:@selector(clearSelectionTapped) forControlEvents:UIControlEventTouchUpInside];

    _bannerLabel = [[UILabel alloc] init];
    _bannerLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _bannerLabel.textColor = UIColor.whiteColor;
    _bannerLabel.textAlignment = NSTextAlignmentCenter;
    _bannerLabel.numberOfLines = 2;
    _bannerLabel.layer.cornerRadius = 8;
    _bannerLabel.clipsToBounds = YES;
    _bannerLabel.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:_modeControl];
    [self.view addSubview:_searchBar];
    [self.view addSubview:_summaryLabel];
    [self.view addSubview:_selectAllButton];
    [self.view addSubview:_clearButton];
    [self.view addSubview:_bannerLabel];

    _bannerHeight = [_bannerLabel.heightAnchor constraintEqualToConstant:0];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_modeControl.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_modeControl.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [_modeControl.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [_searchBar.topAnchor constraintEqualToAnchor:_modeControl.bottomAnchor constant:4],
        [_searchBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:8],
        [_searchBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],

        [_summaryLabel.topAnchor constraintEqualToAnchor:_searchBar.bottomAnchor constant:2],
        [_summaryLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [_summaryLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_selectAllButton.leadingAnchor constant:-8],

        [_clearButton.centerYAnchor constraintEqualToAnchor:_summaryLabel.centerYAnchor],
        [_clearButton.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],

        [_selectAllButton.centerYAnchor constraintEqualToAnchor:_summaryLabel.centerYAnchor],
        [_selectAllButton.trailingAnchor constraintEqualToAnchor:_clearButton.leadingAnchor constant:-14],

        [_bannerLabel.topAnchor constraintEqualToAnchor:_summaryLabel.bottomAnchor constant:6],
        [_bannerLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [_bannerLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        _bannerHeight,
    ]];
}

- (void)buildTableAndBottomBar {
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.backgroundColor = SGPageBackground();
    _tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.1];
    _tableView.sectionHeaderTopPadding = 6;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _spinner.color = UIColor.whiteColor;
    _spinner.hidesWhenStopped = YES;
    _spinner.translatesAutoresizingMaskIntoConstraints = NO;

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.font = SGTitleFont();
    _emptyLabel.textColor = SGGrey();
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;

    _retryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _retryButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [_retryButton setTitle:SGL(@"Try again") forState:UIControlStateNormal];
    [_retryButton setTitleColor:SGGreen() forState:UIControlStateNormal];
    _retryButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_retryButton addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];

    _bottomBar = [[UIView alloc] init];
    _bottomBar.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    _bottomBar.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *hairline = [[UIView alloc] init];
    hairline.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    hairline.translatesAutoresizingMaskIntoConstraints = NO;
    [_bottomBar addSubview:hairline];

    _removeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _removeButton.accessibilityIdentifier = @"Vitrine.BulkUnlike.RemoveButton";
    _removeButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [_removeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [_removeButton setTitleColor:[UIColor colorWithWhite:1 alpha:0.45] forState:UIControlStateDisabled];
    _removeButton.layer.cornerRadius = 24;
    _removeButton.clipsToBounds = YES;
    _removeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_removeButton addTarget:self action:@selector(removeTapped) forControlEvents:UIControlEventTouchUpInside];

    _cancelActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _cancelActionButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [_cancelActionButton setTitle:SGL(@"Stop") forState:UIControlStateNormal];
    [_cancelActionButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _cancelActionButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    _cancelActionButton.layer.cornerRadius = 18;
    _cancelActionButton.clipsToBounds = YES;
    _cancelActionButton.hidden = YES;
    _cancelActionButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_cancelActionButton addTarget:self action:@selector(stopActiveOperationTapped) forControlEvents:UIControlEventTouchUpInside];

    [_bottomBar addSubview:_removeButton];
    [_bottomBar addSubview:_cancelActionButton];

    [self.view addSubview:_tableView];
    [self.view addSubview:_spinner];
    [self.view addSubview:_emptyLabel];
    [self.view addSubview:_retryButton];
    [self.view addSubview:_bottomBar];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_tableView.topAnchor constraintEqualToAnchor:_bannerLabel.bottomAnchor constant:4],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:_bottomBar.topAnchor],

        [_spinner.centerXAnchor constraintEqualToAnchor:_tableView.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:_tableView.centerYAnchor constant:-28],

        [_emptyLabel.topAnchor constraintEqualToAnchor:_spinner.bottomAnchor constant:12],
        [_emptyLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [_emptyLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],

        [_retryButton.topAnchor constraintEqualToAnchor:_emptyLabel.bottomAnchor constant:10],
        [_retryButton.centerXAnchor constraintEqualToAnchor:_tableView.centerXAnchor],

        [_bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_bottomBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [hairline.topAnchor constraintEqualToAnchor:_bottomBar.topAnchor],
        [hairline.leadingAnchor constraintEqualToAnchor:_bottomBar.leadingAnchor],
        [hairline.trailingAnchor constraintEqualToAnchor:_bottomBar.trailingAnchor],
        [hairline.heightAnchor constraintEqualToConstant:0.5],

        [_removeButton.topAnchor constraintEqualToAnchor:_bottomBar.topAnchor constant:12],
        [_removeButton.leadingAnchor constraintEqualToAnchor:_bottomBar.leadingAnchor constant:16],
        [_removeButton.trailingAnchor constraintEqualToAnchor:_bottomBar.trailingAnchor constant:-16],
        [_removeButton.heightAnchor constraintEqualToConstant:48],
        [_removeButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],

        [_cancelActionButton.centerYAnchor constraintEqualToAnchor:_removeButton.centerYAnchor],
        [_cancelActionButton.trailingAnchor constraintEqualToAnchor:_removeButton.trailingAnchor constant:-8],
        [_cancelActionButton.heightAnchor constraintEqualToConstant:36],
        [_cancelActionButton.widthAnchor constraintGreaterThanOrEqualToConstant:64],
    ]];
}

#pragma mark - Data & Filtering

- (void)rebuildDerivedLists {
    _allArtists = SGBulkUnlikeGroupByArtist(_allTracks);
    _filteredTracks = SGBulkUnlikeFilterTracks(_allTracks, _searchQuery);
    _filteredArtists = SGBulkUnlikeFilterArtists(_allArtists, _searchQuery);
    UIViewController *top = self.navigationController.topViewController;
    if ([top isKindOfClass:SGBulkUnlikeArtistTracksController.class]) {
        SGBulkUnlikeArtistTracksController *detail = (SGBulkUnlikeArtistTracksController *)top;
        for (SGLikedArtistGroup *group in _allArtists) {
            if ([group.artistKey isEqualToString:detail.artistKey]) {
                [detail updateGroup:group];
                break;
            }
        }
    }
}

- (void)startFetch {
    if (_removing) return;
    _loading = YES;
    _fetchTotal = 0;
    _errorMessage = nil;
    [_allTracks removeAllObjects];
    [_selectedIDs removeAllObjects];
    [self rebuildDerivedLists];
    [self updateUIState];
    [_tableView reloadData];

    __weak typeof(self) weakSelf = self;
    [_backend fetchLikedTracksWithProgress:^(NSArray<SGLikedTrack *> *tracksSoFar, NSUInteger total) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_fetchTotal = total;
        [strongSelf->_allTracks setArray:tracksSoFar];
        [strongSelf rebuildDerivedLists];
        [strongSelf updateUIState];
        [strongSelf->_tableView reloadData];
    } completion:^(NSArray<SGLikedTrack *> *tracks, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_loading = NO;
        if (tracks) [strongSelf->_allTracks setArray:tracks];
        strongSelf->_errorMessage = error;
        [strongSelf rebuildDerivedLists];
        if (error && strongSelf->_allTracks.count) {
            [strongSelf showBanner:SGL(error) isError:YES autoHide:NO];
        }
        [strongSelf updateUIState];
        [strongSelf->_tableView reloadData];
    }];
}

- (void)showBanner:(NSString *)text isError:(BOOL)isError autoHide:(BOOL)autoHide {
    _statusBannerText = text;
    _statusBannerIsError = isError;
    _bannerLabel.text = text;
    _bannerLabel.backgroundColor = isError
        ? [SGRed() colorWithAlphaComponent:0.85]
        : [SGGreen() colorWithAlphaComponent:0.85];
    _bannerHeight.constant = text.length ? 32 : 0;
    [self.view layoutIfNeeded];

    if (autoHide && text.length) {
        NSString *captured = text;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if ([self->_statusBannerText isEqualToString:captured]) {
                [self showBanner:nil isError:NO autoHide:NO];
            }
        });
    }
}

- (void)updateUIState {
    NSUInteger trackCount = _allTracks.count;
    NSUInteger artistCount = _allArtists.count;
    NSUInteger selectedCount = _selectedIDs.count;

    if (_loading) {
        _summaryLabel.text = _fetchTotal > 0
            ? [NSString stringWithFormat:SGL(@"Loading %lu / %lu…"), (unsigned long)trackCount, (unsigned long)_fetchTotal]
            : SGL(@"Loading Liked Songs…");
    } else if (selectedCount > 0) {
        _summaryLabel.text = [NSString stringWithFormat:SGL(@"%lu selected · %@"),
                              (unsigned long)selectedCount, songCountText(trackCount)];
    } else {
        _summaryLabel.text = [NSString stringWithFormat:@"%@ · %lu %@",
                              songCountText(trackCount), (unsigned long)artistCount,
                              artistCount == 1 ? SGL(@"artist") : SGL(@"artists")];
    }

    _selectAllButton.enabled = !_removing && trackCount > 0;
    _clearButton.enabled = !_removing && selectedCount > 0;
    _clearButton.alpha = _clearButton.enabled ? 1.0 : 0.35;
    _selectAllButton.alpha = _selectAllButton.enabled ? 1.0 : 0.35;
    self.navigationItem.rightBarButtonItem.enabled = !_loading && !_removing;

    BOOL showEmpty = (_mode == SGBulkUnlikeModeArtists ? _filteredArtists.count == 0 : _filteredTracks.count == 0);
    if (_loading && trackCount == 0) {
        [_spinner startAnimating];
        _emptyLabel.hidden = NO;
        _emptyLabel.text = SGL(@"Loading Liked Songs…");
        _retryButton.hidden = YES;
    } else if (showEmpty) {
        [_spinner stopAnimating];
        _emptyLabel.hidden = NO;
        if (_errorMessage.length && trackCount == 0) {
            _emptyLabel.text = SGL(_errorMessage);
            _retryButton.hidden = NO;
        } else if (_searchQuery.length > 0) {
            _emptyLabel.text = SGL(@"No matches");
            _retryButton.hidden = YES;
        } else {
            _emptyLabel.text = SGL(@"No Liked Songs found");
            _retryButton.hidden = YES;
        }
    } else {
        [_spinner stopAnimating];
        _emptyLabel.hidden = YES;
        _retryButton.hidden = YES;
    }

    if (_removing) {
        _removeButton.enabled = NO;
        _removeButton.backgroundColor = [SGRed() colorWithAlphaComponent:0.55];
        _cancelActionButton.hidden = NO;
    } else if (_loading && trackCount > 0) {
        _removeButton.enabled = NO;
        _removeButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        [_removeButton setTitle:_summaryLabel.text forState:UIControlStateNormal];
        _cancelActionButton.hidden = NO;
    } else {
        _cancelActionButton.hidden = YES;
        _removeButton.enabled = selectedCount > 0;
        _removeButton.backgroundColor = selectedCount > 0 ? SGRed() : [UIColor colorWithWhite:1 alpha:0.12];
        [_removeButton setTitle:removeButtonTitle(selectedCount) forState:UIControlStateNormal];
    }
}

#pragma mark - Actions

- (void)closeTapped {
    [_backend cancelFetch];
    [_backend cancelRemoval];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)refreshTapped {
    [self showBanner:nil isError:NO autoHide:NO];
    [self startFetch];
}

- (void)stopActiveOperationTapped {
    if (_loading) {
        [_backend cancelFetch];
        _loading = NO;
        [self updateUIState];
        [_tableView reloadData];
    } else if (_removing) {
        [_backend cancelRemoval];
        _removing = NO;
        [self showBanner:SGL(@"Removal stopped") isError:NO autoHide:YES];
        [self updateUIState];
        [_tableView reloadData];
    }
}

- (void)modeChanged:(UISegmentedControl *)control {
    _mode = (SGBulkUnlikeMode)control.selectedSegmentIndex;
    _searchBar.placeholder = _mode == SGBulkUnlikeModeArtists ? SGL(@"Search artists…") : SGL(@"Search songs or artists…");
    [self updateUIState];
    [_tableView reloadData];
}

- (void)selectAllVisibleTapped {
    if (_mode == SGBulkUnlikeModeArtists) {
        for (SGLikedArtistGroup *group in _filteredArtists) {
            for (SGLikedTrack *track in group.tracks) [_selectedIDs addObject:track.trackID];
        }
    } else {
        for (SGLikedTrack *track in _filteredTracks) [_selectedIDs addObject:track.trackID];
    }
    [self updateUIState];
    [_tableView reloadData];
}

- (void)clearSelectionTapped {
    [_selectedIDs removeAllObjects];
    [self updateUIState];
    [_tableView reloadData];
}

- (void)removeTapped {
    if (_removing || _selectedIDs.count == 0) return;
    NSUInteger count = _selectedIDs.count;
    NSString *title = [NSString stringWithFormat:count == 1 ? SGL(@"Remove %lu liked song?") : SGL(@"Remove %lu liked songs?"),
                       (unsigned long)count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:SGL(@"They will be removed from your Liked Songs on Spotify.")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [self beginRemoval];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)beginRemoval {
    NSArray<NSString *> *ids = _selectedIDs.allObjects;
    if (!ids.count) return;
    _removing = YES;
    [self showBanner:nil isError:NO autoHide:NO];
    [_removeButton setTitle:[NSString stringWithFormat:SGL(@"Removing 0 / %lu…"), (unsigned long)ids.count]
                   forState:UIControlStateNormal];
    [self updateUIState];

    __weak typeof(self) weakSelf = self;
    [_backend removeTrackIDs:ids progress:^(NSUInteger removedCount, NSUInteger totalCount, NSArray<NSString *> *removedBatchIDs) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSSet<NSString *> *batchSet = [NSSet setWithArray:removedBatchIDs];
        [strongSelf->_selectedIDs minusSet:batchSet];
        NSPredicate *keep = [NSPredicate predicateWithBlock:^BOOL(SGLikedTrack *t, NSDictionary *b) {
            return ![batchSet containsObject:t.trackID];
        }];
        [strongSelf->_allTracks filterUsingPredicate:keep];
        [strongSelf rebuildDerivedLists];
        [strongSelf->_removeButton setTitle:[NSString stringWithFormat:SGL(@"Removing %lu / %lu…"),
                                             (unsigned long)removedCount, (unsigned long)totalCount]
                                   forState:UIControlStateNormal];
        [strongSelf->_tableView reloadData];
    } completion:^(NSUInteger removedCount, NSUInteger failedCount, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_removing = NO;
        [strongSelf rebuildDerivedLists];
        if (error && failedCount > 0) {
            NSString *msg = removedCount > 0
                ? [NSString stringWithFormat:SGL(@"Removed %lu, %lu failed"), (unsigned long)removedCount, (unsigned long)failedCount]
                : SGL(error);
            [strongSelf showBanner:msg isError:YES autoHide:NO];
        } else if (removedCount > 0) {
            NSString *msg = [NSString stringWithFormat:removedCount == 1 ? SGL(@"Removed %lu song") : SGL(@"Removed %lu songs"),
                             (unsigned long)removedCount];
            [strongSelf showBanner:msg isError:NO autoHide:YES];
        }
        [strongSelf updateUIState];
        [strongSelf->_tableView reloadData];
    }];
}

#pragma mark - UISearchBarDelegate

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    _searchQuery = searchText ?: @"";
    [self rebuildDerivedLists];
    [self updateUIState];
    [_tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Artist Selection Helpers

- (NSUInteger)selectedCountInGroup:(SGLikedArtistGroup *)group {
    NSUInteger count = 0;
    for (SGLikedTrack *track in group.tracks) {
        if ([_selectedIDs containsObject:track.trackID]) count++;
    }
    return count;
}

- (void)openArtistDetail:(UIButton *)sender {
    if (_removing) return;
    NSUInteger row = (NSUInteger)sender.tag;
    if (row >= _filteredArtists.count) return;
    SGLikedArtistGroup *group = _filteredArtists[row];
    __weak typeof(self) weakSelf = self;
    SGBulkUnlikeArtistTracksController *detail = [[SGBulkUnlikeArtistTracksController alloc] initWithGroup:group
                                                                                               selectedIDs:_selectedIDs
                                                                                                 onChanged:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf updateUIState];
        [strongSelf->_tableView reloadData];
    }];
    [self.navigationController pushViewController:detail animated:YES];
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)(_mode == SGBulkUnlikeModeArtists ? _filteredArtists.count : _filteredTracks.count);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_mode == SGBulkUnlikeModeArtists) {
        UITableViewCell *cell = SGDequeueCell(tableView, @"bulk-artist");
        SGLikedArtistGroup *group = _filteredArtists[(NSUInteger)indexPath.row];
        NSUInteger total = group.tracks.count;
        NSUInteger selected = [self selectedCountInGroup:group];
        NSInteger state = selected == 0 ? 0 : (selected == total ? 2 : 1);

        NSString *sub = selected == 0
            ? songCountText(total)
            : (selected == total
               ? [NSString stringWithFormat:SGL(@"All %lu selected"), (unsigned long)total]
               : [NSString stringWithFormat:SGL(@"%lu of %lu selected"), (unsigned long)selected, (unsigned long)total]);

        fillSelectionCell(cell, group.artistName, sub, state);

        UIButton *detailBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        detailBtn.frame = CGRectMake(0, 0, 36, 36);
        detailBtn.tag = indexPath.row;
        detailBtn.tintColor = SGGrey();
        detailBtn.accessibilityLabel = SGL(@"Show artist songs");
        [detailBtn setImage:[UIImage systemImageNamed:@"chevron.right"
                                   withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]
                   forState:UIControlStateNormal];
        [detailBtn addTarget:self action:@selector(openArtistDetail:) forControlEvents:UIControlEventTouchUpInside];
        cell.accessoryView = detailBtn;
        return cell;
    }

    UITableViewCell *cell = SGDequeueCell(tableView, @"bulk-song");
    SGLikedTrack *track = _filteredTracks[(NSUInteger)indexPath.row];
    BOOL selected = [_selectedIDs containsObject:track.trackID];
    NSString *sub = track.albumName.length
        ? [NSString stringWithFormat:@"%@ · %@", track.artistDisplay, track.albumName]
        : track.artistDisplay;
    fillSelectionCell(cell, track.title, sub, selected ? 2 : 0);
    cell.accessoryView = nil;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_removing) return;

    if (_mode == SGBulkUnlikeModeArtists) {
        SGLikedArtistGroup *group = _filteredArtists[(NSUInteger)indexPath.row];
        BOOL allSelected = [self selectedCountInGroup:group] == group.tracks.count;
        for (SGLikedTrack *track in group.tracks) {
            if (allSelected) [_selectedIDs removeObject:track.trackID];
            else [_selectedIDs addObject:track.trackID];
        }
        [self updateUIState];
        [tableView reloadData];
        return;
    }

    SGLikedTrack *track = _filteredTracks[(NSUInteger)indexPath.row];
    if ([_selectedIDs containsObject:track.trackID]) [_selectedIDs removeObject:track.trackID];
    else [_selectedIDs addObject:track.trackID];
    [self updateUIState];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end

#pragma mark - Public entry points

UIViewController *SGBulkUnlikeManagerPage(id<SGBulkUnlikeBackend> backend) {
    return [[SGBulkUnlikeManagerController alloc] initWithBackend:backend];
}

void SGBulkUnlikePresentFrom(UIViewController *presenter) {
    UIViewController *host = presenter ?: SGTopController();
    if (!host) return;
    while (host.presentedViewController && !host.presentedViewController.isBeingDismissed) {
        host = host.presentedViewController;
    }
    UIViewController *manager = SGBulkUnlikeManagerPage(nil);
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:manager];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    [host presentViewController:nav animated:YES completion:nil];
}
