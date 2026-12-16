#!/bin/bash
# mpv-core SBOM 生成脚本
# 用法: ./scripts/gen-sbom.sh [xcframework路径]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
XCF="${1:-$ROOT/dist/mpv-core.xcframework}"
DOCS="$ROOT/docs"
LICENSES="$ROOT/dist/licenses"

echo "=== mpv-core SBOM 生成 ==="
echo "产物: $XCF"
echo ""

# 1. 收集依赖版本
echo "## 依赖版本"
for d in FFmpeg mpv libdovi; do
  if [ -d "$ROOT/deps/$d/.git" ]; then
    commit=$(git -C "$ROOT/deps/$d" log -1 --format="%h %ci" | cut -d' ' -f1,2)
    echo "- $d: $commit"
  fi
done
for pc in "$ROOT"/build/prefix/lib/pkgconfig/*.pc; do
  [ -f "$pc" ] || continue
  name=$(basename "$pc" .pc)
  ver=$(grep -m1 "^Version:" "$pc" 2>/dev/null | awk '{print $2}')
  echo "- $name: $ver"
done

# 2. 许可审计
echo ""
echo "## 许可审计"
for slice in macos-arm64 ios-arm64 tvos-arm64; do
  fw="$XCF/$slice/mpv.framework"
  [ -d "$fw" ] || continue
  echo "### $slice"
  # 检查 GPL 库依赖
  gpl_deps=$(otool -L "$fw"/*.dylib 2>/dev/null | grep -iE "x264|x265|zvbi|gpl" | grep -v "disable-gpl" | head -3 || true)
  if [ -n "$gpl_deps" ]; then
    echo "  ⚠️ 发现 GPL 依赖: $gpl_deps"
  else
    echo "  ✅ 无 GPL 库依赖"
  fi
  # 检查 FFmpeg 配置
  ffmpeg_cfg=$(strings "$fw"/libavcodec.*.dylib 2>/dev/null | grep -m1 "disable-gpl" || true)
  if [ -n "$ffmpeg_cfg" ]; then
    echo "  ✅ FFmpeg: --disable-gpl"
  fi
  # 检查 mpv gpl=false
  mpv_gpl=$(strings "$fw"/mpv 2>/dev/null | grep -m1 "Dgpl=false" || true)
  if [ -n "$mpv_gpl" ]; then
    echo "  ✅ mpv: -Dgpl=false"
  fi
done

# 3. 许可文件检查
echo ""
echo "## 许可文件"
if [ -d "$LICENSES" ]; then
  count=$(ls "$LICENSES"/*.txt 2>/dev/null | wc -l | tr -d ' ')
  echo "- 已收集 $count 个许可文件到 dist/licenses/"
else
  echo "- ⚠️ dist/licenses/ 不存在"
fi

echo ""
echo "=== SBOM 生成完成 ==="
