# mpv-core 开发计划（自研 LGPL 播放器内核）

## 目标
独立的跨平台 libmpv 播放器内核，全栈 LGPLv2.1+，完全源码自建，可自由用于任何项目。

## 里程碑
- M0 地基：工具链 + 源码 + 项目骨架 ✅（2026-12-16）
- M1 macOS 宿主版：FFmpeg(LGPL) + libmpv(LGPL) + 依赖全源码建，本机可跑
- M2 iOS/tvOS 交叉编译：meson cross-file + Xcode 工具链
- M3 xcframework 打包 + Swift 封装
- M4 许可审计 + SBOM 自动化

## M1 依赖构建顺序（从底向上）
1. zlib / bzip2 / expat / libxml2 / iconv（系统已有或宽松）
2. freetype (FTL)
3. harfbuzz (MIT)
4. fontconfig (MIT)
5. fribidi (LGPL-2.1+)
6. lcms2 (MIT)
7. dav1d (BSD-2)
8. libdovi (MIT)
9. libass (ISC，依赖 freetype/harfbuzz/fontconfig/fribidi)
10. opus (BSD-3)
11. libplacebo (LGPL-2.1+，依赖 lcms2/dav1d)
12. MoltenVK (Apache-2.0，Vulkan loader)
13. FFmpeg (LGPL-2.1+，链接以上)
14. libmpv (LGPL-2.1+，链接 FFmpeg + libplacebo + libass + MoltenVK)

## 关键许可纪律（每步构建后验证）
- FFmpeg: 必须 LGPL 2.1，禁止 version3/GPL/nonfree/zvbi
- libmpv: meson -Dgpl=false
- 产物审计: strings 搜 GPL/x264/x265/zvbi/version 3

## 依赖源码化进展（2026-12-16）
- lcms2: 源码构建成功（CMake → build/prefix）✅ 机制验证通过
- libdovi: 官方是 Rust crate（quietvoid/dovi_tool 的 dolby_vision crate，MIT），需 Rust 工具链 + cbindgen 出 C API；FFmpeg/libmpv 通过 C API 链接。归入 M2 交叉编译阶段处理。

## 依赖源码化完成（2026-12-16，M1 收尾）
全 16 个依赖从源码建到统一前缀 build/prefix，libmpv 重链后 **零 brew 残留**：
- 许可链：zlib(Zlib) → lcms2(MIT) → freetype(FTL) → harfbuzz(MIT) → fontconfig(MIT) → fribidi(LGPL) → libunibreak(zlib) → libass(ISC) → dav1d(BSD-2) → opus(BSD-3) → Vulkan-Headers/Loader(Apache-2.0) → SPIRV-Headers/Tools/glslang(Apache-2.0) → shaderc(Apache-2.0) → MoltenVK(Apache-2.0) → libplacebo(LGPL)
- 关键坑（已固化进 scripts/build-deps.sh）：
  1. harfbuzz 必须 -Dcairo/glib/icu=disabled，否则链 brew cairo/glib/libpng；可选集成库（cairo/gobject/raster/vector/gpu）建完要删
  2. zlib 必须源码建（freetype→zlib 链，brew zlib 的 .pc 会污染）
  3. libplacebo 需 git submodule update --init（glad/fast_float/json.h 等）
  4. shaderc 的 third_party/{spirv-tools,spirv-headers,glslang} 需真实拷贝（符号链接 add_subdirectory 不认）
  5. glslang 需 -DENABLE_OPT=OFF（否则找 SPIRV-Tools 失败）；SPIRV-Tools 需 external/spirv-Headers
  6. fontconfig 新版用 meson（非 cmake）；fribidi git clone 需 help2man + -Ddocs=false
  7. libass 默认 static，需 -Ddefault_library=shared
- libmpv 最终链接：全自建（libass/libplacebo/lcms2/zlib/vulkan 来自 prefix，FFmpeg 来自 ffmpeg-lgpl/install），otool -L 零 homebrew
- 功能验证：/tmp/test-lgpl2 加载测试视频 duration=1.00，许可审计干净（无 GPL/version3/zvbi），Dgpl=false

