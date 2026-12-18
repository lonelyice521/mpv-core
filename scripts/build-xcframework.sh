#!/bin/bash
# mpv-core M3: xcframework 打包
# 把 libmpv + 全依赖闭包打成单个 xcframework（三平台：macos-arm64 / ios-arm64 / tvos-arm64）
# 每个 slice 是一个 .framework：主二进制=mpv（libmpv 改名），全依赖 dylib 内嵌进 framework，
# 依赖归一为 @loader_path/<soname>，自包含、可被 Xcode 整体嵌入、符合 SwiftPM 标准 schema。
# 用法: ./scripts/build-xcframework.sh [macos|ios|tvos|all]
# 注意: macOS 系统 bash 3.2 无关联数组，用 case 函数代替
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)
BUILD="$ROOT/build"
OUT="$ROOT/dist/mpv-core.xcframework"

log() { echo "[xcframework] $*"; }

# ---------- 平台配置（bash 3.2 兼容：case 函数）----------
prefix_of() { case "$1" in
  macos) echo "$BUILD/prefix" ;;
  ios)   echo "$BUILD/prefix-ios-arm64" ;;
  tvos)  echo "$BUILD/prefix-tvos-arm64" ;;
  ios-sim) echo "$BUILD/prefix-ios-sim-arm64" ;;
  tvos-sim) echo "$BUILD/prefix-tvos-sim-arm64" ;;
esac; }
libmpv_of() { case "$1" in
  macos) echo "$BUILD/mpv-lgpl/libmpv.2.dylib" ;;
  ios)   echo "$BUILD/prefix-ios-arm64/lib/libmpv.2.dylib" ;;
  tvos)  echo "$BUILD/prefix-tvos-arm64/lib/libmpv.2.dylib" ;;
  ios-sim) echo "$BUILD/prefix-ios-sim-arm64/lib/libmpv.2.dylib" ;;
  tvos-sim) echo "$BUILD/prefix-tvos-sim-arm64/lib/libmpv.2.dylib" ;;
esac; }
slice_of() { case "$1" in
  macos) echo "macos-arm64" ;;
  ios)   echo "ios-arm64" ;;
  tvos)  echo "tvos-arm64" ;;
  ios-sim) echo "ios-arm64-simulator" ;;
  tvos-sim) echo "tvos-arm64-simulator" ;;
esac; }

# ---------- soname：dylib 自己的 install_name 的 basename ----------
soname_of() {
  otool -D "$1" 2>/dev/null | tail -1 | sed 's|@rpath/||; s|@loader_path/||' | awk -F/ '{print $NF}'
}

# ---------- 依赖闭包（递归 @rpath / 绝对路径实体 dylib；跳过 /opt/homebrew）----------
closure() {
  local root="$1" pfx="$2"
  python3 - "$root" "$pfx" <<'PYEOF'
import subprocess, os, re, sys
root, pfx = sys.argv[1], sys.argv[2]
def deps(d):
    out = subprocess.run(['otool','-L',d], capture_output=True, text=True).stdout
    r=set()
    for l in out.splitlines()[1:]:
        m=re.match(r'\s*(\S+)',l)
        if m: r.add(m.group(1))
    return r
seen=set()
def walk(p):
    rp=os.path.realpath(p)
    if rp in seen or not os.path.exists(rp): return
    # 跳过 homebrew（X11/xcb 等，ffmpeg indev 用，我们不需要）
    if rp.startswith('/opt/homebrew'): return
    seen.add(rp)
    for dep in deps(rp):
        if dep.startswith('@rpath/'):
            walk(os.path.join(pfx,'lib',dep[7:]))
        elif dep.startswith('/') and 'dylib' in dep and os.path.exists(dep):
            walk(dep)
walk(root)
for s in sorted(seen): print(s)
PYEOF
}

