#!/bin/bash
# mpv-core: iOS/tvOS Vulkan 链构建脚本（复用 build/src-ios-arm64 源码树）
# 顺序：Vulkan-Headers → SPIRV-Headers → SPIRV-Tools → glslang → shaderc
#       → vulkan-sdk-fake 组装 → Vulkan-Loader → MoltenVK → libplacebo
# 用法: ./scripts/build-deps-vulkan.sh [ios|ios-sim|tvos|tvos-sim]   （缺省 tvos）
# 前置：build-deps-cross.sh 已跑完（字体/解码链）
set -euo pipefail
MODE="${1:-tvos}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
case "$MODE" in
  ios)
    PREFIX="$ROOT/build/prefix-ios-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS27.2.sdk
    CMAKE_SYS=iOS
    ;;
  ios-sim)
    PREFIX="$ROOT/build/prefix-ios-sim-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator27.2.sdk
    CMAKE_SYS=iOS
    ;;
  tvos)
    PREFIX="$ROOT/build/prefix-tvos-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/AppleTVOS.platform/Developer/SDKs/AppleTVOS27.2.sdk
    CMAKE_SYS=tvOS
    ;;
  tvos-sim)
    PREFIX="$ROOT/build/prefix-tvos-sim-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/AppleTVSimulator.platform/Developer/SDKs/AppleTVSimulator27.2.sdk
    CMAKE_SYS=tvOS
    ;;
  *) echo "unknown mode: $MODE (usage: build-deps-vulkan.sh [ios|ios-sim|tvos|tvos-sim])"; exit 1;;
esac
[ -d "$SDK" ] || { echo "SDK not found: $SDK"; exit 1; }
SRC="$ROOT/build/src-ios-arm64"
XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin
JOBS="$(sysctl -n hw.ncpu)"
# 每个模式独立构建目录（ios-build / ios-sim-build / tvos-build / tvos-sim-build），避免互相覆盖
BD="${MODE}-build"
mkdir -p "$PREFIX/lib" "$PREFIX/include" "$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
# Vulkan 链 cmake 交叉（CMAKE_SYSTEM_NAME=iOS/tvOS 触发对应 Initialize.cmake）
CROSS="-DCMAKE_SYSTEM_NAME=$CMAKE_SYS -DCMAKE_OSX_SYSROOT=$SDK -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0"

# 1. Vulkan-Headers (Apache-2.0) — 纯头文件
cd "$SRC/Vulkan-Headers" && rm -rf "$BD"
cmake -B "$BD" $CROSS -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
cmake --build "$BD" --target install >/dev/null
echo "[V1] Vulkan-Headers OK"

# 2. SPIRV-Headers (Apache-2.0) — 纯头文件
cd "$SRC/SPIRV-Headers" && rm -rf "$BD"
cmake -B "$BD" $CROSS -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
cmake --build "$BD" --target install >/dev/null
echo "[V2] SPIRV-Headers OK"

# 3. SPIRV-Tools (Apache-2.0) — 依赖 SPIRV-Headers
# external/CMakeLists.txt 在 git 里（rm -rf external 会误删），用 git checkout 恢复
# external 期望小写 spirv-headers（external/CMakeLists.txt:79）
cd "$SRC/SPIRV-Tools" && rm -rf "$BD"
git checkout external/CMakeLists.txt 2>/dev/null || true
rm -rf external/spirv-Headers external/spirv-headers
cp -r ../SPIRV-Headers external/spirv-headers
cmake -B "$BD" $CROSS -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DSPIRV_SKIP_TESTS=ON -DSPIRV_SKIP_EXECUTABLES=ON \
  -DCMAKE_C_COMPILER="$XCT/clang" -DCMAKE_CXX_COMPILER="$XCT/clang++" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[V3] SPIRV-Tools OK"

# 4. glslang (Apache-2.0) — 静态库（BUILD_SHARED_LIBS=OFF），ENABLE_OPT=OFF
# GLSLANG_ENABLE_INSTALL=OFF 避免 glslang-standalone 的 BUNDLE DESTINATION 问题；
# 不 install，直接从 build 目录拷静态库
cd "$SRC/glslang" && rm -rf "$BD"
cmake -B "$BD" $CROSS -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF \
  -DENABLE_OPT=OFF -DGLSLANG_ENABLE_INSTALL=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" -DCMAKE_CXX_COMPILER="$XCT/clang++" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null
