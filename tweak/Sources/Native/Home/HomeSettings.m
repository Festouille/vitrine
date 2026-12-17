#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGLocalize.h"
#import "Home.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Playlist/Playlist.h"
#import "Native/Artist/Artist.h"
#import "Native/Album/Album.h"

@interface SGHomeGradientPreview : UIView
@end

@implementation SGHomeGradientPreview {
    UIView *_card;
    CAGradientLayer *_wash;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"spotifyglass.home.gradientPreview";
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"Home gradient preview");
    self.userInteractionEnabled = NO;
    _card = [UIView new];
    _card.clipsToBounds = YES;
    _card.layer.cornerRadius = 16;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.layer.borderWidth = 1;
    _card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    [self addSubview:_card];
    _wash = [CAGradientLayer layer];
    [_card.layer addSublayer:_wash];
    UILabel *title = [UILabel new];
    title.text = SGL(@"Home");
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle1];
    title.adjustsFontForContentSizeCategory = YES;
    title.textColor = UIColor.whiteColor;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [_card addSubview:title];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:18],
        [title.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-18],
        [title.topAnchor constraintEqualToAnchor:_card.topAnchor constant:14],
    ]];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _card.frame = UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(8, 20, 16, 20));
    _card.backgroundColor = SGHidden(SGKeyAmoled) ? UIColor.blackColor : [UIColor colorWithWhite:0.071 alpha:1];
    CGFloat screenHeight = 844;
    CGFloat span = SGHomeGradientSpan(screenHeight);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.frame = CGRectMake(0, 0, _card.bounds.size.width, _card.bounds.size.height * span / screenHeight);
    SGPaintHomeGradient(_wash, SGHomeGradientRGB(-1), span, 0);
    [CATransaction commit];
}
@end

@interface SGHomeGradientPageController : SGModPage
- (void)refreshPreview;
@end

@implementation SGHomeGradientPageController
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshPreview];
}

- (void)refreshPreview {
    UITableView *table = self.tableView;
    if (!SGHidden(SGKeyHomeGradientPreview)) {
        table.tableFooterView = nil;
        return;
    }
    if (!table.tableFooterView) {
        table.tableFooterView = [[SGHomeGradientPreview alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, 160)];
    }
    [table.tableFooterView setNeedsLayout];
}
@end

static SGModRow *choiceRow(NSString *title, NSString *subtitle, SGHomeChoice choice) {
    return SGChoiceRow(title, subtitle, SGHomeChoiceKey(choice), SGHomeChoiceNames(choice),
                       SGHomeChoiceDefault(choice));
}

UIViewController *SGHomeGradientPage(void) {
    SGModRow *preview = SGOptionRow(@"Home gradient preview", @"Preview your saved color, strength and height", SGKeyHomeGradientPreview);
    SGHomeGradientPageController *page = [[SGHomeGradientPageController alloc] initWithTitle:@"Gradient"
                                      intro:@"Turning it on or off applies after you restart Spotify."
                                   sections:@[
        SGSection(@"Gradient", @[
            SGOptionRow(@"Show", nil, SGKeyHomeGradient),
            choiceRow(@"Color", nil, SGHomeChoiceTint),
            choiceRow(@"Strength", nil, SGHomeChoiceStrength),
            choiceRow(@"Height", nil, SGHomeChoiceHeight),
            preview,
        ]),
    ] footer:nil];
    __weak SGHomeGradientPageController *weakPage = page;
    preview.changed = ^(BOOL enabled) { [weakPage refreshPreview]; };
    return page;
}

static UIViewController *libraryPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Library" intro:nil sections:@[
        SGSection(@"Library", @[
            SGFlagRow(@"Denser rows", @"ios-feature-yourlibaryx.denser_rows_enabled"),
            SGFlagRow(@"Sort playlists by recently updated", @"ios-feature-yourlibaryx.recently_updated_playlists_sort_enabled"),
            SGFlagRow(@"Sort artists by recently updated", @"ios-feature-yourlibaryx.recently_updated_artists_sort_enabled"),
            SGFlagRow(@"Recents", @"ios-feature-yourlibaryx.recents_enabled"),
            SGFlagRow(@"Recents sort order", @"ios-feature-yourlibaryx.recents_sort_order_enabled"),
            SGFlagRow(@"Library settings", @"ios-feature-yourlibaryx.library_settings_enabled"),
            SGFlagRow(@"Library Pro", @"ios-feature-yourlibaryx.your_library_pro_enabled"),
        ]),
    ] footer:nil];
}

UIViewController *SGHomeSettingsPage(void) {
    // The row reads its own state out, so the section says which color is set without being opened.
    SGModRow *gradient = SGPageRow(@"Gradient", ^UIViewController *{ return SGHomeGradientPage(); });
    gradient.value = ^NSString *{
        if (!SGFlag(SGKeyHomeGradient, NO)) return @"Off";
        return SGHomeChoiceNames(SGHomeChoiceTint)[(NSUInteger)SGHomeChoiceValue(SGHomeChoiceTint)];
    };

    NSArray<SGModSection *> *sections = @[
        SGSection(nil, @[
            SGWithSymbol(SGPageRow(@"Playlists", ^UIViewController *{ return SGPlaylistSettingsPage(); }), @"music.note.list"),
            SGWithSymbol(SGPageRow(@"Library", ^UIViewController *{ return libraryPage(); }), @"books.vertical"),
            SGWithSymbol(SGPageRow(@"Album", ^UIViewController *{ return SGAlbumSettingsPage(); }), @"square.stack"),
            SGWithSymbol(SGPageRow(@"Artist", ^UIViewController *{ return SGArtistSettingsPage(); }), @"music.mic"),
        ]),
        SGSection(@"Home", @[
            SGWithSymbol(gradient, @"rectangle.tophalf.inset.filled"),
            SGFlagRow(@"Pull to refresh", @"ios-home-evopage-impl.pull_to_refresh_enabled"),
        ]),
        SGSection(@"Hide on Home", @[
            SGHideRow(@"Filter pills", nil, SGHideHomePills),
            SGHideRow(@"Shortcuts grid", nil, SGHideHomeShortcuts),
            SGHideRow(@"Promo cards", nil, SGHideHomePromo),
            SGHideRow(@"Preview cards", nil, SGHideHomePreviews),
            SGHideRow(@"DJ card", nil, SGHideHomeDJ),
            SGKillRow(@"DJ button", @"ios-home-evopage-impl.idj_show_dj_button"),
            SGKillRow(@"DJ beta badge", @"ios-home-evopage-impl.dj_mdc_beta_badge_enabled"),
        ]),
    ];
    return [[SGModPage alloc] initWithTitle:@"Home & Library" intro:nil sections:sections footer:nil];
}
