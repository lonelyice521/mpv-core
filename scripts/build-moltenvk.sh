#!/bin/bash
# mpv-core: MoltenVK 交叉构建脚本（iOS/tvOS 真机 + 模拟器）
# 产物：libMoltenVK.<ver>.dylib 装进对应 prefix（Vulkan ICD）
# 用法: ./scripts/build-moltenvk.sh [ios|ios-sim|tvos|tvos-sim]
#
# 重要：MoltenVK 在所有 Apple prefix 里都用 macOS 本机构建（platform 1），而非
# iOS/tvOS 交叉。原因：
#   1. MoltenVK 源码 mvk_vulkan.h 用 __IPHONE_OS_VERSION_MAX_ALLOWED 判定平台，
#      tvOS/iOS SDK 都定义它 → 走 iOS 分支引用 UIView/UIScreen（UIKit）+ CGColorSpace
#      （CoreGraphics），但 Common/CMakeLists.txt 只 link Foundation/Metal/IOKit/
#      IOSurface/QuartzCore，不 link UIKit/CoreGraphics → 交叉链接缺符号。
#   2. 模拟器进程本质是 macOS 进程，加载 macOS 的 MoltenVK dylib 完全可行
#      （MoltenVK 通过 Metal 调 GPU，不依赖设备特定硬件）。
#   3. 既有 ios/tvos prefix 的 libMoltenVK 从来就是 macOS 本机构建产物（占位），
#      libplacebo/libavcodec/libmpv 才是真机交叉（platform 3）。
# 因此四个模式统一用 macOS SDK 本机构建（不传 CMAKE_SYSTEM_NAME）。
# External 依赖（SPIRV-Cross/SPIRV-Tools/Volk/cereal）走 CPM 缓存 ~/.cache/CPM
set -euo pipefail
MODE="${1:?usage: build-moltenvk.sh ios|ios-sim|tvos|tvos-sim}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/build/src-ios-arm64"
MV="$SRC/MoltenVK"

case "$MODE" in
  ios)      PREFIX="$ROOT/build/prefix-ios-arm64";          MIN=15.0;;
  ios-sim)  PREFIX="$ROOT/build/prefix-ios-sim-arm64";      MIN=15.0;;
  tvos)     PREFIX="$ROOT/build/prefix-tvos-arm64";         MIN=15.0;;
  tvos-sim) PREFIX="$ROOT/build/prefix-tvos-sim-arm64";     MIN=15.0;;
  *) echo "unknown mode: $MODE"; exit 1;;
esac

# macOS 本机构建：用 macOS SDK（AppKit/UIKit 都可用），arm64
SDK="$(xcrun --sdk macosx --show-sdk-path)"
BUILD="$MV/${MODE}-build"
XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin

echo "[moltenvk-$MODE] SDK=$SDK"
echo "[moltenvk-$MODE] prefix=$PREFIX build=$BUILD"

# macOS 本机构建：不传 CMAKE_SYSTEM_NAME（默认 macOS），AppKit 可正常 find_library
# （REQUIRED 满足），无需任何源码补丁。
rm -rf "$BUILD"
cmake -S "$MV" -B "$BUILD" \
  -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN" \
  -DCMAKE_C_COMPILER="$XCT/clang" \
  -DCMAKE_CXX_COMPILER="$XCT/clang++" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DSKIP_SPIRV_TOOLS_INSTALL=ON \
  -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD" -j"$(sysctl -n hw.ncpu)"
cmake --build "$BUILD" --target install

echo "[moltenvk-$MODE] 产物："
ls "$PREFIX"/lib/libMoltenVK* 2>/dev/null || echo "  !! 未见 libMoltenVK"
