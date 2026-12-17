// Mod Settings page for Bulk Unlike: default-off switch plus a direct launch action.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "BulkUnlike.h"

UIViewController *SGBulkUnlikeSettingsPage(void) {
    SGModRow *toggle = SGOptionRow(@"Bulk unlike button", @"Show a Bulk unlike button on Liked Songs", SGKeyBulkUnlike);
    SGModRow *open = SGActionRow(@"Open bulk unlike…", @"Remove liked songs by artist or selection", ^{
        SGBulkUnlikePresentFrom(SGTopController());
    });
    open.waitsOn = SGKeyBulkUnlike;
    SGModSection *section = SGNotedSection(nil, @[toggle, open],
        @"Remove multiple tracks from Liked Songs at once, grouped by artist or picked individually. Applies at once.");
    return [[SGModPage alloc] initWithTitle:@"Bulk unlike" intro:nil sections:@[section] footer:nil];
}
