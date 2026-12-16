# mpv-core SBOM（Software Bill of Materials）

> 生成日期：2026-12-16
> 产物：`dist/mpv-core.xcframework`（macos-arm64 / ios-arm64 / tvos-arm64）
> 构建方式：全部依赖源码自建，零 Homebrew 残留

## 许可总览

| 许可 | 组件数 | 说明 |
|------|--------|------|
| LGPL-2.1+ | 3 | FFmpeg、mpv/libmpv、libplacebo、libfribidi |
| MIT | 6 | harfbuzz、fontconfig、lcms2、libdovi、SPIRV-Tools、SPIRV-Headers |
| Apache-2.0 | 5 | MoltenVK、Vulkan-Headers、Vulkan-Loader、glslang、shaderc |
| BSD-2-Clause | 1 | dav1d |
| BSD-3-Clause | 1 | opus |
| ISC | 1 | libass |
| FTL | 1 | freetype |
| Zlib | 2 | zlib、libunibreak |

**核心许可声明**：本产物核心（FFmpeg + libmpv）为 **LGPL-2.1+**，允许动态链接用于专有应用。所有 GPL/version3/nonfree/zvbi 组件均已排除。

## 组件清单

### 核心（LGPL-2.1+）

| 组件 | 版本/Commit | 许可 | 源 | 用途 |
|------|-------------|------|----|----|
| FFmpeg | 2a47545 (2026-12-16) | LGPL-2.1+ | https://github.com/FFmpeg/FFmpeg | 音视频编解码 |
| mpv (libmpv) | 9880c3f (2026-12-15) | LGPL-2.1+ | https://github.com/mpv-player/mpv | 播放器内核 |
| libplacebo | 7.419.0 | LGPL-2.1+ | https://github.com/haasn/libplacebo | GPU 加速渲染 |
| libfribidi | 1.0.18 (15393e4) | LGPL-2.1+ | https://github.com/fribidi/fribidi | Unicode 双向文本 |

### 字体/文本（宽松许可）

| 组件 | 版本/Commit | 许可 | 源 | 用途 |
|------|-------------|------|----|----|
| freetype | 26.7.20 (d9f34d5) | FTL | https://github.com/freetype/freetype | 字体栅格化 |
| harfbuzz | 15.2.0 (388729d) | MIT | https://github.com/harfbuzz/harfbuzz | 文本 shaping |
| fontconfig | 2.19.0 (7893011) | MIT | https://gitlab.freedesktop.org/fontconfig/fontconfig | 字体配置 |
| libass | 0.17.5 (e8d515a) | ISC | https://github.com/libass/libass | SSA/ASS 字幕 |
| libunibreak | 8.0.1 (9266fa1) | Zlib | https://github.com/adah1972/libunibreak | 换行算法 |
| lcms2 | 2.20 (5fc56f3) | MIT | https://github.com/mm2/Little-CMS | 色彩管理 |

### 编解码（宽松许可）

| 组件 | 版本/Commit | 许可 | 源 | 用途 |
|------|-------------|------|----|----|
| dav1d | 1.5.5 (e33171a) | BSD-2-Clause | https://code.videolan.org/videolan/dav1d | AV1 解码 |
| opus | 0 (4e56a2e) | BSD-3-Clause | https://github.com/xiph/opus | Opus 音频 |
| libdovi | 3.4.0 (41dae64) | MIT | https://github.com/quietvoid/dovi_tool | Dolby Vision RPU |
| zlib | 1.4.0.1 (3a4e515) | Zlib | https://github.com/madler/zlib | 压缩 |

### Vulkan/着色器（Apache-2.0）

