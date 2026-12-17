// Simulator harness for Shared/BulkUnlike: verifies the Liked Songs button hook (default-off gating,
// Liked Songs vs regular playlist detection), the Mod Settings page, and the Bulk Unlike manager UI
// (By artist grouping, Songs mode, search filtering, selection, drill-down, and batch removal).
//
//     THEOS=$HOME/theos ./build-sim.sh
//     xcrun simctl install <udid> build/sim/BulkUnlikeHarness.app
//     xcrun simctl launch --console <udid> com.vitrine.bulkunlikeharness [test|artists|songs|liked|settings]
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/BulkUnlike/BulkUnlike.h"

#pragma mark - Stubs for BulkUnlikeHook.x collection platform hooks

@interface _TtC23Collection_PlatformImpl22CollectionPlatformImpl : NSObject
- (id)stateProvider;
@end
@implementation _TtC23Collection_PlatformImpl22CollectionPlatformImpl
- (id)stateProvider { return nil; }
@end

@interface _TtC23Collection_PlatformImpl27CollectionPlatformMigration : NSObject
- (id)stateProvider;
@end
@implementation _TtC23Collection_PlatformImpl27CollectionPlatformMigration
- (id)stateProvider { return nil; }
@end

@interface _TtC26AlignedCuration_CommonImpl21ACUCollectionPlatform : NSObject
- (id)stateProvider;
@end
@implementation _TtC26AlignedCuration_CommonImpl21ACUCollectionPlatform
- (id)stateProvider { return nil; }
@end

static id gRememberedPlatform;
void SGBulkUnlikeRememberCollectionPlatform(id platform) { gRememberedPlatform = platform; }
id SGBulkUnlikeCollectionPlatform(void) { return gRememberedPlatform; }

void SGDressPageBar(UIViewController *page) {}
void SGPlacePageBar(UIViewController *page) {}
void SGUndressPageBar(UIViewController *page) {}

#pragma mark - Mock Liked Songs FTPViewController

@interface MockHeaderViewModel : NSObject
@property (nonatomic, copy) NSString *formatListType;
@end
@implementation MockHeaderViewModel
@end

@interface MockHeaderController : NSObject
@property (nonatomic, strong) MockHeaderViewModel *defaultHeaderViewModel;
@end
@implementation MockHeaderController
@end

@interface MockFreeTierPlaylistHeaderVC : UIViewController
@property (nonatomic, strong) MockHeaderController *headerController;
@end
@implementation MockFreeTierPlaylistHeaderVC
@end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController : UIViewController
@property (nonatomic, copy) NSString *pageTitle;
@property (nonatomic, copy) NSString *formatListType;
@end

@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.14 alpha:1];

    MockFreeTierPlaylistHeaderVC *header = [MockFreeTierPlaylistHeaderVC new];
    header.headerController = [MockHeaderController new];
    header.headerController.defaultHeaderViewModel = [MockHeaderViewModel new];
    header.headerController.defaultHeaderViewModel.formatListType = self.formatListType ?: @"liked-songs";
    [self addChildViewController:header];
    [self.view addSubview:header.view];
    [header didMoveToParentViewController:self];

    UILabel *label = [UILabel new];
    label.text = self.pageTitle ?: @"Liked Songs";
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    label.frame = CGRectMake(20, 120, 320, 40);
    [self.view addSubview:label];
}
@end

#pragma mark - Mock Backend

@interface MockBulkUnlikeBackend : NSObject <SGBulkUnlikeBackend>
@property (nonatomic, strong) NSMutableArray<SGLikedTrack *> *tracks;
@property (nonatomic, strong) NSMutableArray<NSString *> *removedIDs;
@end

@implementation MockBulkUnlikeBackend
- (instancetype)init {
    if ((self = [super init])) {
        _removedIDs = [NSMutableArray array];
        NSString *json = @"{"
            "\"total\": 6,"
            "\"items\": ["
                "{\"track\": {\"id\": \"1111111111111111111111\", \"name\": \"Around the World\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}], \"album\": {\"name\": \"Homework\"}}},"
                "{\"track\": {\"id\": \"2222222222222222222222\", \"name\": \"Get Lucky\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}, {\"name\": \"Pharrell Williams\", \"uri\": \"spotify:artist:pharrell\"}], \"album\": {\"name\": \"Random Access Memories\"}}},"
                "{\"track\": {\"id\": \"3333333333333333333333\", \"name\": \"One More Time\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}], \"album\": {\"name\": \"Discovery\"}}},"
                "{\"track\": {\"id\": \"4444444444444444444444\", \"name\": \"Happy\", \"artists\": [{\"name\": \"Pharrell Williams\", \"uri\": \"spotify:artist:pharrell\"}], \"album\": {\"name\": \"G I R L\"}}},"
                "{\"track\": {\"id\": \"5555555555555555555555\", \"name\": \"Nightcall\", \"artists\": [{\"name\": \"Kavinsky\", \"uri\": \"spotify:artist:kavinsky\"}], \"album\": {\"name\": \"OutRun\"}}},"
                "{\"track\": {\"id\": \"6666666666666666666666\", \"name\": \"Midnight City\", \"artists\": [{\"name\": \"M83\", \"uri\": \"spotify:artist:m83\"}], \"album\": {\"name\": \"Hurry Up, We're Dreaming\"}}}"
            "]"
        "}";
        SGBulkUnlikePageResult *page = SGBulkUnlikeParseTracksPage([json dataUsingEncoding:NSUTF8StringEncoding], NULL);
        _tracks = [page.tracks mutableCopy];
    }
    return self;
}