# ---------- 单平台打包 ----------
package_platform() {
  local plat="$1"
  local prefix; prefix=$(prefix_of "$plat")
  local libmpv; libmpv=$(libmpv_of "$plat")
  local slice; slice=$(slice_of "$plat")
  # framework 名固定为 mpv（ld 要求二进制文件名 = framework 名 = mpv.framework/mpv）
  local fw="$BUILD/xcframework-stage/$slice/mpv.framework"

  log "=== $plat -> $slice/mpv.framework ==="
  rm -rf "$BUILD/xcframework-stage/$slice"
  # 扁平 framework：主二进制 mpv + 全依赖 dylib 都在 framework 根目录，
  # @loader_path 即 framework 根，-framework mpv 直接找 mpv.framework/mpv
  mkdir -p "$fw"

  # 1. 收集闭包（含 libmpv 本体 + MoltenVK ICD）
  local files=()
  while IFS= read -r f; do files+=("$f"); done < <(closure "$libmpv" "$prefix")
  for mvk in "$prefix"/lib/libMoltenVK.*.dylib; do
    [ -e "$mvk" ] && files+=("$(python3 -c "import os;print(os.path.realpath('$mvk'))")")
  done
  # 去重（bash 3.2 无关联数组）
  local real_files=()
  for f in "${files[@]}"; do
    local r; r=$(python3 -c "import os;print(os.path.realpath('$f'))")
    if ! printf '%s\n' "${real_files[@]:-}" | grep -qxF "$r"; then
      real_files+=("$r")
    fi
  done
  log "$plat 闭包实体: ${#real_files[@]} 个"

  # 2. 拷 dylib 进 framework 根目录（保留文件名 + soname symlink）
  local vdir="$fw"
  for f in "${real_files[@]}"; do
    local base; base=$(basename "$f")
    cp "$f" "$vdir/$base"
    local sn; sn=$(soname_of "$f")
    if [ -n "$sn" ] && [ "$sn" != "$base" ]; then
      ln -sf "$base" "$vdir/$sn" 2>/dev/null || true
    fi
  done
  ln -sf libvulkan.1.4.371.dylib "$vdir/libvulkan.dylib" 2>/dev/null || true
  ln -sf libvulkan.1.4.371.dylib "$vdir/libvulkan.1.dylib" 2>/dev/null || true

  # 2b. 重写每个依赖 dylib 的 install_name（LC_ID_DYLIB）为 @rpath/<soname>
  #     原 install_name 是构建机绝对路径（/Users/.../lib/libfoo.dylib），
  #     且 dylib 常依赖自己的绝对 install_name（自依赖）。改成 @rpath/<soname>
  #     后：自依赖变成 @rpath/<soname>，配合步骤 4b 的 @loader_path rpath
  #     解析到 framework 根的同名文件（symlink 或实体）。
  for f in "$vdir"/*.dylib; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    local sn; sn=$(soname_of "$f")
    [ -n "$sn" ] && install_name_tool -id "@rpath/$sn" "$f" 2>/dev/null || true
  done

  # 3. 主二进制 = libmpv 改名 mpv，install_name 改 @rpath/<slice>.framework/mpv
  #    （flat 布局：mpv 在 framework 根，与依赖同目录，@loader_path 互找）
  #    install_name 用 @rpath/mpv.framework/mpv（framework 名=mpv，与二进制名一致）
  local mpvbin="$fw/mpv"
  cp "$libmpv" "$mpvbin"
  install_name_tool -id "@rpath/mpv.framework/mpv" "$mpvbin"
  # 自依赖（@rpath/libmpv.2.dylib）改指向自己
  install_name_tool -change "@rpath/libmpv.2.dylib" "@rpath/mpv.framework/mpv" "$mpvbin" 2>/dev/null || true

  # 4. 依赖归一：所有 dylib 依赖改成 @loader_path/<flat soname>（flat 布局：同目录互找）
  #    homebrew 依赖直接删除（dyld 未定义符号惰性绑定）
  #    映射表：对每个依赖名，找闭包内 basename 匹配的实体 dylib，取其 soname 文件名
  #    处理版本化引用：@rpath/libavfilter.12.dylib -> libavfilter.dylib（去版本段匹配）
  #    注：bash 3.2 无关联数组，用两个平行数组做映射
  #    注册三类 key（都指向该 dylib 的 soname 文件名）：
  #      1. basename（libavfilter.12.13.100.dylib）
  #      2. soname 文件名（libavfilter.dylib 或 libfreetype.6.dylib）——引用常直接用 soname
  #      3. 去版本 first 段规范名（libavfilter.dylib）——引用用短版本（libavfilter.12.dylib）
  local -a dep_keys=() dep_vals=()
  for f in "$vdir"/*.dylib; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    local bname; bname=$(basename "$f")
    local dsn; dsn=$(soname_of "$f")
    dep_keys+=("$bname"); dep_vals+=("$dsn")
    # soname 文件名也注册（引用 @rpath/libfreetype.6.dylib 时 basename 是 libfreetype.6.20.7.dylib 匹配不上）
    local already=0 k
    for k in "${dep_keys[@]}"; do
      [ "$k" = "$dsn" ] && { already=1; break; }
    done
    [ "$already" -eq 0 ] && { dep_keys+=("$dsn"); dep_vals+=("$dsn"); }
  done
  # 去版本 first 段规范名映射（libavfilter.12.dylib -> first=libavfilter -> libavfilter.dylib）
  for f in "$vdir"/*.dylib; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    local dsn; dsn=$(soname_of "$f")
    local core="${dsn%.dylib}"; local first="${core%%.*}"
    local already=0 k
    for k in "${dep_keys[@]}"; do
      [ "$k" = "$first.dylib" ] && { already=1; break; }
    done
    if [ "$already" -eq 0 ]; then
      dep_keys+=("$first.dylib"); dep_vals+=("$dsn")
    fi
  done
  for f in "$vdir"/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    local deps; deps=$(otool -L "$f" | tail -n +2 | awk '{print $1}')
    for dep in $deps; do
      case "$dep" in
        /opt/homebrew/*)
          install_name_tool -delete_dep "$dep" "$f" 2>/dev/null || true
          ;;
        @rpath/*|@loader_path/*)
          local depbase; depbase=$(basename "$dep")
          # 查映射表
          local dsn="" i k
          for i in "${!dep_keys[@]}"; do
            if [ "${dep_keys[$i]}" = "$depbase" ]; then dsn="${dep_vals[$i]}"; break; fi
          done
          # 去版本再查：libavfilter.12.dylib -> 取 first 段 libavfilter -> libavfilter.dylib
          if [ -z "$dsn" ]; then
            local core="${depbase%.dylib}"; local first="${core%%.*}"
            for i in "${!dep_keys[@]}"; do
              if [ "${dep_keys[$i]}" = "$first.dylib" ]; then dsn="${dep_vals[$i]}"; break; fi
            done
          fi
          if [ -n "$dsn" ]; then
            case "$dep" in
              @rpath/*)
                # @rpath/ -> @loader_path/：前缀必须改
                install_name_tool -change "$dep" "@loader_path/$dsn" "$f" 2>/dev/null || true
                ;;
              @loader_path/*)
                # 已是 @loader_path/：仅当文件名不同才改（归一到 soname）
                [ "$dsn" != "$depbase" ] && install_name_tool -change "$dep" "@loader_path/$dsn" "$f" 2>/dev/null || true
                ;;
            esac
          fi
          ;;
        /System/*|/usr/lib/*) continue ;;
        /*)
          local depbase; depbase=$(basename "$dep")
          if [ -e "$vdir/$depbase" ]; then
            local dsn; dsn=$(soname_of "$vdir/$depbase")
            install_name_tool -change "$dep" "@loader_path/$dsn" "$f" 2>/dev/null || true
          fi
          ;;
      esac
    done
  done

  # 4b. 给 framework 内所有 Mach-O（主二进制 + dylib）加 @loader_path rpath
  #     让残留的 @rpath/<soname> 引用（尤其自依赖，install_name_tool -change
  #     对「依赖指向自己」会静默失败）通过 framework 根目录的 symlink 解析。
  #     @loader_path 对 mpv.framework/mpv 和每个 dylib 都 = framework 根。
  for f in "$vdir"/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    install_name_tool -add_rpath "@loader_path" "$f" 2>/dev/null || true
  done

  # 4c. 删除构建机绝对 rpath（P0-1 App Store 嵌入验证要求：LC_RPATH 不得含
  #     /Users/... 等构建机路径）。@loader_path 已在 4b 加好，绝对路径 rpath
  #     不再需要；Swift 运行时路径（/usr/lib/swift、Xcode toolchain swift 路径）
  #     是 Apple 系统路径、非构建机路径，保留。
  for f in "$vdir"/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    for rp in $(otool -l "$f" 2>/dev/null | awk '/LC_RPATH/{getline; getline; print $2}' | grep '^/Users/'); do
      install_name_tool -delete_rpath "$rp" "$f" 2>/dev/null || true
    done
  done

  # 5. 头文件
  local mpv_headers=""
  if [ -d "$prefix/include/mpv" ]; then
    mpv_headers="$prefix/include/mpv"
  elif [ -d "$ROOT/deps/mpv/include/mpv" ]; then
    mpv_headers="$ROOT/deps/mpv/include/mpv"
  fi
  if [ -n "$mpv_headers" ]; then
    mkdir -p "$fw/Headers"
    cp -R "$mpv_headers" "$fw/Headers/"
    log "$plat 头文件: $mpv_headers"
  else
    log "$plat 警告: 未找到 mpv 头文件"
  fi

  # 6. module map（SwiftPM/Clang 把 framework 暴露为可 import 的 module）
  mkdir -p "$fw/Modules"
  cat > "$fw/Modules/module.modulemap" <<'MODULEMAP'
framework module mpv {
  umbrella header "mpv/mpv.h"
  export *
  module * { export * }
}
MODULEMAP
  # umbrella header：聚合所有 mpv 公共头
  cat > "$fw/Headers/mpv/mpv.h" <<'UMBRELLA'
/* mpv-core umbrella header */
#include "client.h"
#include "render.h"
#include "render_gl.h"
#include "stream_cb.h"
UMBRELLA

  # 7. framework Info.plist
  cat > "$fw/Info.plist" <<FPLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>mpv</string>
  <key>CFBundleIdentifier</key>
	<string>com.mpv-core.mpv</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>mpv</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
</dict>
</plist>
FPLIST

  # 8. ad-hoc 签名 framework 内所有 Mach-O（主二进制 + 全部 dylib）。
  #    install_name_tool 会破坏/清空已有签名，而 flat framework 的内嵌 dylib
  #    不会被 Xcode 自动签名（Xcode 只签 framework 主二进制），导致真机 dyld
  #    报 "missing code signature" 拒载。ad-hoc 签名让每个 Mach-O 都带有效
  #    LC_CODE_SIGNATURE；Xcode embed 时用团队证书重签整个 framework。
  #    注意：真机 dyld 只接受团队证书签名，ad-hoc 会被拒（"code signature
  #    invalid"）。Xcode 的 codeSign: true 对 framework bundle 只签主二进制，
  #    内嵌 dylib 需要 postBuildScript 用团队证书补签（见 tv 工程 project.yml）。
  for f in "$vdir"/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    codesign --force --sign - "$f" 2>/dev/null || true
  done
  # 9. Vulkan ICD manifest（MoltenVK）：
  #    新 mpv 的 apple-tv context / libplacebo 走 Khronos Vulkan loader（libvulkan.1.4.371.dylib）。
  #    loader 需要找到 MoltenVK 的 ICD manifest（vulkan/icd.d/*.json）。loader 会先在主 bundle
  #    的 Resources 目录下找 vulkan/icd.d（tvOS/iOS 的 flat bundle = <App>.app/vulkan/icd.d），
  #    也可以用 VK_DRIVER_FILES 指向 json。这里在 framework 根放一份（library_path 相对 manifest
  #    所在目录），宿主 App 在 postBuildScript 里拷到 <App>.app/vulkan/icd.d/ 并改写 library_path；
  #    或运行时 setenv VK_DRIVER_FILES=<...>/mpv.framework/MoltenVK_icd.json 直接使用。
  local mvkdylib; mvkdylib=$(cd "$vdir" && ls libMoltenVK.*.dylib 2>/dev/null | grep -v '\.dylib\.' | head -1)
  if [ -n "$mvkdylib" ]; then
    cat > "$vdir/MoltenVK_icd.json" <<ICD
{
    "file_format_version" : "1.0.0",
    "ICD": {
        "library_path" : "./$mvkdylib",
        "api_version" : "1.4.0",
        "is_portability_driver" : true
    }
}
ICD
    log "$plat ICD manifest: MoltenVK_icd.json -> ./$mvkdylib"
  else
    log "$plat 警告: 未找到 libMoltenVK.*.dylib，跳过 MoltenVK_icd.json"
  fi
  log "$plat 完成: $(ls "$vdir" | wc -l | tr -d ' ') 文件，已 ad-hoc 签名"
}

