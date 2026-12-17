#!/bin/bash
# mpv-core: libmpv 交叉构建脚本（iOS/tvOS 真机 + 模拟器）
# 产物：libmpv.2.dylib 装进对应 prefix/lib
# 用法: ./scripts/build-mpv-cross.sh [ios|ios-sim|tvos|tvos-sim]
#
# 参照既有 ios-build/tvos-build 配置（见 deps/mpv/{ios,tvos}-build/meson-private/cmd_line.txt）：
#   meson cross_file=<prefix>/cross.txt（gen-cross.sh 产物）
#   -Dlibmpv=true -Dcplayer=false -Dvulkan=enabled -Dgpl=false
#   -Dios-gl=disabled -Dshaderc=disabled -Dspirv-cross=disabled
#   -Davfoundation=disabled -Daudiounit=enabled -Dcoreaudio=disabled（tvOS 音频走 audiounit）
#   其余 -Dlua/javascript/vapoursynth/zimg/jpeg/iconv/rubberband/libbluray/libcurl=disabled
# 注意：tvos-sim 的 meson host_machine.system 仍是 tvos（gen-cross.sh 设的），
#       但 SDK 是 AppleTVSimulator——mpv 的 audio 后端用 audiounit（与真机一致）
# 前置：build-deps-*.sh + vulkan 链 + MoltenVK + libplacebo + libdovi + FFmpeg 已装进 prefix
set -euo pipefail
MODE="${1:?usage: build-mpv-cross.sh ios|ios-sim|tvos|tvos-sim}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/mpv"

case "$MODE" in
  ios)      PREFIX="$ROOT/build/prefix-ios-arm64";      SDK="$(xcrun --sdk iphoneos --show-sdk-path)";;
  ios-sim)  PREFIX="$ROOT/build/prefix-ios-sim-arm64";  SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)";;
  tvos)     PREFIX="$ROOT/build/prefix-tvos-arm64";     SDK="$(xcrun --sdk appletvos --show-sdk-path)";;
  tvos-sim) PREFIX="$ROOT/build/prefix-tvos-sim-arm64"; SDK="$(xcrun --sdk appletvsimulator --show-sdk-path)";;
  *) echo "unknown mode: $MODE"; exit 1;;
esac

[ -f "$PREFIX/cross.txt" ] || { echo "缺 $PREFIX/cross.txt，先跑 scripts/gen-cross.sh $MODE arm64"; exit 1; }
# source env.sh：export LDFLAGS/CPPFLAGS（干净 -L prefix/lib + -isysroot + min-version）。
# meson setup 会从环境拾取 LDFLAGS/CPPFLAGS 进 LINK_ARGS/编译参数；cross.txt 的
# c_link_args 在 meson 1.12 交叉构建下不进最终 LINK_ARGS（真机构建也是靠 env.sh 的
# LDFLAGS 才有干净 -L）。env.sh 同时设 PKG_CONFIG_PATH=prefix/lib/pkgconfig，
# 下面的 combined PKG_CONFIG_PATH（prefix + ffmpeg）在其后覆盖，顺序不能反。
[ -f "$PREFIX/env.sh" ] && . "$PREFIX/env.sh"

# meson 1.12 交叉构建下，appleframeworks 依赖（audiounit→AudioToolbox、corevideo→CoreVideo 等）
# 只把各自模块的 -framework 放进对应依赖的 link_args，不会把 AVFAudio/Metal/MetalKit/CoreMedia
# 提升到 objc_link_args。旧真机构建当年是靠 shell 的 LDFLAGS 注入了这批 framework 才链过
# （audio_out_ao_audiounit.m 需 AVAudioSession→AVFAudio，video_out_hwdec_hwdec_vt_pl.m 需
#  MTLCreateSystemDefaultDevice→Metal）。重写后的 gen-cross.sh 不再注入，这里显式补回，
# 避免依赖 -Wl,-undefined,dynamic_lookup（tvOS-simulator 已废弃该用法，且会掩盖真实缺失符号）。
export LDFLAGS="$LDFLAGS -framework AVFAudio -framework Metal -framework MetalKit -framework CoreMedia"

BUILD="$SRC/${MODE}-build"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$ROOT/build/ffmpeg-${MODE/-sim/-sim}-arm64/install/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
# FFmpeg 的 prefix（build-ffmpeg-cross.sh 产物）
case "$MODE" in
  ios)      FFMPEG="$ROOT/build/ffmpeg-ios-arm64/install";;
  ios-sim)  FFMPEG="$ROOT/build/ffmpeg-ios-arm64-simulator/install";;
  tvos)     FFMPEG="$ROOT/build/ffmpeg-tvos-arm64/install";;
  tvos-sim) FFMPEG="$ROOT/build/ffmpeg-tvos-arm64-simulator/install";;
esac
[ -d "$FFMPEG" ] || { echo "缺 FFmpeg: $FFMPEG，先跑 scripts/build-ffmpeg-cross.sh $MODE"; exit 1; }
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$FFMPEG/lib/pkgconfig"

echo "[mpv-$MODE] prefix=$PREFIX build=$BUILD"
echo "[mpv-$MODE] ffmpeg=$FFMPEG"

rm -rf "$BUILD"
meson setup "$SRC" "$BUILD" \
  --prefix="$PREFIX" \
  --buildtype=release \
  --cross-file "$PREFIX/cross.txt" \
  -Dlibmpv=true \
  -Dcplayer=false \
  -Dvulkan=enabled \
  -Dgpl=false \
  -Dios-gl=disabled \
  -Dshaderc=disabled \
  -Dspirv-cross=disabled \
  -Davfoundation=disabled \
  -Daudiounit=enabled \
  -Dcoreaudio=disabled \
  -Dlua=disabled \
  -Djavascript=disabled \
  -Dvapoursynth=disabled \
  -Dzimg=disabled \
  -Djpeg=disabled \
  -Diconv=disabled \
  -Drubberband=disabled \
  -Dlibbluray=disabled \
  -Dlibcurl=disabled
ninja -C "$BUILD" -j"$(sysctl -n hw.ncpu)"
meson install -C "$BUILD" --no-rebuild

echo "[mpv-$MODE] 产物："
ls "$PREFIX"/lib/libmpv* 2>/dev/null || echo "  !! 未见 libmpv"
