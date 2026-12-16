# mpv-core 依赖清单（全部源码自建）

## 许可敏感（必须自建）
- FFmpeg: LGPL-2.1+ (build: --disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi)
- mpv/libmpv: LGPL-2.1+ (build: -Dgpl=false -Dlibmpv=true)

## 宽松许可依赖（同样源码建，完全自控）
- MoltenVK: Apache-2.0 (macOS/iOS  Vulkan)
- libplacebo: LGPL-2.1+
- libass: ISC
- freetype: FTL
- harfbuzz: MIT
- fontconfig: MIT
- libdav1d: BSD-2
- libdovi: MIT
- lcms2: MIT
- libfribidi: LGPL-2.1+
- libopus: BSD-3
- zlib/bzip2/libxml2/expat/iconv: 宽松