## iOS 交叉编译进展（2026-12-16，M2）
iOS arm64 全依赖链源码建完成（build/prefix-ios-arm64，59 个 dylib 全 arm64），libmpv.2.dylib iOS 版已产出并全 @rpath 化：
- 依赖顺序：zlib → lcms2 → freetype → harfbuzz → fontconfig → fribidi → libunibreak → libass → dav1d → opus → Vulkan-Headers/Loader → SPIRV-Headers/Tools/glslang → shaderc → MoltenVK → libplacebo → libmpv
- 关键坑（iOS 特有）：
  1. cross file 必须加 [built-in options] 段（c_args/cpp_args/objc_args 带 -isysroot/-arch/-DPREFIX/-I 前缀），否则 meson 内部 has_header_symbol 等测试不带交叉参数，框架检测从 host /System/Library/Frameworks 找而失败
  2. 环境变量 CPPFLAGS/LDFLAGS 也要带 -isysroot（appleframeworks 依赖检测需要）
  3. mpv meson.build 的 darwin 判断要 patch：`darwin = host_machine.system() in ['darwin','ios','tvos','iossimulator','tvossimulator']`（meson system='ios' 时原判断为 false，audiounit 等 iOS 后端全废）
  4. iOS SDK 的 AudioUnit.framework 是 stub（只有 Headers/Modules 无 .tbd），不能 -framework AudioUnit；AudioUnit 符号由 AudioToolbox.tbd 提供，iOS 音频只链 AudioToolbox
  5. iOS 上 ao_audiounit.m 用 AVAudioSession（AVFAudio 框架）、hwdec_vt_pl.m 用 Metal——mpv meson 未声明，需 LDFLAGS 补 -framework AVFAudio -framework Metal -framework MetalKit -framework CoreVideo -framework CoreMedia
  6. libplacebo 的 src/glsl/meson.build 交叉编译时 find_library('glslang'/'glslang-default-resource-limits') 不带 dirs 搜不到——patch 加 dirs: vulkan_lib_dirs，并把 vulkan_lib_dirs 定义挪到 glslang_deps 之前；配 -Dvulkan-sdk 指向「假 SDK」目录（内含全部 glslang/SPIRV 静态库）
  7. libunibreak iOS autotools 不产 dylib（libtool 只出 .a）——手动 clang -dynamiclib 按 src/Makefile.am 源列表（排除 tests*.c 和 eastasianwidthdata.c 避免 duplicate symbol）
  8. harfbuzz iOS 用 PKG_CONFIG_LIBDIR 完全替换搜索路径隔离 brew；freetype2 的 include 要显式 -I$PREFIX/include/freetype2（clang 对 pkg-config 绝对路径 -I 会拼 sysroot 导致坏路径）
  9. MoltenVK iOS 走官方 make ios（MoltenVKPackaging 工程），先 ./fetchDependencies --ios 建 SPIRVCross/SPIRVTools xcframework；cmake 路径只支持 macOS（Common/CMakeLists.txt:20 find_library AppKit REQUIRED）
  10. Vulkan-Loader iOS cmake 的 ${SYSTEM_PROCESSOR} 空展开 bug（CMakeLists.txt:288）需 sed 加引号
- libmpv iOS 配置：-Dlibmpv=true -Dcplayer=false -Dvulkan=enabled -Dios-gl=disabled -Davfoundation=disabled -Daudiounit=enabled -Dcoreaudio=disabled -Dlua/javascript/vapoursynth/zimg/jpeg/iconv=disabled
- libmpv iOS 产物：54 个导出符号（mpv_create/mpv_initialize/mpv_command 等全在），依赖全 @rpath + 系统框架，零 brew

## tvOS 交叉编译进展（2026-12-16，M2）
tvOS arm64 全依赖链源码建完成（build/prefix-tvos-arm64，56 个 dylib 全 arm64、0 brew、0 绝对路径），libmpv.2.dylib tvOS 版产出并全 @rpath 化：
- 复用 build/src-ios-arm64 源码树（mpv darwin 补丁已含 tvos；libplacebo glsl/meson.build 补丁通用）
- 参数化脚本：scripts/gen-cross.sh（ios/tvos 通用 cross file 生成）、build-deps-tvos.sh（字体/解码链）、build-deps-tvos-vulkan.sh（Vulkan 链）
- tvOS 特有坑（相对 iOS 的增量）：
  1. cmake 交叉用 CMAKE_SYSTEM_NAME=tvOS（触发 tvOS-Initialize.cmake，只认 /AppleTV(OS|Simulator) sysroot）；iOS 用 iOS 会被 iOS-Initialize.cmake 拒绝
  2. lcms2 需 -DLCMS2_BUILD_TOOLS=OFF（transicc 可执行文件交叉编译需 BUNDLE DESTINATION）
  3. SPIRV-Tools 需 -DSPIRV_SKIP_EXECUTABLES=ON（spirv-as 工具 BUNDLE 问题）；external/CMakeLists.txt 在 git 里，rm -rf external 会误删，需 git checkout 恢复；external 期望小写 spirv-headers
  4. glslang 用 -DGLSLANG_ENABLE_INSTALL=OFF 避免 glslang-standalone BUNDLE 问题，但不 install（无 install target），直接拷 build 目录静态库
  5. shaderc 在 tvOS 交叉下 third_party/glslang 触发 BUNDLE + duplicate target，**弃用 shaderc 路径**：libplacebo 改 -Dshaderc=disabled -Dglslang=enabled（libplacebo 的 has_spirv = shaderc or glslang，二者取一即可）
  6. libplacebo 需 glslang/build_info.h 头文件（src/glsl/meson.build:81 判定），GLSLANG_ENABLE_INSTALL=OFF 不装头文件——从 iOS 前缀拷（纯头文件平台无关）
  7. vulkan-sdk-fake 的 libSPIRV.a 是存根（2560 字节，纯头文件库），从 iOS 拷
  8. Vulkan-Loader 需 -DVulkanHeaders_DIR=$PREFIX/share/cmake/VulkanHeaders（否则 Vulkan::Headers target 不存在）
  9. MoltenVK tvOS 走 make tvos（MoltenVK Package (tvOS only) scheme），先 ./fetchDependencies --tvos 建 SPIRVCross/SPIRVTools xcframework（tvos-arm64_arm64e slice）
  10. libunibreak tvOS 同 iOS：autotools 不产 dylib，手动 clang -dynamiclib + 写 .pc + 拷头文件，再重建 libass
