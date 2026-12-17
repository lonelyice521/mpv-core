#!/bin/bash
# mpv-core: iOS/tvOS 交叉依赖源码构建脚本（字体/解码链，复用 build/src-ios-arm64 源码树）
# 构建顺序即依赖顺序；每个模式独立 <mode>-build/ 目录，可重跑
# 用法: ./scripts/build-deps-cross.sh [ios|ios-sim|tvos|tvos-sim]   （缺省 tvos）
# 前置：scripts/gen-cross.sh <平台> arm64 已生成对应 prefix/cross.txt
set -euo pipefail
MODE="${1:-tvos}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
case "$MODE" in
  ios)
    PREFIX="$ROOT/build/prefix-ios-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS27.2.sdk
    MINFLAG="-miphoneos-version-min=15.0"
    TRIPLE=""
    CMAKE_SYS=iOS
    ;;
  ios-sim)
    PREFIX="$ROOT/build/prefix-ios-sim-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator27.2.sdk
    # 模拟器无 -m*-simulator-version-min flag（实测 clang 报 unknown argument）；
    # 用 -target arm64-apple-ios15.0-simulator（LC_BUILD_VERSION platform 7）
    MINFLAG=""
    TRIPLE="-target arm64-apple-ios15.0-simulator"
    CMAKE_SYS=iOS
    ;;
  tvos)
    PREFIX="$ROOT/build/prefix-tvos-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/AppleTVOS.platform/Developer/SDKs/AppleTVOS27.2.sdk
    MINFLAG="-mtvos-version-min=15.0"
    TRIPLE=""
    CMAKE_SYS=tvOS
    ;;
  tvos-sim)
    PREFIX="$ROOT/build/prefix-tvos-sim-arm64"
    SDK=/Applications/Xcode.app/Contents/Developer/Platforms/AppleTVSimulator.platform/Developer/SDKs/AppleTVSimulator27.2.sdk
    # 模拟器无 -m*-simulator-version-min flag（实测 clang 报 unknown argument）；
    # 用 -target arm64-apple-tvos15.0-simulator（LC_BUILD_VERSION platform 8）
    MINFLAG=""
    TRIPLE="-target arm64-apple-tvos15.0-simulator"
    CMAKE_SYS=tvOS
    ;;
  *) echo "unknown mode: $MODE (usage: build-deps-cross.sh [ios|ios-sim|tvos|tvos-sim])"; exit 1;;
esac
[ -d "$SDK" ] || { echo "SDK not found: $SDK"; exit 1; }
[ -f "$PREFIX/cross.txt" ] || { echo "缺 $PREFIX/cross.txt，先跑 scripts/gen-cross.sh ${MODE} arm64"; exit 1; }
SRC="$ROOT/build/src-ios-arm64"
XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin
JOBS="$(sysctl -n hw.ncpu)"
# 每个模式独立构建目录（ios-build / ios-sim-build / tvos-build / tvos-sim-build），避免互相覆盖
BD="${MODE}-build"
mkdir -p "$PREFIX/lib" "$PREFIX/include" "$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export LDFLAGS="-L$PREFIX/lib -isysroot $SDK $MINFLAG $TRIPLE"
export CPPFLAGS="-I$PREFIX/include -isysroot $SDK $MINFLAG $TRIPLE"

# autotools 交叉编译通用 flags
HOST=aarch64-apple-darwin
export CC="$XCT/clang"
export CXX="$XCT/clang++"
export AR="$XCT/ar"
export RANLIB="$XCT/ranlib"
export STRIP="$XCT/strip"
export CFLAGS="-isysroot $SDK $MINFLAG $TRIPLE -arch arm64"
export LDFLAGS="$LDFLAGS -isysroot $SDK $MINFLAG $TRIPLE -arch arm64"

# 1. zlib (Zlib) — cmake 交叉（CMAKE_SYSTEM_NAME=iOS/tvOS 触发对应 Initialize.cmake）
cd "$SRC/zlib" && rm -rf "$BD"
cmake -B "$BD" -DCMAKE_SYSTEM_NAME=$CMAKE_SYS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[1/16] zlib OK"

# 2. lcms2 (MIT) — cmake 交叉（禁工具，transicc 交叉编译需 BUNDLE DESTINATION）
cd "$SRC/lcms" && rm -rf "$BD"
cmake -B "$BD" -DCMAKE_SYSTEM_NAME=$CMAKE_SYS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DLCMS2_BUILD_TOOLS=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[2/16] lcms2 OK"

# 3. freetype (FTL) — cmake 交叉（依赖 zlib）
cd "$SRC/freetype" && rm -rf "$BD"
cmake -B "$BD" -DCMAKE_SYSTEM_NAME=$CMAKE_SYS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DFT_DISABLE_ZLIB=OFF -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_BZIP2=ON \
  -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON \
  -DCMAKE_C_COMPILER="$XCT/clang" \
  -DCMAKE_INCLUDE_PATH="$PREFIX/include" \
  -DCMAKE_LIBRARY_PATH="$PREFIX/lib" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[3/16] freetype OK"

