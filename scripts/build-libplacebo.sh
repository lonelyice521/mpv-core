#!/bin/bash
# mpv-core: libplacebo 交叉构建脚本（iOS/tvOS 真机 + 模拟器）
# 产物：libplacebo.<ver>.dylib 装进对应 prefix
# 用法: ./scripts/build-libplacebo.sh [ios|ios-sim|tvos|tvos-sim]
#
# 参照既有 ios-build/tvos-build 配置：
#   meson cross_file=<prefix>/cross.txt
#   -Dvulkan=enabled -Dglslang=enabled -Dshaderc=disabled -Dlcms=enabled
#   -Ddovi=enabled -Dlibdovi=enabled -Dtests=false -Dprefer_static=true
#   -Dvulkan-sdk=<prefix>/vulkan-sdk-fake
# 前置：build-deps-*.sh（字体/解码）+ build-deps-*-vulkan.sh（Vulkan 链 + vulkan-sdk-fake）
#       + build-deps-libdovi.sh（libdovi）已跑完
set -euo pipefail
MODE="${1:?usage: build-libplacebo.sh ios|ios-sim|tvos|tvos-sim}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/build/src-ios-arm64"
PL="$SRC/libplacebo"

case "$MODE" in
  ios)      PREFIX="$ROOT/build/prefix-ios-arm64";      SDK="$(xcrun --sdk iphoneos --show-sdk-path)";;
  ios-sim)  PREFIX="$ROOT/build/prefix-ios-sim-arm64";  SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)";;
  tvos)     PREFIX="$ROOT/build/prefix-tvos-arm64";     SDK="$(xcrun --sdk appletvos --show-sdk-path)";;
  tvos-sim) PREFIX="$ROOT/build/prefix-tvos-sim-arm64"; SDK="$(xcrun --sdk appletvsimulator --show-sdk-path)";;
  *) echo "unknown mode: $MODE"; exit 1;;
esac

[ -f "$PREFIX/cross.txt" ] || { echo "缺 $PREFIX/cross.txt，先跑 scripts/gen-cross.sh"; exit 1; }
[ -d "$PREFIX/vulkan-sdk-fake/lib" ] || { echo "缺 $PREFIX/vulkan-sdk-fake/lib，先跑 vulkan 链脚本"; exit 1; }

BUILD="$PL/${MODE}-build"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

echo "[libplacebo-$MODE] prefix=$PREFIX build=$BUILD"

rm -rf "$BUILD"
meson setup "$PL" "$BUILD" \
  --prefix="$PREFIX" \
  --buildtype=release \
  --cross-file "$PREFIX/cross.txt" \
  -Dvulkan=enabled \
  -Dglslang=enabled \
  -Dshaderc=disabled \
  -Dlcms=enabled \
  -Ddovi=enabled \
  -Dlibdovi=enabled \
  -Dtests=false \
  -Dprefer_static=true \
  -Dvulkan-sdk="$PREFIX/vulkan-sdk-fake"
ninja -C "$BUILD" -j"$(sysctl -n hw.ncpu)"
meson install -C "$BUILD" --no-rebuild

echo "[libplacebo-$MODE] 产物："
ls "$PREFIX"/lib/libplacebo* 2>/dev/null || echo "  !! 未见 libplacebo"