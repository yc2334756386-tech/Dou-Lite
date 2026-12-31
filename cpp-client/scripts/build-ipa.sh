#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CLIENT="$ROOT/cpp-client"
OUTPUT="$ROOT/build/douglass"
APP="$OUTPUT/Payload/DouGlass.app"
mkdir -p "$APP"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "Building DouGlass with iPhoneOS SDK $SDK_VERSION"
if [ "${SDK_VERSION%%.*}" -lt 26 ]; then
  echo 'An iOS 26 or newer SDK is required for native Liquid Glass.' >&2
  exit 1
fi
BUILD="${DOUGLASS_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"
python3 "$CLIENT/scripts/make_assets.py" "$OUTPUT/Assets.xcassets"
xcrun --sdk iphoneos actool "$OUTPUT/Assets.xcassets" \
  --compile "$APP" --platform iphoneos --minimum-deployment-target 18.0 \
  --app-icon AppIcon --target-device iphone --target-device ipad \
  --output-partial-info-plist "$OUTPUT/asset-info.plist"

SGPLAYER="$OUTPUT/sgplayer"
bash "$CLIENT/scripts/build-sgplayer.sh" "$SGPLAYER"

TZ_REVISION=87b704b1eadf9aa53172d0378066e30060f2b02e
TZ_ROOT="$OUTPUT/TZImagePickerController-$TZ_REVISION"
TZ_SOURCE="$TZ_ROOT/TZImagePickerController/TZImagePickerController"
if [ ! -f "$TZ_SOURCE/TZImagePickerController.m" ]; then
  TZ_ARCHIVE="$OUTPUT/tz-image-picker.tar.gz"
  curl --fail --silent --show-error --location --retry 2 --connect-timeout 15 --max-time 120 \
    "https://codeload.github.com/banchichen/TZImagePickerController/tar.gz/$TZ_REVISION" -o "$TZ_ARCHIVE"
  shasum -a 256 -c <(printf 'b46632f7cc2efbc6b618d2d84be91185314d4b554c19b3b3f8689295e5717d2c  %s\n' "$TZ_ARCHIVE")
  tar -xzf "$TZ_ARCHIVE" -C "$OUTPUT"
fi
# Position the grid once its final layout is available, before showing the cells.
python3 - "$TZ_SOURCE/TZPhotoPickerController.m" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
start = source.index("- (void)prepareScrollCollectionViewToBottom {")
end = source.index("- (void)scrollCollectionViewToBottom {", start)
source = source[:start] + """- (void)prepareScrollCollectionViewToBottom {
    if (_shouldScrollToBottom && _models.count > 0) {
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
        [_collectionView layoutIfNeeded];
        [self scrollCollectionViewToBottom];
    } else {
        _collectionView.hidden = NO;
    }
}

""" + source[end:]
path.write_text(source, encoding="utf-8")
PY
ditto "$TZ_ROOT/TZImagePickerController/Resources/TZImagePickerController.bundle" "$APP/TZImagePickerController.bundle"
cp "$TZ_ROOT/LICENSE" "$APP/TZImagePickerController-LICENSE.txt"
cp "$TZ_ROOT/TZImagePickerControllerFramework/PrivacyInfo.xcprivacy" "$APP/TZImagePickerController.bundle/PrivacyInfo.xcprivacy"

