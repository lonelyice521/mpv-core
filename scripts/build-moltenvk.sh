#!/bin/bash
# mpv-core: MoltenVK 构建脚本（iOS/tvOS 真机 + 模拟器）
# 产物：libMoltenVK.<ver>.dylib 装进对应 prefix（Vulkan ICD）
# 用法: ./scripts/build-moltenvk.sh [ios|ios-sim|tvos|tvos-sim]
#
# 平台矩阵（2026-12-18 修正）：
#   - **真机（ios / tvos）：必须用设备 SDK 交叉构建**（CMAKE_SYSTEM_NAME=iOS / tvOS +
#     对应 SDK）。原因：新的 mpv apple-tv context / libplacebo 走 Khronos Vulkan loader
#     （libvulkan.1.4.371.dylib）→ loader dlopen 本 dylib 作为 ICD。之前这里用 macOS 本地
#     构建（platform 1，链接 AppKit）在真机上根本加载不了（真机 dlopen → 失败 →
#     vkCreateInstance VK_ERROR_INCOMPATIBLE_DRIVER → "Video: no video" 有声音无画面）。
#     交叉构建时 MoltenVK 源码走 TARGET_OS_TV / __IPHONE_OS_VERSION_MAX_ALLOWED 的 iOS 分支
#     （UIView/UIScreen/CGColorSpace），所以 Common/CMakeLists.txt 对 iOS/tvOS 要 link
#     UIKit + CoreGraphics（不 link AppKit / IOKit —— 设备 SDK 没有，IOKit 仅 macOS 代码用）。
#   - **模拟器（ios-sim / tvos-sim）：仍用 macOS 本机构建**。模拟器进程本质是 macOS 进程，
#     加载 macOS 的 MoltenVK dylib 完全可行（MoltenVK 通过 Metal 调 GPU）。
#     （模拟器 slice 的 libvulkan/libplacebo 也是 macOS 的 —— 只在本机跑）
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

BUILD="$MV/${MODE}-build"
XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin

case "$MODE" in
  ios)  SYS_NAME="iOS";  SDK="$(xcrun --sdk iphoneos --show-sdk-path)";;
  tvos) SYS_NAME="tvOS"; SDK="$(xcrun --sdk appletvos --show-sdk-path)";;
  *)    SYS_NAME="";     SDK="$(xcrun --sdk macosx --show-sdk-path)";;
esac

echo "[moltenvk-$MODE] SDK=$SDK SYS_NAME=${SYS_NAME:-macOS}"
echo "[moltenvk-$MODE] prefix=$PREFIX build=$BUILD"

rm -rf "$BUILD"
if [ -n "$SYS_NAME" ]; then
  # 让 MoltenVK 的 CMake 在 iOS/tvOS 下链接 UIKit/CoreGraphics（而不是 AppKit/IOKit）：
  # MoltenVK 源码用 TARGET_OS_TV / __IPHONE_OS_VERSION_MAX_ALLOWED 选 UIView/UIScreen/CGColorSpace 分支，
  # IOKit 只在 macOS 代码里用。build/src/MoltenVK 是未跟踪的源码副本，重拉会丢补丁 → 这里幂等自动补。
  if ! grep -q "MVK_PLATFORM_GUI_LIBS" "$MV/Common/CMakeLists.txt"; then
    echo "[moltenvk-$MODE] applying iOS/tvOS UIKit+CoreGraphics link patch to MoltenVK Common/CMakeLists.txt"
    python3 - "$MV/Common/CMakeLists.txt" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = """find_library(APPKIT_LIBRARY AppKit REQUIRED)
find_library(IOKIT_LIBRARY IOKit REQUIRED)
find_library(IOSURFACE_LIBRARY IOSurface REQUIRED)
find_library(QUARTZCORE_LIBRARY QuartzCore REQUIRED)
target_link_libraries(MoltenVK_Common PUBLIC
\t${FOUNDATION_LIBRARY}
\t${METAL_LIBRARY}
\t${APPKIT_LIBRARY}
\t${IOKIT_LIBRARY}
\t${IOSURFACE_LIBRARY}
\t${QUARTZCORE_LIBRARY}
)"""
new = """if(CMAKE_SYSTEM_NAME STREQUAL "tvOS" OR CMAKE_SYSTEM_NAME STREQUAL "iOS")
\tfind_library(UIKIT_LIBRARY UIKit REQUIRED)
\tfind_library(COREGRAPHICS_LIBRARY CoreGraphics REQUIRED)
\tfind_library(IOSURFACE_LIBRARY IOSurface REQUIRED)
\tset(MVK_PLATFORM_GUI_LIBS ${UIKIT_LIBRARY} ${COREGRAPHICS_LIBRARY} ${IOSURFACE_LIBRARY})
else()
\tfind_library(APPKIT_LIBRARY AppKit REQUIRED)
\tfind_library(IOKIT_LIBRARY IOKit REQUIRED)
\tfind_library(IOSURFACE_LIBRARY IOSurface REQUIRED)
\tset(MVK_PLATFORM_GUI_LIBS ${APPKIT_LIBRARY} ${IOKIT_LIBRARY} ${IOSURFACE_LIBRARY})
endif()
find_library(QUARTZCORE_LIBRARY QuartzCore REQUIRED)
target_link_libraries(MoltenVK_Common PUBLIC
\t${FOUNDATION_LIBRARY}
\t${METAL_LIBRARY}
\t${MVK_PLATFORM_GUI_LIBS}
\t${QUARTZCORE_LIBRARY}
)"""
if old not in s:
    sys.stderr.write("MoltenVK Common/CMakeLists.txt: expected AppKit link block not found; patch manually\n")
    sys.exit(1)
open(p, "w").write(s.replace(old, new, 1))
PY
  fi
  # 真机：设备 SDK 交叉构建（产物 LC_BUILD_VERSION platform 2/3，依赖 UIKit/CoreGraphics）
  cmake -S "$MV" -B "$BUILD" \
    -DCMAKE_SYSTEM_NAME="$SYS_NAME" \
    -DCMAKE_OSX_SYSROOT="$SDK" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN" \
    -DCMAKE_C_COMPILER="$XCT/clang" \
    -DCMAKE_CXX_COMPILER="$XCT/clang++" \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DSKIP_SPIRV_TOOLS_INSTALL=ON \
    -DCMAKE_BUILD_TYPE=Release
else
  # 模拟器：macOS 本机构建（AppKit 可用）
  cmake -S "$MV" -B "$BUILD" \
    -DCMAKE_OSX_SYSROOT="$SDK" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN" \
    -DCMAKE_C_COMPILER="$XCT/clang" \
    -DCMAKE_CXX_COMPILER="$XCT/clang++" \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DSKIP_SPIRV_TOOLS_INSTALL=ON \
    -DCMAKE_BUILD_TYPE=Release
fi
cmake --build "$BUILD" -j"$(sysctl -n hw.ncpu)"
cmake --build "$BUILD" --target install

echo "[moltenvk-$MODE] 产物："
ls "$PREFIX"/lib/libMoltenVK* 2>/dev/null || echo "  !! 未见 libMoltenVK"
