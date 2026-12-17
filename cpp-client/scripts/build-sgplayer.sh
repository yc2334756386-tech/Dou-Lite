#!/bin/bash
set -euo pipefail

BUILD_DIR="$1"
SGPLAYER_REV=ae63811fca249caa1978e938474cc6dcdf773eca
FFMPEG_REV=44b04492bfc83215e136f2a68783bff71d328692
SG="$BUILD_DIR/SGPlayer-$SGPLAYER_REV"
FF="$BUILD_DIR/FFmpeg-$FFMPEG_REV"
PREFIX="$BUILD_DIR/ffmpeg"

mkdir -p "$BUILD_DIR"
fetch_source() {
    local repository="$1" revision="$2" destination="$3"
    if [[ ! -d "$destination" ]]; then
        local archive="$BUILD_DIR/$revision.tar.gz"
        curl --fail --silent --show-error --location --connect-timeout 15 --max-time 120 --retry 2 \
            "https://codeload.github.com/$repository/tar.gz/$revision" -o "$archive"
        tar -xzf "$archive" -C "$BUILD_DIR"
        rm -f "$archive"
    fi
}
fetch_source libobjc/SGPlayer "$SGPLAYER_REV" "$SG"
fetch_source FFmpeg/FFmpeg "$FFMPEG_REV" "$FF"

if [[ ! -f "$PREFIX/.built" ]]; then
    echo "Building FFmpeg for iPhoneOS arm64"
    cd "$FF"
    SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
    ./configure --prefix="$PREFIX" --target-os=darwin --arch=arm64 --enable-cross-compile \
        --cc="$(xcrun --sdk iphoneos --find clang)" --sysroot="$SDK" \
        --extra-cflags='-arch arm64 -miphoneos-version-min=18.0' \
        --extra-ldflags='-arch arm64 -miphoneos-version-min=18.0' \
        --enable-static --disable-shared --disable-gpl --disable-nonfree \
        --disable-programs --disable-doc --disable-avdevice --disable-postproc \
        --disable-encoders --disable-muxers --disable-autodetect \
        --enable-securetransport --enable-videotoolbox --enable-zlib \
        --enable-bzlib --enable-iconv
    make -j"$(sysctl -n hw.logicalcpu)"
    make install
    touch "$PREFIX/.built"
fi

if [[ "${2:-}" == "dependencies" ]]; then exit 0; fi
echo "Compiling SGPlayer for iPhoneOS arm64"

# SGPlayer 2.1 uses a bypass around its pitch unit at 1x. Keep the pitch unit
# connected throughout playback and update the active video clock in place.
python3 - "$SG" <<'PY'
import pathlib, sys
core = pathlib.Path(sys.argv[1]) / "SGPlayer" / "Classes" / "Core"
changes = {
    "SGAudio/SGAudioPlayer.m": [
        ("BOOL needsTimePitchNode = (_rate != 1.0) || (_pitch != 0.0);",
         "BOOL needsTimePitchNode = YES;"),
    ],
    "SGRenderer/SGClock.m": [
        ("self->_rate = rate;",
         """self->_rate = rate;
        if (self->_playbackTimebase && CMTimebaseGetRate(self->_playbackTimebase) != 0.0) {
            CMTimebaseSetRate(self->_playbackTimebase, rate);
        }"""),
        ("if (self->_audioRunning) {\n            ret",
         """if (!self->_playbackTimebase) {
            return;
        }
        if (self->_audioRunning) {
            ret"""),
    ],
    "SGRenderer/SGVideoRenderer.m": [
        ("CMTimeMultiplyByFloat64(newFrame.duration, self->_rate)",
         "CMTimeMultiplyByFloat64(newFrame.duration, 1.0 / self->_rate)"),
        # DouGlass displays frameOutput through its sample-buffer layer.
        # Create Metal resources only when a renderer view is attached.
        ("- (void)setupDrawingLoop\n{\n    id<MTLDevice>",
         "- (void)setupMetalView\n{\n    id<MTLDevice>"),
        ("self->_metalView.delegate = self;\n    SGWeakify(self)",
         "self->_metalView.delegate = self;\n}\n\n- (void)setupDrawingLoop\n{\n    SGWeakify(self)"),
        ("- (void)updateMetalView\n{\n    if (self->_view &&",
         """- (void)updateMetalView
{
    if (self->_view && !self->_metalView && self->_fetchTimer) {
        [self setupMetalView];
    }
    if (self->_view &&"""),
    ],
    "SGSession/SGPlayerItem.m": [
        ("return ![self->_frameOutput seekToTime:", "return [self->_frameOutput seekToTime:"),
    ],
}
for name, replacements in changes.items():
    path = core / name
    source = path.read_text()
    for original, replacement in replacements:
        if replacement in source:
            continue
        if source.count(original) != 1:
            raise RuntimeError(f"SGPlayer source mismatch: {name}")
        source = source.replace(original, replacement)
    path.write_text(source)
PY

HEADERS="$BUILD_DIR/include/SGPlayer"
mkdir -p "$HEADERS" "$BUILD_DIR/objects"
find "$SG/SGPlayer/Classes" -name '*.h' -exec ln -sf {} "$HEADERS/" \;
cd "$BUILD_DIR/objects"
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
    find "$SG/SGPlayer/Classes" \( -name '*.m' -o -name '*.c' \) -print0
)
xcrun --sdk iphoneos clang -O2 -DNDEBUG -DNS_BLOCK_ASSERTIONS=1 -fobjc-arc \
    -arch arm64 -miphoneos-version-min=18.0 -fmodules -Wno-deprecated-declarations \
    -I"$BUILD_DIR/include" -I"$HEADERS" -I"$PREFIX/include" \
    -I"$PREFIX/include/libavformat" -I"$PREFIX/include/libavcodec" \
    -I"$PREFIX/include/libavutil" -I"$PREFIX/include/libswscale" -I"$PREFIX/include/libswresample" -c "${sources[@]}"
xcrun libtool -static -o "$BUILD_DIR/libSGPlayer.a" ./*.o