| 组件 | 版本/Commit | 许可 | 源 | 用途 |
|------|-------------|------|----|----|
| MoltenVK | 1.4.3 (5189f8d) | Apache-2.0 | https://github.com/KhronosGroup/MoltenVK | Vulkan→Metal 移植 |
| Vulkan-Headers | 2767375 | Apache-2.0 | https://github.com/KhronosGroup/Vulkan-Headers | Vulkan 头文件 |
| Vulkan-Loader | 85adf3b | Apache-2.0 | https://github.com/KhronosGroup/Vulkan-Loader | Vulkan Loader |
| SPIRV-Headers | 7944ae8 | MIT | https://github.com/KhronosGroup/SPIRV-Headers | SPIR-V 头文件 |
| SPIRV-Tools | 2026.6.0 (45f2b8c) | MIT | https://github.com/KhronosGroup/SPIRV-Tools | SPIR-V 工具 |
| glslang | 77380f9 | Apache-2.0 (BSD-style) | https://github.com/KhronosGroup/glslang | GLSL→SPIR-V |
| shaderc | 2026.6.0 (7508f83) | Apache-2.0 | https://github.com/google/shaderc | 着色器编译 |

## 许可排除确认

以下 GPL/version3/nonfree 组件**未编译**进产物：

| 排除项 | 验证方式 |
|--------|----------|
| FFmpeg `--enable-gpl` | configure 字符串含 `--disable-gpl` |
| FFmpeg `--enable-version3` | configure 字符串含 `--disable-version3` |
| FFmpeg `--enable-nonfree` | configure 字符串含 `--disable-nonfree` |
| FFmpeg `--enable-libzvbi` | configure 字符串含 `--disable-libzvbi` |
| mpv `--enable-gpl` | meson `-Dgpl=false`（三平台均验证） |
| x264/x265/s265 | libavcodec 无 x264 库依赖（符号仅为解码器名） |
| libbluray/libdvdnav | meson `-Dlibbluray=disabled -Ddvdnav=disabled` |
| rubberband/libcurl | meson `-Drubberband=disabled -Dlibcurl=disabled` |

**2026-12-16 修复**：mpv meson.options 里 `gpl` 默认为 `true`。iOS/tvOS 构建目录（deps/mpv/ios-build、deps/mpv/tvos-build）初始配置未显式传 `-Dgpl=false`，导致 FULLCONFIG 含 'gpl'。已重新配置并重建三平台 libmpv，验证全部 `-Dgpl=false`。

## 产物审计命令

```bash
# 验证无 GPL 库依赖
otool -L dist/mpv-core.xcframework/*/mpv.framework/*.dylib | grep -iE "x264|x265|zvbi"

# 验证 FFmpeg LGPL 配置
strings dist/mpv-core.xcframework/macos-arm64/mpv.framework/libavcodec.*.dylib | grep "disable-gpl"

# 验证 mpv gpl=false
strings dist/mpv-core.xcframework/macos-arm64/mpv.framework/mpv | grep "Dgpl=false"
```

## 合规义务

### LGPL-2.1+ 组件（FFmpeg、libmpv、libplacebo、libfribidi）

1. **动态链接**：本产物为 dylib 动态链接，满足 LGPL 要求
2. **允许替换**：用户可替换这些库版本（动态链接天然满足）
3. **许可文本**：分发时需包含 LGPL-2.1 许可文本（见 `deps/FFmpeg/COPYING.LGPLv2.1`、`deps/mpv/LICENSE.LGPL`）
4. **源码提供**：若用户要求，需提供这些组件的对应源码（本项目全源码自建，天然满足）

### 宽松许可组件

MIT/BSD/Apache/ISC/FTL/Zlib 许可只需保留版权声明，无 copyleft 义务。

### Apple 平台特殊要求

- App Store 分发：需符合 Apple 出口合规（使用系统加密框架，无需额外申请）
- 企业分发：同上

## 版本锁定

所有依赖通过 git commit 锁定（非 tag），确保可复现构建：
- 构建脚本：`scripts/build-deps.sh`（host）、`scripts/build-deps-tvos.sh`（iOS/tvOS）
- 交叉编译：`scripts/gen-cross.sh` 生成 meson cross-file
- 产物打包：`scripts/build-xcframework.sh`

## 已知限制

1. **libdovi**：Rust crate，通过 cargo-c 生成 C API，三平台构建（host/iOS/tvOS）
2. **MoltenVK iOS/tvOS**：走官方 `make ios`/`make tvos`（MoltenVKPackaging 工程），非 cmake
3. **shaderc**：tvOS 交叉编译下 third_party/glslang 有冲突，libplacebo 改用 `-Dglslang=enabled` 路径