#!/bin/sh
# Builds the Bulk Unlike simulator harness: Shared/BulkUnlike (Model, Page, Settings, and Hook.x through Logos),
# the Settings/ and Core/ frameworks, and a mock Liked Songs controller + mock backend.
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=$(dirname "$0")/build/sim
THEOS_DIR="${THEOS:-$HOME/theos}"
rm -rf "$OUT"; mkdir -p "$OUT/gen" "$OUT/BulkUnlikeHarness.app"
"$THEOS_DIR/bin/logos.pl" -c generator=internal "$SRC/Shared/BulkUnlike/BulkUnlikeHook.x" > "$OUT/gen/BulkUnlikeHook.m"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Shared/BulkUnlike" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations \
    "$(dirname "$0")/sim/main.m" "$(dirname "$0")/../scene.m" "$OUT/gen/BulkUnlikeHook.m" \
    "$SRC"/Shared/BulkUnlike/BulkUnlikeModel.m "$SRC"/Shared/BulkUnlike/BulkUnlikePage.m "$SRC"/Shared/BulkUnlike/BulkUnlikeSettings.m \
    "$SRC"/Settings/SGLocalize.m "$SRC"/Settings/SGStrings_fr.m "$SRC"/Settings/SGStrings_es.m "$SRC"/Settings/SGStrings_tr.m \
    "$SRC"/Settings/SGPage.m "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGModPage.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGLegacyGlass.m "$SRC"/Core/SGGlassTouch.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework UniformTypeIdentifiers \
    -o "$OUT/BulkUnlikeHarness.app/BulkUnlikeHarness"

cat > "$OUT/BulkUnlikeHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BulkUnlikeHarness</string>
<key>CFBundleIdentifier</key><string>com.vitrine.bulkunlikeharness</string>
<key>CFBundleName</key><string>BulkUnlikeHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
echo "built $OUT/BulkUnlikeHarness.app"
