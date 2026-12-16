#!/usr/bin/env bash
# build-deps-libdovi.sh — libdovi（Dolby Vision RPU 解析，MIT）交叉构建
# 来源：quietvoid/dovi_tool 仓库的 dolby_vision crate（capi feature）
# 产物：libdovi.dylib + rpu_parser.h + dovi.pc（pkg-config name=dovi）
# 用法：./scripts/build-deps-libdovi.sh host|ios|tvos
set -euo pipefail

MODE="${1:?usage: build-deps-libdovi.sh host|ios|tvos}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/libdovi"
CRATE="$SRC/dolby_vision"

# cargo-c（cargo subcommand）：构建 C API 库 + .pc + 头文件
# Rust target（官方支持）：
#   host: aarch64-apple-darwin
#   ios:  aarch64-apple-ios
#   tvos: aarch64-apple-tvos
case "$MODE" in
  host) TARGET=aarch64-apple-darwin;  PREFIX="$ROOT/build/prefix";;
  ios)  TARGET=aarch64-apple-ios;     PREFIX="$ROOT/build/prefix-ios-arm64";;
  tvos) TARGET=aarch64-apple-tvos;    PREFIX="$ROOT/build/prefix-tvos-arm64";;
  *) echo "unknown mode: $MODE"; exit 1;;
esac

echo "[libdovi] mode=$MODE target=$TARGET prefix=$PREFIX"

# cargo-c 构建（capi feature 启用 C API）
# cargo-c 会生成 rpu_parser.h（subdirectory=libdovi）+ dovi.pc（name=dovi）
cd "$CRATE"
cargo cinstall --release \
  --target "$TARGET" \
  --prefix "$PREFIX" \
  --features capi \
  --library-type cdylib \
  --crate dovi 2>&1 | tail -5

echo "[libdovi] 产物："
ls "$PREFIX"/lib/libdovi* "$PREFIX"/lib/pkgconfig/dovi.pc "$PREFIX"/include/libdovi/rpu_parser.h 2>/dev/null

# 验证 .pc 的 version（libplacebo 要求 >=1.6.7）
echo "[libdovi] dovi.pc version:"
grep -E "^Version:" "$PREFIX"/lib/pkgconfig/dovi.pc 2>/dev/null || echo "  (无 .pc)"