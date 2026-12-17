#!/bin/bash
# mpv-core: 生成 meson/autotools 交叉编译 cross file
# 用法: gen-cross.sh <ios|ios-sim|tvos|tvos-sim> <arm64|x86_64>
# 产出: build/prefix-<platform>-<arch>/cross.txt 与 env.sh
#
# 关键设计（iOS/tvOS 真机/模拟器通用）：
#   - cross file 必须含 [built-in options] 段，否则 meson 内部 has_header_symbol
#     等测试不带交叉参数，框架检测从 host /System/Library/Frameworks 找而失败
#   - c_args/cpp_args/objc_args 带 -isysroot/-arch/-DPREFIX 与 -I 前缀
#   - c_link_args/cpp_link_args 带 -L 前缀 lib 与 vulkan-sdk-fake/lib
#   - 模拟器用 iPhoneSimulator/AppleTVSimulator SDK + -target arm64-apple-<plat>15.0-simulator
#     （注意：-m*-simulator-version-min 不是有效 clang flag，实测报 unknown argument）
set -euo pipefail
PLATFORM="${1:?usage: gen-cross.sh <ios|ios-sim|tvos|tvos-sim> <arm64|x86_64>}"
ARCH="${2:?usage: gen-cross.sh <ios|ios-sim|tvos|tvos-sim> <arm64|x86_64>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

case "$PLATFORM" in
  ios)
    SDK_PLAT=iPhoneOS
    MINFLAG="-miphoneos-version-min=15.0"
    TRIPLE=""
    MESON_SYS=ios
    ;;
  ios-sim)
    SDK_PLAT=iPhoneSimulator
    MINFLAG=""
    TRIPLE="arm64-apple-ios15.0-simulator"
    MESON_SYS=ios
    ;;
  tvos)
    SDK_PLAT=AppleTVOS
    MINFLAG="-mtvos-version-min=15.0"
    TRIPLE=""
    MESON_SYS=tvos
    ;;
  tvos-sim)
    SDK_PLAT=AppleTVSimulator
    MINFLAG=""
    TRIPLE="arm64-apple-tvos15.0-simulator"
    MESON_SYS=tvos
    ;;
  *) echo "unknown platform: $PLATFORM" >&2; exit 1 ;;
esac

SDK="/Applications/Xcode.app/Contents/Developer/Platforms/${SDK_PLAT}.platform/Developer/SDKs/${SDK_PLAT}$(ls /Applications/Xcode.app/Contents/Developer/Platforms/${SDK_PLAT}.platform/Developer/SDKs/ | grep -Eo '[0-9]+\.[0-9]+' | sort -V | tail -1).sdk"
[ -d "$SDK" ] || { echo "SDK not found for $PLATFORM" >&2; exit 1; }

PREFIX="$ROOT/build/prefix-$PLATFORM-$ARCH"
mkdir -p "$PREFIX"

XCT=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin
CLANG="$XCT/clang"

# 编译参数（-I 前缀四目录：include / freetype2 / fribidi / harfbuzz）
# meson 要求列表形式，每个参数独立元素
# 模拟器用 -target <triple>（两个列表元素）；真机用 -m<plat>-version-min（单元素）
if [ -n "$TRIPLE" ]; then
  MINARGS="'-target', '$TRIPLE'"
else
  MINARGS="'$MINFLAG'"
fi
C_ARGS="'-isysroot', '$SDK', $MINARGS, '-arch', '$ARCH', '-DPREFIX', '-I$PREFIX/include', '-I$PREFIX/include/freetype2', '-I$PREFIX/include/fribidi', '-I$PREFIX/include/harfbuzz'"
L_ARGS="'-isysroot', '$SDK', $MINARGS, '-arch', '$ARCH', '-L$PREFIX/lib', '-L$PREFIX/vulkan-sdk-fake/lib'"

cat > "$PREFIX/cross.txt" <<EOF
[binaries]
c = '$CLANG'
objc = '$CLANG'
cpp = '$XCT/clang++'
ar = '$XCT/ar'
strip = '$XCT/strip'
ranlib = '$XCT/ranlib'
pkg-config = 'pkg-config'

[host_machine]
system = '$MESON_SYS'
cpu_family = '$( [ "$ARCH" = arm64 ] && echo aarch64 || echo x86_64 )'
cpu = '$ARCH'
endian = 'little'

[properties]
sys_root = '$SDK'
c_args = [$C_ARGS]
cpp_args = [$C_ARGS]
objc_args = [$C_ARGS]
c_link_args = [$L_ARGS]
cpp_link_args = [$L_ARGS]

[built-in options]
c_args = [$C_ARGS]
cpp_args = [$C_ARGS]
objc_args = [$C_ARGS]
c_link_args = [$L_ARGS]
cpp_link_args = [$L_ARGS]
EOF

# 模拟器：TRIPLE_FLAG="-target $TRIPLE"；真机：空
if [ -n "$TRIPLE" ]; then
  TRIPLE_FLAG="-target $TRIPLE"
else
  TRIPLE_FLAG=""
fi
cat > "$PREFIX/env.sh" <<EOF
export PREFIX="$PREFIX"
export SDK="$SDK"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export LDFLAGS="-L$PREFIX/lib -isysroot $SDK $MINFLAG $TRIPLE_FLAG"
export CPPFLAGS="-I$PREFIX/include -isysroot $SDK $MINFLAG $TRIPLE_FLAG"
EOF

echo "generated: $PREFIX/cross.txt"
echo "generated: $PREFIX/env.sh"
echo "SDK: $SDK"
