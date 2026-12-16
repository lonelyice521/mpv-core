#!/bin/bash
# mpv-core: 全依赖源码构建脚本（macOS host，统一前缀 build/prefix）
# 构建顺序即依赖顺序；每个依赖独立可重跑
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/build/prefix"
SRC="$ROOT/build/src"
mkdir -p "$PREFIX" "$SRC"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export LDFLAGS="-L$PREFIX/lib"
export CPPFLAGS="-I$PREFIX/include"
JOBS="$(sysctl -n hw.ncpu)"

clone() { [ -d "$SRC/$1" ] || git clone --depth 1 "${@:2}" "$SRC/$1"; }

# 1. zlib (Zlib) — freetype/ffmpeg 依赖
clone zlib https://github.com/madler/zlib
cd "$SRC/zlib" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=ON >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[1/15] zlib OK"

# 2. lcms2 (MIT)
clone lcms https://github.com/mm2/Little-CMS
cd "$SRC/lcms" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[2/15] lcms2 OK"

# 3. freetype (FTL) — 依赖 zlib
clone freetype https://github.com/freetype/freetype
cd "$SRC/freetype" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DFT_DISABLE_ZLIB=OFF -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[3/15] freetype OK"

# 4. harfbuzz (MIT) — 依赖 freetype（禁用 glib/cairo/icu 可选集成）
clone harfbuzz https://github.com/harfbuzz/harfbuzz
cd "$SRC/harfbuzz" && meson setup build --prefix="$PREFIX" --buildtype=release -Dtests=disabled -Ddocs=disabled -Dintrospection=disabled -Dcairo=disabled -Dglib=disabled -Dicu=disabled >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
# 删可选集成库（链 brew cairo/glib/libpng，mpv 不用）
rm -f "$PREFIX"/lib/libharfbuzz-{cairo,gobject,raster,vector,gpu}*
echo "[4/15] harfbuzz OK"

# 5. fontconfig (MIT) — 依赖 freetype
clone fontconfig https://gitlab.freedesktop.org/fontconfig/fontconfig
cd "$SRC/fontconfig" && meson setup build --prefix="$PREFIX" --buildtype=release -Ddoc=disabled >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
echo "[5/15] fontconfig OK"

# 6. fribidi (LGPL) — git clone 需 help2man + -Ddocs=false
clone fribidi https://github.com/fribidi/fribidi
cd "$SRC/fribidi" && meson setup build --prefix="$PREFIX" --buildtype=release -Ddocs=false >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
echo "[6/15] fribidi OK"

# 7. libunibreak (zlib/libpng) — libass 换行依赖，autotools
clone libunibreak https://github.com/adah1972/libunibreak
cd "$SRC/libunibreak" && autoreconf -i >/dev/null 2>&1 && ./configure --prefix="$PREFIX" --disable-static >/dev/null && make -j$JOBS >/dev/null && make install >/dev/null
echo "[7/15] libunibreak OK"

# 8. libass (ISC) — 依赖 fribidi/freetype/harfbuzz/fontconfig/libunibreak
clone libass https://github.com/libass/libass
cd "$SRC/libass" && meson setup build --prefix="$PREFIX" --buildtype=release -Ddefault_library=shared >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
echo "[8/15] libass OK"

# 9. dav1d (BSD-2) — AV1 解码
clone dav1d https://code.videolan.org/videolan/dav1d
cd "$SRC/dav1d" && meson setup build --prefix="$PREFIX" --buildtype=release >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
echo "[9/15] dav1d OK"

# 10. opus (BSD-3) — 音频编解码
clone opus https://github.com/xiph/opus
cd "$SRC/opus" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[10/15] opus OK"

# 11. Vulkan-Headers (Apache-2.0)
clone Vulkan-Headers https://github.com/KhronosGroup/Vulkan-Headers
cd "$SRC/Vulkan-Headers" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null && cmake --build build --target install >/dev/null
echo "[11/15] Vulkan-Headers OK"

# 12. Vulkan-Loader (Apache-2.0) — 依赖 Vulkan-Headers
clone Vulkan-Loader https://github.com/KhronosGroup/Vulkan-Loader
cd "$SRC/Vulkan-Loader" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_TESTS=OFF >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[12/15] Vulkan-Loader OK"

# 13. SPIRV-Headers + SPIRV-Tools + glslang (Apache-2.0) — shaderc 依赖
clone SPIRV-Headers https://github.com/KhronosGroup/SPIRV-Headers
cd "$SRC/SPIRV-Headers" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null && cmake --build build --target install >/dev/null
clone SPIRV-Tools https://github.com/KhronosGroup/SPIRV-Tools
cd "$SRC/SPIRV-Tools" && mkdir -p external && cp -r ../SPIRV-Headers external/spirv-Headers 2>/dev/null || true
cd "$SRC/SPIRV-Tools" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DSPIRV_SKIP_TESTS=ON >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
clone glslang https://github.com/KhronosGroup/glslang
cd "$SRC/glslang" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF -DENABLE_CTEST=OFF -DENABLE_OPT=OFF >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[13/15] SPIRV-Headers/Tools/glslang OK"

# 14. shaderc (Apache-2.0) — 依赖 glslang/spirv-tools（third_party 需真实拷贝）
clone shaderc https://github.com/google/shaderc
cd "$SRC/shaderc" && cp -r ../SPIRV-Tools third_party/spirv-tools 2>/dev/null || true; cp -r ../SPIRV-Headers third_party/spirv-headers 2>/dev/null || true; cp -r ../glslang third_party/glslang 2>/dev/null || true
cd "$SRC/shaderc" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[14/15] shaderc OK"

# 15. MoltenVK (Apache-2.0) — macOS Vulkan ICD
clone MoltenVK https://github.com/KhronosGroup/MoltenVK
cd "$SRC/MoltenVK" && cmake -B build -DCMAKE_INSTALL_PREFIX="$PREFIX" -DMOLTENVK_BUILD_SHARED=ON -DMOLTENVK_BUILD_STATIC=OFF -DMOLTENVK_TESTS=OFF >/dev/null && cmake --build build -j$JOBS >/dev/null && cmake --build build --target install >/dev/null
echo "[15/15] MoltenVK OK"

# 16. libplacebo (LGPL) — 依赖 vulkan-loader/shaderc/lcms2（需 submodules）
clone libplacebo https://github.com/haasn/libplacebo
cd "$SRC/libplacebo" && git submodule update --init --depth 1 >/dev/null 2>&1 || true
cd "$SRC/libplacebo" && meson setup build --prefix="$PREFIX" --buildtype=release -Dvulkan=enabled >/dev/null && ninja -C build -j$JOBS >/dev/null && meson install -C build --no-rebuild >/dev/null
echo "[16/16] libplacebo OK"

echo ""
echo "=== 全依赖源码构建完成，统一前缀: $PREFIX ==="
echo "=== brew 残留检查 ==="
for lib in "$PREFIX"/lib/*.dylib; do
  hits=$(otool -L "$lib" 2>/dev/null | grep -c "homebrew")
  [ "$hits" -gt 0 ] && echo "!! $(basename $lib): $hits 个 brew 链接"
done
echo "(无输出 = 全自建)"
