#!/bin/bash
# mpv-core: FFmpeg LGPLv2.1+ 交叉构建脚本（iOS / tvOS / 模拟器）
# 许可关键：--disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi
# 用法: ./scripts/build-ffmpeg-cross.sh ios|tvos|ios-sim|tvos-sim
#
# dav1d 依赖：build-deps-*.sh 已构建 libdav1d 到对应 prefix
# libplacebo 依赖 dovi+libdovi：build-deps.sh / build-deps-*.sh 已构建
set -euo pipefail

MODE="${1:?usage: build-ffmpeg-cross.sh ios|tvos|ios-sim|tvos-sim}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/FFmpeg"

case "$MODE" in
  ios)
    BUILD="$ROOT/build/ffmpeg-ios-arm64"
    PREFIX="$ROOT/build/prefix-ios-arm64"
    SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
    MIN_OS="-miphoneos-version-min=15.0"
    TARGET="iPhoneOS"
    ;;
  tvos)
    BUILD="$ROOT/build/ffmpeg-tvos-arm64"
    PREFIX="$ROOT/build/prefix-tvos-arm64"
    SDK="$(xcrun --sdk appletvos --show-sdk-path)"
    MIN_OS="-mtvos-version-min=15.0"
    TARGET="tvOS"
    ;;
  ios-sim)
    BUILD="$ROOT/build/ffmpeg-ios-arm64-simulator"
    PREFIX="$ROOT/build/prefix-ios-sim-arm64"
    SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
    MIN_OS="-miphonesimulator-version-min=15.0"
    TARGET="iOS"
    ;;
  tvos-sim)
    BUILD="$ROOT/build/ffmpeg-tvos-arm64-simulator"
    PREFIX="$ROOT/build/prefix-tvos-sim-arm64"
    SDK="$(xcrun --sdk appletvsimulator --show-sdk-path)"
    MIN_OS="-mtvos-simulator-version-min=15.0"
    TARGET="tvOS"
    ;;
  *) echo "unknown mode: $MODE"; exit 1;;
esac

XCTOOLCHAIN="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin"
CLANG="$XCTOOLCHAIN/clang"

echo "[ffmpeg-$MODE] SDK=$SDK"
echo "[ffmpeg-$MODE] prefix=$PREFIX (dav1d/libdovi 来源)"

mkdir -p "$BUILD" && cd "$BUILD"

# dav1d 在 PREFIX/lib（build-deps-cross.sh 产物）；pkg-config 找 dav1d.pc + dovi.pc
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

"$SRC/configure" \
  --prefix="$BUILD/install" \
  --disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi \
  --disable-static --enable-shared \
  --enable-avcodec --enable-avformat --enable-avutil --enable-swresample --enable-swscale \
  --enable-network \
  --enable-videotoolbox --enable-audiotoolbox \
  --enable-zlib --enable-bzlib \
  --enable-libdav1d \
  --enable-cross-compile --target-os=darwin --arch=aarch64 \
  --cc="$CLANG" --cxx="$CLANG" --as="$CLANG" \
  --ranlib=ranlib --ar=ar --strip=strip \
  --sysroot="$SDK" \
  --extra-cflags="-isysroot $SDK $MIN_OS -arch arm64" \
  --extra-ldflags="-isysroot $SDK $MIN_OS" \
  --disable-xlib --disable-libxcb --disable-libxcb-shm --disable-libxcb-xfixes --disable-libxcb-shape \
  --disable-sdl2 --disable-ffplay \
  --disable-appkit --disable-coreimage --disable-iconv \
  --pkg-config-flags=--static

make -j"$(sysctl -n hw.ncpu)" && make install

echo "[ffmpeg-$MODE] done: $BUILD/install"
echo "[ffmpeg-$MODE] 验证 dav1d 链接："
otool -L "$BUILD/install/lib/libavcodec.dylib" 2>/dev/null | grep -i dav1d || echo "  !! 未链接 libdav1d"