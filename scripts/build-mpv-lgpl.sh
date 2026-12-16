#!/bin/bash
# mpv-core: libmpv LGPLv2.1+ 构建脚本（macOS host）
# 许可关键：-Dgpl=false -Dlibmpv=true
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/mpv"
FFMPEG="$ROOT/build/ffmpeg-lgpl/install"
BUILD="$ROOT/build/mpv-lgpl"
mkdir -p "$BUILD" && cd "$BUILD"
export PKG_CONFIG_PATH="$FFMPEG/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
export DYLD_LIBRARY_PATH="$FFMPEG/lib:${DYLD_LIBRARY_PATH:-}"
meson setup . "$SRC" \
  --prefix="$BUILD/install" \
  -Dgpl=false -Dlibmpv=true -Dcplayer=false \
  -Djavascript=disabled -Dlua=disabled -Dmujs=disabled \
  -Diconv=enabled -Dlcms2=enabled \
  -Dlibarchive=disabled -Dlibbluray=disabled -Ddvdnav=disabled -Dcdda=disabled \
  -Drubberband=disabled -Duchardet=disabled -Dvapoursynth=disabled -Dlibcurl=disabled \
  -Dvulkan=enabled -Dgl=disabled -Dcocoa=enabled \
  -Daudiounit=disabled -Dcoreaudio=enabled -Davfoundation=disabled \
  --buildtype=release
ninja -j"$(sysctl -n hw.ncpu)"
echo "libmpv LGPL build done: $BUILD"