# ---------- 主流程 ----------
main() {
  local target="${1:-all}"
  rm -rf "$BUILD/xcframework-stage"
  mkdir -p "$BUILD/xcframework-stage"

  if [ "$target" = "all" ] || [ "$target" = "macos" ]; then package_platform macos; fi
  if [ "$target" = "all" ] || [ "$target" = "ios" ]; then package_platform ios; fi
  if [ "$target" = "all" ] || [ "$target" = "tvos" ]; then package_platform tvos; fi
  # simulator slice：仅在对应 prefix 已构建时加入（all 不强制模拟器）
  if [ -d "$(prefix_of ios-sim)" ]; then package_platform ios-sim; fi
  if [ -d "$(prefix_of tvos-sim)" ]; then package_platform tvos-sim; fi
  if [ "$target" = "ios-sim" ]; then package_platform ios-sim; fi
  if [ "$target" = "tvos-sim" ]; then package_platform tvos-sim; fi

  # 组装 xcframework：每个 slice 目录放 mpv.framework
  log "=== 组装 xcframework ==="
  rm -rf "$OUT"
  mkdir -p "$OUT"
  local stage="$BUILD/xcframework-stage"

  local slices=()
  for slice_dir in "$stage"/*/; do
    [ -d "$slice_dir" ] || continue
    slices+=("$(basename "$slice_dir")")
  done

  for slice in "${slices[@]}"; do
    mkdir -p "$OUT/$slice"
    cp -R "$stage/$slice/mpv.framework" "$OUT/$slice/"
  done

  # xcframework Info.plist（SwiftPM 标准 schema：BinaryPath/HeadersPath/LibraryPath）
  local plist="$OUT/Info.plist"
  cat > "$plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AvailableLibraries</key>
	<array>
PLIST
  for slice in "${slices[@]}"; do
    local plat arch variant
    case "$slice" in
      *-arm64-simulator) plat="${slice%-arm64-simulator}"; arch="arm64"; variant="simulator" ;;
      *-arm64) plat="${slice%-arm64}"; arch="arm64"; variant="" ;;
      *) plat="$slice"; arch="arm64"; variant="" ;;
    esac
    cat >> "$plist" <<PLIST
		<dict>
			<key>BinaryPath</key>
			<string>mpv.framework/mpv</string>
			<key>LibraryIdentifier</key>
			<string>$slice</string>
			<key>LibraryPath</key>
			<string>mpv.framework</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>$arch</string>
			</array>
			<key>SupportedPlatform</key>
			<string>$plat</string>
PLIST
    # simulator 切片必须带 SupportedPlatformVariant=simulator，否则 Xcode/SwiftPM
    # 会把 *-simulator 与 device 切片当成两个等价定义而拒绝加载（"two equivalent
    # library definitions"）。官方 xcodebuild -create-xcframework 生成的 plist 即含此键。
    if [ -n "$variant" ]; then
      cat >> "$plist" <<PLIST
			<key>SupportedPlatformVariant</key>
			<string>$variant</string>
PLIST
    fi
    cat >> "$plist" <<PLIST
		</dict>
PLIST
  done
  cat >> "$plist" <<'PLIST'
	</array>
	<key>CFBundlePackageType</key>
	<string>XFWK</string>
	<key>XCFrameworkFormatVersion</key>
	<string>1.0</string>
</dict>
</plist>
PLIST

  log "xcframework 产出: $OUT"
  ls "$OUT"
}

main "$@"