# 4. harfbuzz (MIT) — meson 交叉（依赖 freetype；PKG_CONFIG_LIBDIR 隔离 brew）
cd "$SRC/harfbuzz" && rm -rf "$BD"
PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" \
meson setup "$BD" --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" \
  -Dtests=disabled -Ddocs=disabled -Dintrospection=disabled \
  -Dcairo=disabled -Dglib=disabled -Dicu=disabled >/dev/null
ninja -C "$BD" -j$JOBS >/dev/null && meson install -C "$BD" --no-rebuild >/dev/null
rm -f "$PREFIX"/lib/libharfbuzz-{cairo,gobject,raster,vector,gpu}*
echo "[4/16] harfbuzz OK"

# 5. fontconfig (MIT) — meson 交叉（依赖 freetype）
cd "$SRC/fontconfig" && rm -rf "$BD"
meson setup "$BD" --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddoc=disabled >/dev/null
ninja -C "$BD" -j$JOBS >/dev/null && meson install -C "$BD" --no-rebuild >/dev/null
echo "[5/16] fontconfig OK"

# 6. fribidi (LGPL) — meson 交叉
cd "$SRC/fribidi" && rm -rf "$BD"
meson setup "$BD" --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddocs=false >/dev/null
ninja -C "$BD" -j$JOBS >/dev/null && meson install -C "$BD" --no-rebuild >/dev/null
echo "[6/16] fribidi OK"

# 7. libunibreak (zlib/libpng) — autotools 交叉（--host=aarch64-apple-darwin 避开
#    config.sub 对 *-sim triple 的不识别；真正目标平台由 CFLAGS/LDFLAGS 的
#    -isysroot/-target 控制。注意：CC 只给编译器名，参数走 CFLAGS/LDFLAGS——
#    把带空格的参数塞进 CC 会让 autoconf 把 clang 路径当链接输入文件）
UB_SRC="$SRC/libunibreak-ios"
UB_BUILD="$SRC/libunibreak-ios/${MODE}-build"
rm -rf "$UB_BUILD"
mkdir -p "$UB_BUILD"
cd "$UB_BUILD"
UB_HOST=aarch64-apple-darwin
UB_CFLAGS="-isysroot $SDK $MINFLAG $TRIPLE -arch arm64"
UB_LDFLAGS="-isysroot $SDK $MINFLAG $TRIPLE -L$PREFIX/lib"
env CC=clang CFLAGS="$UB_CFLAGS" LDFLAGS="$UB_LDFLAGS" CPPFLAGS="-I$PREFIX/include" \
  "$UB_SRC/configure" --prefix="$PREFIX" --enable-shared --disable-static \
  --host="$UB_HOST" >/dev/null
make -j$JOBS >/dev/null && make install >/dev/null
# libtool 链接会丢弃 -target（minos 落成 SDK 版本），用 vtool 显式修正 platform/minos
# 平台编号：iOS=2、iOS simulator=7、tvOS=3、tvOS simulator=8（vtool 不认平台名，只认编号）
case "$MODE" in
  ios)      VT_PLAT=2 ;;
  ios-sim)  VT_PLAT=7 ;;
  tvos)     VT_PLAT=3 ;;
  tvos-sim) VT_PLAT=8 ;;
esac
vtool -set-build-version $VT_PLAT 15.0 27.2 -replace -output "$PREFIX/lib/libunibreak.8.dylib" "$PREFIX/lib/libunibreak.8.dylib"
echo "[7/16] libunibreak OK"

# 8. libass (ISC) — meson 交叉（依赖 fribidi/freetype/harfbuzz/fontconfig/libunibreak）
cd "$SRC/libass" && rm -rf "$BD"
meson setup "$BD" --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" -Ddefault_library=shared >/dev/null
ninja -C "$BD" -j$JOBS >/dev/null && meson install -C "$BD" --no-rebuild >/dev/null
echo "[8/16] libass OK"

# 9. dav1d (BSD-2) — meson 交叉
cd "$SRC/dav1d" && rm -rf "$BD"
meson setup "$BD" --prefix="$PREFIX" --buildtype=release \
  --cross-file "$PREFIX/cross.txt" >/dev/null
ninja -C "$BD" -j$JOBS >/dev/null && meson install -C "$BD" --no-rebuild >/dev/null
echo "[9/16] dav1d OK"

# 10. opus (BSD-3) — cmake 交叉
cd "$SRC/opus" && rm -rf "$BD"
cmake -B "$BD" -DCMAKE_SYSTEM_NAME=$CMAKE_SYS -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF \
  -DCMAKE_C_COMPILER="$XCT/clang" >/dev/null
cmake --build "$BD" -j$JOBS >/dev/null && cmake --build "$BD" --target install >/dev/null
echo "[10/16] opus OK"

echo ""
echo "=== 字体/解码依赖完成；Vulkan 链见 build-deps-vulkan.sh ==="
