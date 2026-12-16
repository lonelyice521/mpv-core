#!/bin/bash
# mpv-core: FFmpeg LGPLv2.1+ 构建脚本（macOS host）
# 许可关键：--disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/FFmpeg"
BUILD="$ROOT/build/ffmpeg-lgpl"
mkdir -p "$BUILD" && cd "$BUILD"
"$SRC/configure" \
  --prefix="$BUILD/install" \
  --disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi \
  --disable-static --enable-shared \
  --enable-avcodec --enable-avformat --enable-avutil --enable-swresample --enable-swscale \
  --enable-network \
  --enable-videotoolbox --enable-audiotoolbox \
  --enable-zlib --enable-bzlib --enable-libxml2 \
  --arch=aarch64 --target-os=darwin \
  --disable-xlib --disable-libxcb --disable-libxcb-shm --disable-libxcb-xfixes --disable-libxcb-shape \
  --disable-sdl2 --disable-ffplay \
  --disable-appkit --disable-coreimage --disable-iconv \
  --pkg-config-flags=--static
make -j"$(sysctl -n hw.ncpu)" && make install
echo "FFmpeg LGPL build done: $BUILD/install"