- libmpv tvOS 配置：同 iOS（-Dlibmpv=true -Dcplayer=false -Dvulkan=enabled -Dios-gl=disabled -Davfoundation=disabled -Daudiounit=enabled -Dcoreaudio=disabled，LDFLAGS 补 AVFAudio/Metal/MetalKit/CoreVideo/CoreMedia）
- libmpv tvOS 产物：54 个导出符号，依赖全 @rpath + 系统框架，零 brew

## libdovi（Dolby Vision RPU）交叉构建（2026-12-16，M2）
libdovi 3.4.0（MIT，quietvoid/dovi_tool 的 dolby_vision crate）三平台构建完成：
- 工具链：rustup stable 1.100.1（rsproxy.cn 镜像）+ rust-std aarch64-apple-ios/tvos targets + cargo-c 0.10.28
- 构建：`cargo cinstall --release --target <tuple> --prefix <prefix> -F capi --library-type cdylib -p dolby_vision`
  - host: aarch64-apple-darwin → build/prefix
  - iOS: aarch64-apple-ios → build/prefix-ios-arm64
  - tvOS: aarch64-apple-tvos → build/prefix-tvos-arm64
- 产物：libdovi.3.4.0.dylib（arm64）+ rpu_parser.h（libdovi/ 子目录）+ dovi.pc（name=dovi, Version=3.4.0，满足 libplacebo >=1.6.7）
- 集成：libplacebo 重建 -Ddovi=enabled -Dlibdovi=enabled，链 @rpath/libdovi.3.dylib；dovi 符号 pl_hdr_metadata_from_dovi_rpu + pl_shader_dovi_reshape 确认
- libmpv 重建（jpeg=disabled 避免 libjpeg 依赖）：链 libplacebo（dovi 传递依赖），54 符号
- Rust 安装坑：官方静态包只含 host std，iOS/tvOS std 需 rustup target add；rsproxy.cn 镜像下载快（官方 static.rust-lang.org 慢且 dist 目录不可枚举）；cargo-c 参数是 -p dolby_vision -F capi（非 --crate）
- 最终验证：iOS 62 dylib / tvOS 59 dylib 全 arm64、0 brew、0 依赖绝对路径残留、libdovi 3.4.0、libmpv 54 符号

## 真机功能验证（2026-12-16，M2 收尾）
- **macOS 验证通过**：test-lgpl2（mpv client API，loadfile + 等 FILE_LOADED + 读 duration）→ `duration=1.00 time-pos=0.00, OK`
- **iOS 真机验证通过**（iPhone 15 Pro Max, iOS 27, UDID 00008130-0016510E1A38001C）：
  - 测试 app（/tmp/ios-mpv-test）链自建 libmpv，加载 bundle 内 test-lgpl.mp4，结果写 Documents/mpv-result.txt
  - 结果：`loaded=1, duration=1.00, time-pos=0.00, aid=no, vid=1, ✅ MPV OK`
  - 部署链：clang arm64 + prefix 头/库 → .app bundle（62 dylib 全拷入，@executable_path rpath）→ Apple Development 证书签名 + Xcode 自动管理通配 profile（WGT9RLL4Y4.*，含真机 UDID）嵌入 → devicectl install/launch → devicectl copy from appDataContainer 拉结果
  - **关键坑（iOS 27）**：app 秒退，崩溃日志 EXC_BREAKPOINT/SIGTRAP at `___UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`——iOS 27 强制要求 UIScene 生命周期采用，旧式 UIWindow+AppDelegate 直接 trap。修复：SceneDelegate（UIWindowSceneDelegate）+ Info.plist UIApplicationSceneManifest
  - 设备锁屏时 devicectl launch 报 FBSOpenApplicationErrorDomain error 7（device not unlocked），需轮询等解锁
  - libimobiledevice（idevicesyslog/idevicecrashreport）不认 Xcode 15+ CoreDevice UDID；崩溃日志用 `devicectl device copy from --domain-type systemCrashLogs` 拉
- 待做：xcframework 打包（M3）；SBOM（M4）
