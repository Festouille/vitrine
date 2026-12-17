// Bulk Unlike hooks:
// 1) Captures Spotify's collection platform (weakly) as a fallback for track removal if Web API DELETE returns 401/403.
// 2) Injects a dark glass "Bulk unlike" button onto Spotify's Liked Songs page (FTPViewController with
//    formatListType == @"liked-songs") under either look, only when SGKeyBulkUnlike is enabled (default off).
#import "Core/SGCore.h"
#import "Settings/SGLocalize.h"
#import "BulkUnlike.h"
#import <objc/message.h>
#import <objc/runtime.h>

static char kBulkButtonKey, kBulkGlassKey;

static BOOL isLikedSongsHeader(UIViewController *headerVC) {
    SEL controllerSel = NSSelectorFromString(@"headerController");
    SEL modelSel = NSSelectorFromString(@"defaultHeaderViewModel");
    SEL typeSel = NSSelectorFromString(@"formatListType");
    if (![headerVC respondsToSelector:controllerSel]) return NO;
    id controller = ((id (*)(id, SEL))objc_msgSend)(headerVC, controllerSel);
    if (![controller respondsToSelector:modelSel]) return NO;
    id model = ((id (*)(id, SEL))objc_msgSend)(controller, modelSel);
    if (![model respondsToSelector:typeSel]) return NO;
    id type = ((id (*)(id, SEL))objc_msgSend)(model, typeSel);
    return [type isKindOfClass:NSString.class] && [type isEqualToString:@"liked-songs"];
}

static BOOL isLikedSongsControllerDepth(UIViewController *controller, NSUInteger depth) {
    if (!controller || depth > 4) return NO;
    if (isLikedSongsHeader(controller)) return YES;
    for (UIViewController *child in controller.childViewControllers) {
        if (isLikedSongsControllerDepth(child, depth + 1)) return YES;
    }
    return NO;
}

static BOOL isLikedSongsController(UIViewController *controller) {
    return isLikedSongsControllerDepth(controller, 0);
}

@interface SGBulkUnlikeButtonTarget : NSObject
@property (nonatomic, weak) UIViewController *owner;
- (void)tapped;
@end

@implementation SGBulkUnlikeButtonTarget
- (void)tapped {
    SGBulkUnlikePresentFrom(self.owner);
}
@end

static void updateBulkButtonOnController(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    if (!root) return;
    UIButton *existing = objc_getAssociatedObject(vc, &kBulkButtonKey);

    if (!SGFlag(SGKeyBulkUnlike, NO) || !isLikedSongsController(vc)) {
        if (existing) {
            [existing removeFromSuperview];
            objc_setAssociatedObject(vc, &kBulkButtonKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!existing) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        button.accessibilityIdentifier = @"Vitrine.BulkUnlikeButton";
        button.accessibilityLabel = SGL(@"Bulk unlike");
        button.tintColor = UIColor.whiteColor;
        button.clipsToBounds = YES;

        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        config.image = [UIImage systemImageNamed:@"heart.slash" withConfiguration:symCfg];
        config.imagePadding = 5;
        config.baseForegroundColor = UIColor.whiteColor;
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 12);
        NSDictionary *attrs = @{
            NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: UIColor.whiteColor,
        };
        config.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"Bulk unlike") attributes:attrs];
        button.configuration = config;

        SGBulkUnlikeButtonTarget *target = [SGBulkUnlikeButtonTarget new];
        target.owner = vc;
        objc_setAssociatedObject(button, &kBulkButtonKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addTarget:target action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];

        [root addSubview:button];
        objc_setAssociatedObject(vc, &kBulkButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        existing = button;
    }

    if (existing.superview != root) [root addSubview:existing];
    [root bringSubviewToFront:existing];

    CGFloat height = 36;
    CGSize fit = [existing sizeThatFits:CGSizeMake(220, height)];
    CGFloat width = MAX(108, MIN(200, ceil(fit.width) + 6));
    CGFloat topInset = root.safeAreaInsets.top;
    CGFloat y = (topInset > 0 ? topInset : 44) + 8;
    CGFloat x = root.bounds.size.width - width - 16;
    CGRect frame = CGRectMake(MAX(16, x), y, width, height);
    if (!CGRectEqualToRect(existing.frame, frame)) {
        existing.frame = frame;
    }
    UIView *glass = SGGlassFor(existing, &kBulkGlassKey);
    glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    glass.frame = existing.bounds;
    SGShapeGlass(glass, height / 2.0, YES);
    existing.layer.cornerRadius = height / 2.0;
}

#pragma mark - Hooks

%group SGBulkUnlikeLegacyPlatform
%hook SPTCollectionPlatformImplementation
- (id)stateProvider {
    SGBulkUnlikeRememberCollectionPlatform(self);
    return %orig;
}
%end
%end

%hook _TtC23Collection_PlatformImpl22CollectionPlatformImpl
- (id)stateProvider {
    SGBulkUnlikeRememberCollectionPlatform(self);
    return %orig;
}
%end

%hook _TtC23Collection_PlatformImpl27CollectionPlatformMigration
- (id)stateProvider {
    SGBulkUnlikeRememberCollectionPlatform(self);
    return %orig;
}
%end

%hook _TtC26AlignedCuration_CommonImpl21ACUCollectionPlatform
- (id)stateProvider {
    SGBulkUnlikeRememberCollectionPlatform(self);
    return %orig;
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidLayoutSubviews {
    %orig;
    updateBulkButtonOnController((UIViewController *)self);
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    updateBulkButtonOnController((UIViewController *)self);
}
%end

%ctor {
    if (NSClassFromString(@"SPTCollectionPlatformImplementation")) {
        %init(SGBulkUnlikeLegacyPlatform);
    }
    %init;
}
