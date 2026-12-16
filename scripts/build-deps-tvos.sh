#!/bin/bash
# mpv-core: tvOS 依赖源码构建脚本（复用 build/src-ios-arm64 源码树）
# 构建顺序即依赖顺序；每个依赖独立 tvos-build/ 目录，可重跑
# 前置：scripts/gen-cross.sh tvos arm64 已生成 build/prefix-tvos-arm64/cross.txt
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/build/prefix-tvos-arm64"
SRC="$ROOT/build/src-ios-arm64"
SDK=/Applications/Xcode.app/Contents/Developer/Platforms/AppleTVOS.platform/Developer/SDKs/AppleTVOS27.2.sdk
XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin
JOBS="$(sysctl -n hw.ncpu)"
mkdir -p "$PREFIX/lib" "$PREFIX/include" "$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export LDFLAGS="-L$PREFIX/lib -isysroot $SDK -mtvos-version-min=15.0"
export CPPFLAGS="-I$PREFIX/include -isysroot $SDK -mtvos-version-min=15.0"

# autotools 交叉编译通用 flags
HOST=aarch64-apple-darwin
export CC="$XCT/clang"
export CXX="$XCT/clang++"
export AR="$XCT/ar"
export RANLIB="$XCT/ranlib"
export STRIP="$XCT/strip"
export CFLAGS="-isysroot $SDK -mtvos-version-min=15.0 -arch arm64"
export LDFLAGS="$LDFLAGS -isysroot $SDK -mtvos-version-min=15.0 -arch arm64"

# 1. zlib (Zlib) — cmake 交叉（CMAKE_SYSTEM_NAME=tvOS 触发 tvOS-Initialize.cmake）
cd "$SRC/zlib" && rm -rf tvos-build
cmake -B tvos-build -DCMAKE_SYSTEM_NAME=tvOS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build tvos-build -j$JOBS >/dev/null && cmake --build tvos-build --target install >/dev/null
echo "[1/16] zlib OK"

# 2. lcms2 (MIT) — cmake 交叉（禁工具，transicc 交叉编译需 BUNDLE DESTINATION）
cd "$SRC/lcms" && rm -rf tvos-build
cmake -B tvos-build -DCMAKE_SYSTEM_NAME=tvOS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DLCMS2_BUILD_TOOLS=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build tvos-build -j$JOBS >/dev/null && cmake --build tvos-build --target install >/dev/null
echo "[2/16] lcms2 OK"

# 3. freetype (FTL) — cmake 交叉（依赖 zlib）
cd "$SRC/freetype" && rm -rf tvos-build
cmake -B tvos-build -DCMAKE_SYSTEM_NAME=tvOS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DFT_DISABLE_ZLIB=OFF -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_BZIP2=ON \
  -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON \
  -DCMAKE_C_COMPILER="$XCT/clang" \
  -DCMAKE_INCLUDE_PATH="$PREFIX/include" \
  -DCMAKE_LIBRARY_PATH="$PREFIX/lib" >/dev/null
cmake --build tvos-build -j$JOBS >/dev/null && cmake --build tvos-build --target install >/dev/null
echo "[3/16] freetype OK"

# 4. harfbuzz (MIT) — meson 交叉（依赖 freetype；PKG_CONFIG_LIBDIR 隔离 brew）
cd "$SRC/harfbuzz" && rm -rf tvos-build
PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" \
meson setup tvos-build --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" \
  -Dtests=disabled -Ddocs=disabled -Dintrospection=disabled \
  -Dcairo=disabled -Dglib=disabled -Dicu=disabled >/dev/null
ninja -C tvos-build -j$JOBS >/dev/null && meson install -C tvos-build --no-rebuild >/dev/null
rm -f "$PREFIX"/lib/libharfbuzz-{cairo,gobject,raster,vector,gpu}*
echo "[4/16] harfbuzz OK"

# 5. fontconfig (MIT) — meson 交叉（依赖 freetype）
cd "$SRC/fontconfig" && rm -rf tvos-build
meson setup tvos-build --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddoc=disabled >/dev/null
ninja -C tvos-build -j$JOBS >/dev/null && meson install -C tvos-build --no-rebuild >/dev/null
echo "[5/16] fontconfig OK"

# 6. fribidi (LGPL) — meson 交叉
cd "$SRC/fribidi" && rm -rf tvos-build
meson setup tvos-build --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddocs=false >/dev/null
ninja -C tvos-build -j$JOBS >/dev/null && meson install -C tvos-build --no-rebuild >/dev/null
echo "[6/16] fribidi OK"

# 7. libunibreak (zlib/libpng) — autotools 交叉（iOS 上不产 dylib，手动 clang）
# 见 scripts/build-deps-tvos.sh 末尾的 libunibreak 处理
echo "[7/16] libunibreak (见末尾手动构建)"

# 8. libass (ISC) — meson 交叉（依赖 fribidi/freetype/harfbuzz/fontconfig/libunibreak）
cd "$SRC/libass" && rm -rf tvos-build
meson setup tvos-build --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddefault_library=shared >/dev/null
ninja -C tvos-build -j$JOBS >/dev/null && meson install -C tvos-build --no-rebuild >/dev/null
echo "[8/16] libass OK"

# 9. dav1d (BSD-2) — meson 交叉
cd "$SRC/dav1d" && rm -rf tvos-build
meson setup tvos-build --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" >/dev/null
ninja -C tvos-build -j$JOBS >/dev/null && meson install -C tvos-build --no-rebuild >/dev/null
echo "[9/16] dav1d OK"

# 10. opus (BSD-3) — cmake 交叉
cd "$SRC/opus" && rm -rf tvos-build
cmake -B tvos-build -DCMAKE_SYSTEM_NAME=tvOS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build tvos-build -j$JOBS >/dev/null && cmake --build tvos-build --target install >/dev/null
echo "[10/16] opus OK"

echo ""
echo "=== 字体/解码依赖完成；Vulkan 链见 build-deps-tvos-vulkan.sh ==="