# 拷静态库进前缀（libplacebo 的 vulkan-sdk-fake 需要）
# 静态库实际在 $BD 子目录（glslang 作为子项目构建时输出在子目录，如 $BD/glslang/、$BD/SPIRV/）
find "$BD" -name "libglslang.a" -exec cp {} "$PREFIX/lib/" \; 2>/dev/null || true
find "$BD" -name "libglslang-default-resource-limits.a" -exec cp {} "$PREFIX/lib/" \; 2>/dev/null || true
# libSPIRV.a 是 libplacebo src/glsl/meson.build find_library('SPIRV') 的必需项
find "$BD" -name "libSPIRV.a" -exec cp {} "$PREFIX/lib/" \; 2>/dev/null || true
echo "[V4] glslang OK ($(ls $PREFIX/lib/libglslang*.a 2>/dev/null | wc -l | tr -d ' ') 个静态库)"

# 5. shaderc (Apache-2.0) — 跳过：mpv 只在 win32-desktop 用 shaderc
#    （deps/mpv/meson.build:1045-1046 required: get_option('shaderc').require(features['win32-desktop'])），
#    libplacebo 也不依赖 shaderc。iOS/tvOS 交叉构建不需要，且 third_party 拷贝
#    （glslang/spirv-tools 全量）会触发 StandAlone/tools 的 MACOSX_BUNDLE install 报错。
echo "[V5] shaderc 跳过（非 win32-desktop 不需要）"

# 6. 组装 vulkan-sdk-fake（libplacebo 交叉编译需要 find_library 能搜到的静态库集合）
FAKE="$PREFIX/vulkan-sdk-fake"
rm -rf "$FAKE" && mkdir -p "$FAKE/lib"
# 从 iOS 前缀照搬静态库集合（同名同 ABI，tvOS 重新构建后覆盖）
for lib in libSPIRV.a libglslang.a libglslang-default-resource-limits.a \
           libMachineIndependent.a libOSDependent.a libGenericCodeGen.a \
           libSPIRV-Tools.a libSPIRV-Tools-opt.a libSPIRV-Tools-link.a \
           libSPIRV-Tools-reduce.a libSPIRV-Tools-lint.a libSPIRV-Tools-diff.a; do
  # 优先用 tvOS 前缀的，没有则从 iOS 拷（ABI 兼容，仅平台 tag 差异）
  if [ -f "$PREFIX/lib/$lib" ]; then cp "$PREFIX/lib/$lib" "$FAKE/lib/"; fi
done
echo "[V6] vulkan-sdk-fake 组装: $(ls $FAKE/lib | wc -l | tr -d ' ') 个静态库"

# 7. Vulkan-Loader (Apache-2.0) — 依赖 Vulkan-Headers；iOS 需 sed 修 ${SYSTEM_PROCESSOR} 空展开 bug
cd "$SRC/Vulkan-Loader" && rm -rf "$BD"
# tvOS 同样有 CMakeLists.txt:288 的 ${SYSTEM_PROCESSOR} 空展开问题（若存在）
grep -n "SYSTEM_PROCESSOR" CMakeLists.txt >/dev/null 2>&1 && \
  sed -i '' 's/-framework ${SYSTEM_PROCESSOR}/-framework "AppKit"/g' CMakeLists.txt 2>/dev/null || true
cmake -B "$BD" $CROSS -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_TESTS=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" -DVulkanHeaders_DIR="$PREFIX/share/cmake/VulkanHeaders" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[V7] Vulkan-Loader OK"

# Vulkan-Loader 的 dylib 不继承 CMAKE_OSX_DEPLOYMENT_TARGET（minos 落成 SDK 版本），
# App Store 验证会报 ITMS/90208 "does not support the minimum OS Version"；
# 用 vtool 显式修正 platform/minos（iOS=2, iOS sim=7, tvOS=3, tvOS sim=8）。
case "$MODE" in
  ios)      VT_PLAT=2 ;;
  ios-sim)  VT_PLAT=7 ;;
  tvos)     VT_PLAT=3 ;;
  tvos-sim) VT_PLAT=8 ;;
esac
for f in "$PREFIX"/lib/libvulkan*.dylib; do
  [ -L "$f" ] && continue
  vtool -set-build-version "$VT_PLAT" 15.0 27.2 -replace -output "$f" "$f" >/dev/null
done
echo "[V7b] vtool minos 15.0 OK"

echo ""
echo "=== Vulkan 链（headers/tools/loader）完成；MoltenVK + libplacebo 见下一步 ==="