OBJECTS=()
for source in "$TZ_SOURCE"/*.m; do
  object="$OUTPUT/$(basename "${source%.m}").o"
  xcrun --sdk iphoneos clang -O2 -arch arm64 -isysroot "$SDK" -fobjc-arc -fmodules \
    -Wno-deprecated-declarations -miphoneos-version-min=18.0 -c "$source" -o "$object"
  OBJECTS+=("$object")
done
for source in "$CLIENT"/*.cpp; do
  object="$OUTPUT/$(basename "${source%.cpp}").o"
  xcrun --sdk iphoneos clang++ -std=c++20 -O2 -DNDEBUG -arch arm64 -isysroot "$SDK" \
    -miphoneos-version-min=18.0 -c "$source" -o "$object"
  OBJECTS+=("$object")
done
OBJCXX_SOURCES=("$CLIENT"/*.mm)
SWIFT_SOURCES=("$CLIENT"/*.swift)
SWIFT_MODULE=DouLiteSwift
SWIFT_OBJECT="$OUTPUT/$SWIFT_MODULE.o"
SWIFT_LIBRARY="$(xcrun --sdk iphoneos --find swiftc)"
SWIFT_LIBRARY="$(dirname "$(dirname "$SWIFT_LIBRARY")")/lib/swift/iphoneos"
echo "Translation units: ${#OBJECTS[@]} Clang objects, ${#OBJCXX_SOURCES[@]} Objective-C++, ${#SWIFT_SOURCES[@]} Swift"
xcrun --sdk iphoneos swiftc -target arm64-apple-ios18.0 -sdk "$SDK" \
  -module-name "$SWIFT_MODULE" -swift-version 5 -parse-as-library -O -whole-module-optimization \
  -import-objc-header "$CLIENT/DGSwiftInterop.h" \
  -Xcc -I -Xcc "$TZ_SOURCE" \
  -emit-objc-header -emit-objc-header-path "$OUTPUT/$SWIFT_MODULE-Swift.h" \
  -emit-object "${SWIFT_SOURCES[@]}" -o "$SWIFT_OBJECT"
xcrun --sdk iphoneos clang++ \
  -std=c++20 -O2 -DNDEBUG -fobjc-arc -fmodules -fvisibility=hidden \
  -Wno-deprecated-declarations -arch arm64 -isysroot "$SDK" \
  -miphoneos-version-min=18.0 -Wl,-dead_strip \
  -I"$OUTPUT" -I"$SGPLAYER/include" -I"$SGPLAYER/include/SGPlayer" -I"$SGPLAYER/ffmpeg/include" -I"$TZ_SOURCE" \
  "${OBJECTS[@]}" "${OBJCXX_SOURCES[@]}" "$SWIFT_OBJECT" \
  -L"$SWIFT_LIBRARY" -Wl,-rpath,/usr/lib/swift \
  "$SGPLAYER/libSGPlayer.a" -L"$SGPLAYER/ffmpeg/lib" \
  -lavformat -lavcodec -lavfilter -lswresample -lswscale -lavutil \
  -framework VideoToolbox -framework Metal -framework MetalKit -framework Accelerate -framework CoreFoundation -framework CoreMotion -framework GLKit -liconv -lbz2 \
  -framework UIKit -framework Foundation -framework WebKit -framework AVFoundation \
  -framework CoreMedia -framework CoreGraphics -framework QuartzCore -framework ImageIO -framework AudioToolbox -framework Photos -framework PhotosUI -framework MobileCoreServices -framework Security -framework MediaPlayer -framework CoreImage -framework CoreVideo -framework CoreText -framework UniformTypeIdentifiers -lz \
  -o "$APP/DouGlass"
cp "$CLIENT/current-changelog.md" "$APP/current-changelog.md"
cp "$CLIENT/Assets/IconOriginal.png" "$APP/DouLitePreview.png"
cp "$CLIENT/Assets/DonationWeChat.png" "$CLIENT/Assets/DonationAlipay.png" "$APP/"
cp "$CLIENT/Assets/SpiderHang.png" "$CLIENT/Assets/SpiderHang.m4a" "$CLIENT/Assets/SpiderSwing.png" "$CLIENT/Assets/SpiderSwing.m4a" "$APP/"
cp "$CLIENT/bridge.js" "$APP/bridge.js"
cp "$CLIENT/messages.js" "$APP/messages.js"
cp "$CLIENT/music-page.js" "$APP/music-page.js"
cp "$CLIENT/search-page.js" "$APP/search-page.js"
rm -f "$APP/verification-watch.js" "$APP/live-chat.js"
cp "$ROOT/resources/DouyinPublicationRegions.json" "$APP/DouyinPublicationRegions.json"
cp "$ROOT/LICENSE" "$APP/DOUDUO-LICENSE.txt"
cp "$CLIENT/NOTICE.txt" "$APP/NOTICE.txt"
cp "$SGPLAYER"/SGPlayer-*/LICENSE "$APP/SGPLAYER-LICENSE.txt"
cp "$SGPLAYER"/FFmpeg-*/COPYING.LGPLv2.1 "$APP/FFMPEG-LICENSE.txt"
# Clear retired resources when reusing a local build directory.
rm -f "$APP/RIFE-LICENSE.txt" "$APP/METAL-CPP-LICENSE.txt" "$APP/DouGlassBadge.png" "$APP/SAYOSIGN-LICENSE.txt"
if [ -d "$APP/RIFE425.mlmodelc" ]; then rm -rf -- "$APP/RIFE425.mlmodelc"; fi
python3 - "$APP" "$OUTPUT/asset-info.plist" "$BUILD" <<'PY'
import pathlib, plistlib, sys
app=pathlib.Path(sys.argv[1])
info={
  'CFBundleDevelopmentRegion':'zh_CN',
  'CFBundleDisplayName':'Dou Lite',
  'CFBundleExecutable':'DouGlass',
  'CFBundleIdentifier':'io.github.yc2334756386.douglass',
  'CFBundleInfoDictionaryVersion':'6.0',
  'CFBundleName':'Dou Lite',
  'CFBundlePackageType':'APPL',
  'CFBundleShortVersionString':'0.24.2',
  'UIBackgroundModes':['audio'],
  'NSPhotoLibraryAddUsageDescription':'保存你选择的视频、图集和评论图片到相册',
  'NSPhotoLibraryUsageDescription':'选择要随评论或私信发送的照片、GIF 和视频',
  'NSCameraUsageDescription':'在私信中拍摄要发送的照片',
  'NSMotionUsageDescription':'让个人主页和信息页的飘落方向随设备轻微倾斜',
  'CFBundleVersion':sys.argv[3],
  'LSRequiresIPhoneOS':True,
  'CADisableMinimumFrameDurationOnPhone':True,
  'MinimumOSVersion':'18.0',
  'UIDeviceFamily':[1,2],
  'CFBundleSupportedPlatforms':['iPhoneOS'],
  'UIRequiredDeviceCapabilities':['arm64'],
  'UILaunchScreen':{},
  'UIApplicationSceneManifest':{'UIApplicationSupportsMultipleScenes':False,'UISceneConfigurations':{
    'UIWindowSceneSessionRoleApplication':[{'UISceneConfigurationName':'Default','UISceneDelegateClassName':'DGScene'}]}},
  'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'],
  'UISupportedInterfaceOrientations~ipad':['UIInterfaceOrientationPortrait','UIInterfaceOrientationPortraitUpsideDown','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'],
  'ITSAppUsesNonExemptEncryption':False,
  'NSAppTransportSecurity':{'NSAllowsArbitraryLoadsForMedia':True,'NSAllowsArbitraryLoadsInWebContent':True},
}
with open(sys.argv[2],'rb') as f: info.update(plistlib.load(f))
with open(app/'Info.plist','wb') as f: plistlib.dump(info,f,fmt=plistlib.FMT_BINARY)
(app/'PkgInfo').write_bytes(b'APPL????')
PY
chmod 755 "$APP/DouGlass"
cd "$OUTPUT"
rm -f DouGlass-0.24.2-unsigned.ipa
COPYFILE_DISABLE=1 /usr/bin/zip -qry DouGlass-0.24.2-unsigned.ipa Payload
shasum -a 256 DouGlass-0.24.2-unsigned.ipa > SHA256.txt
printf 'Built unsigned IPA: %s\n' "$OUTPUT/DouGlass-0.24.2-unsigned.ipa"