- (void)fetchLikedTracksWithProgress:(void (^)(NSArray<SGLikedTrack *> *, NSUInteger))progress
                          completion:(void (^)(NSArray<SGLikedTrack *> *, NSString *))completion {
    NSArray<SGLikedTrack *> *snapshot = [self.tracks copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (progress) progress(snapshot, snapshot.count);
        if (completion) completion(snapshot, nil);
    });
}

- (void)cancelFetch {}

- (void)removeTrackIDs:(NSArray<NSString *> *)trackIDs
              progress:(void (^)(NSUInteger, NSUInteger, NSArray<NSString *> *))progress
            completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    NSArray<NSString *> *copy = [trackIDs copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSSet<NSString *> *drop = [NSSet setWithArray:copy];
        [self.removedIDs addObjectsFromArray:copy];
        NSMutableArray<SGLikedTrack *> *kept = [NSMutableArray array];
        for (SGLikedTrack *t in self.tracks) {
            if (![drop containsObject:t.trackID]) [kept addObject:t];
        }
        self.tracks = kept;
        if (progress) progress(copy.count, copy.count, copy);
        if (completion) completion(copy.count, 0, nil);
    });
}

- (void)cancelRemoval {}
@end

static MockBulkUnlikeBackend *gSharedMockBackend;

id<SGBulkUnlikeBackend> SGBulkUnlikeLiveBackend(void) {
    if (!gSharedMockBackend) gSharedMockBackend = [MockBulkUnlikeBackend new];
    return gSharedMockBackend;
}

#pragma mark - Helpers & Self-Test

static UIView *findByAccessibilityID(UIView *root, NSString *ident) {
    if ([root.accessibilityIdentifier isEqualToString:ident]) return root;
    for (UIView *sub in root.subviews) {
        UIView *hit = findByAccessibilityID(sub, ident);
        if (hit) return hit;
    }
    return nil;
}

static UITableView *findTableView(UIView *root) {
    if ([root isKindOfClass:UITableView.class]) return (UITableView *)root;
    for (UIView *sub in root.subviews) {
        UITableView *hit = findTableView(sub);
        if (hit) return hit;
    }
    return nil;
}

static UISegmentedControl *findSegmented(UIView *root) {
    if ([root isKindOfClass:UISegmentedControl.class]) return (UISegmentedControl *)root;
    for (UIView *sub in root.subviews) {
        UISegmentedControl *hit = findSegmented(sub);
        if (hit) return hit;
    }
    return nil;
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSString *mode = args.count > 1 ? args[1] : @"test";

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    if ([mode isEqualToString:@"settings"]) {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:SGBulkUnlikeSettingsPage()];
        nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        self.window.rootViewController = nav;
        [self.window makeKeyAndVisible];
        return YES;
    }

    if ([mode isEqualToString:@"liked"]) {
        SGSetEnabled(SGKeyBulkUnlike, YES);
        _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController *vc = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
        vc.pageTitle = @"Liked Songs";
        vc.formatListType = @"liked-songs";
        self.window.rootViewController = vc;
        [self.window makeKeyAndVisible];
        return YES;
    }

    if ([mode isEqualToString:@"artists"] || [mode isEqualToString:@"songs"] || [mode isEqualToString:@"selected"]) {
        MockBulkUnlikeBackend *backend = [MockBulkUnlikeBackend new];
        UIViewController *manager = SGBulkUnlikeManagerPage(backend);
        self.window.rootViewController = manager;
        [self.window makeKeyAndVisible];
        if ([mode isEqualToString:@"songs"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UISegmentedControl *seg = findSegmented(self.window);
                seg.selectedSegmentIndex = 1;
                [seg sendActionsForControlEvents:UIControlEventValueChanged];
            });
        } else if ([mode isEqualToString:@"selected"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UITableView *table = findTableView(self.window);
                [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
            });
        }
        return YES;
    }

    // Default: automated end-to-end UI + hook self-test
    [self runSelfTest];
    return YES;
}

- (void)runSelfTest {
    __block int passed = 0;
    __block int failed = 0;
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *name) {
        if (ok) {
            passed++;
            NSLog(@"[bulk-unlike-sim] PASS: %@", name);
        } else {
            failed++;
            NSLog(@"[bulk-unlike-sim] FAIL: %@", name);
        }
    };

    // 1. Default-off check
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyBulkUnlike];
    SGPrefsChanged();
    check(!SGFlag(SGKeyBulkUnlike, NO), @"SGKeyBulkUnlike defaults to OFF");

    // 2. Liked Songs hook: hidden when off
    _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController *liked = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    liked.formatListType = @"liked-songs";
    self.window.rootViewController = liked;
    [self.window makeKeyAndVisible];
    [liked.view layoutIfNeeded];
    check(findByAccessibilityID(liked.view, @"Vitrine.BulkUnlikeButton") == nil, @"Button absent on Liked Songs when setting is OFF");

    // 3. Liked Songs hook: visible when on
    SGSetEnabled(SGKeyBulkUnlike, YES);
    [liked viewWillAppear:NO];
    [liked.view setNeedsLayout];
    [liked.view layoutIfNeeded];
    UIView *btn = findByAccessibilityID(liked.view, @"Vitrine.BulkUnlikeButton");
    check(btn != nil && !btn.hidden && btn.frame.size.width > 80, @"Button appears on Liked Songs when setting is ON");

    // 4. Regular playlist: button must NOT appear even when on
    _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController *regular = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    regular.formatListType = @"playlist";
    self.window.rootViewController = regular;
    [regular viewWillAppear:NO];
    [regular.view layoutIfNeeded];
    check(findByAccessibilityID(regular.view, @"Vitrine.BulkUnlikeButton") == nil, @"Button absent on regular playlist when setting is ON");

    // 5. Manager UI: load, group by artist, select artist, switch to Songs, remove
    MockBulkUnlikeBackend *backend = [MockBulkUnlikeBackend new];
    UIViewController *manager = SGBulkUnlikeManagerPage(backend);
    self.window.rootViewController = manager;
    [manager.view layoutIfNeeded];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UITableView *table = findTableView(self.window);
        check(table != nil, @"Manager renders UITableView");
        check([table numberOfRowsInSection:0] == 4, @"By artist mode shows 4 artist groups");

        // Tap first artist (Daft Punk, 3 tracks) to select all its tracks
        [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        UIButton *removeBtn = (UIButton *)findByAccessibilityID(self.window, @"Vitrine.BulkUnlike.RemoveButton");
        check(removeBtn != nil && removeBtn.enabled, @"Remove button enabled after selecting Daft Punk");
        check([[removeBtn titleForState:UIControlStateNormal] containsString:@"3"], @"Remove button shows 3 selected songs");

        // Switch to Songs mode and verify 6 tracks shown
        UISegmentedControl *seg = findSegmented(self.window);
        seg.selectedSegmentIndex = 1;
        [seg sendActionsForControlEvents:UIControlEventValueChanged];
        check([table numberOfRowsInSection:0] == 6, @"Songs mode shows all 6 liked tracks");

        // Tap 5th track (Nightcall) to add it to selection -> 4 selected
        [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:4 inSection:0]];
        check([[removeBtn titleForState:UIControlStateNormal] containsString:@"4"], @"Selection persists across modes and updates to 4 songs");

        // Trigger removal directly via mock backend confirmation flow
        // Tap Remove -> presents UIAlertController -> invoke destructive action
        [removeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *presented = manager.presentedViewController;
            check([presented isKindOfClass:UIAlertController.class], @"Tapping Remove presents confirmation alert");
            if ([presented isKindOfClass:UIAlertController.class]) {
                UIAlertController *alert = (UIAlertController *)presented;
                UIAlertAction *destructive = nil;
                for (UIAlertAction *a in alert.actions) {
                    if (a.style == UIAlertActionStyleDestructive) { destructive = a; break; }
                }
                check(destructive != nil, @"Confirmation alert has destructive Remove action");
                void (^handler)(UIAlertAction *) = [destructive valueForKey:@"handler"];
                [manager dismissViewControllerAnimated:NO completion:nil];
                if (handler) handler(destructive);
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                check(backend.removedIDs.count == 4, @"Backend removed all 4 selected track IDs");
                check([table numberOfRowsInSection:0] == 2, @"Table immediately updates to 2 remaining tracks");
                NSLog(@"[bulk-unlike-sim] SUMMARY: %d passed, %d failed", passed, failed);
                SGSetEnabled(SGKeyBulkUnlike, NO);
            });
        });
    });
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
