# MPVCore 架构与接入指南

> 面向：未来把 MPVCore（mpv 播放内核 + Swift 封装）接入正式 midplayer 版本的工程/架构同学。
> 日期：2026-12-19
> 关联文档：[MIDTV_INTEGRATION.md](MIDTV_INTEGRATION.md)（KSPlayer→MPVCore 逐方法迁移对照）、
> [../README.md](../README.md)（格式支持矩阵 + API 概览）、[SBOM.md](SBOM.md)（许可清单）。

---

## 1. 这是什么

**mpv-core** 仓库交付一个自包含的 **`mpv-core.xcframework`**：预编译的 libmpv（LGPL）+ 全依赖闭包，
外加一个 Swift 封装包 **`MPVCore`**（`swift/MPVCore`）。app 只需嵌入 xcframework + 依赖 MPVCore 包，
不必自己编译 ffmpeg/mpv/Vulkan 链。

```
mpv-core/
├── deps/            # 依赖源码（FFmpeg / mpv / libdovi，git submodule 或 vendor）
├── scripts/         # 全部构建脚本（见 §4）
├── build/           # 构建中间产物 + 各平台 prefix（不入库）
├── dist/            # 交付物：mpv-core.xcframework（入库，二进制被 git 跟踪）
├── swift/MPVCore/   # Swift 封装包（MPVPlayer / MPVConfiguration / MPVTrack / MPVEvent）
├── tests/           # 集成测试宿主（ios-scene-host）
└── docs/            # 本文档 + 集成指南 + 测试报告 + SBOM
```

**当前版本基线**（2026-12-26，v0.1.2）：
- mpv `0.42.0-UNKNOWN`（libmpv 2）
- FFmpeg `9.1.git`（libavcodec 63.31.100）
- libplacebo `v7.419.0`（API v419）
- MoltenVK `1.4.3`（Vulkan ICD，api_version 1.4.0）

**mpv 定制补丁清单**（基线 upstream `9880c3f`，全部备份在 fork `lonelyice521/mpv@apple-tv`，
patch 文件在 [`docs/mpv-patches/`](mpv-patches/)，详见 [`COMPONENT-WORKFLOW.md`](COMPONENT-WORKFLOW.md) §5）：

| patch | commit | 文件 | 作用 |
|---|---|---|---|
| 0001 | `d2bee03` | `video/out/vulkan/context_apple_tv.m` | apple-tv Vulkan VO context（iOS/tvOS 渲染） |
| 0002 | `c6d05b9` | `video/out/vulkan/context_apple_tv.m` | 检测宿主 drawableSize 变化 → VO_EVENT_RESIZE（旋转/黑屏修复） |
| 0003 | `6bdad7e` | `video/out/vulkan/context_apple_tv.m` | HDR10 直通（preferred_csp 协商，§5.4） |
| 0004 | `de5df70` | `video/out/vulkan/context_mac.m` | macvk 支持外部 CAMetalLayer via wid（macOS 嵌入，§5.9） |

**平台支持矩阵**（2026-12-26 更新；三端生产基线见各行）：

| 平台 | slice | 状态 | 验证 |
|---|---|---|---|
| tvOS 真机 | `tvos-arm64` | ✅ 生产可用 | vidplay tv 在用，HDR10 直通已验证；Midplayer `1.9.17 (Build 374)` 验证非阻塞起播 + 弱网重连 |
| iOS 真机 | `ios-arm64` | ✅ 已验证 | iPhone 15 Pro Max（A17 Pro）渲染测试全过；Midplayer `1.0.19 (Build 54)` 全量替换旧裸 C 播放层 + PiP |
| iOS 模拟器 | `ios-arm64-simulator` | ✅ 已打包 | macOS 本机 MoltenVK |
| tvOS 模拟器 | `tvos-arm64-simulator` | ✅ 已打包 | macOS 本机 MoltenVK |
| macOS | `macos-arm64` | ✅ 已打包 | `wid` 传宿主 CAMetalLayer 嵌入（补丁 `0004`）；Midplayer `1.0.0 (Build 3)` Mac App Store 沙盒验证通过 |

> iOS 与 tvOS 共用同一套 `apple-tv` gpu context / MoltenVK 渲染链，MPVCore Swift 包平台无关
> （`Package.swift` platforms 含 iOS 15+）。iOS 与 tvOS 的差异只在 app 侧渲染视图的 HDR
> headroom 设置（tvOS 26+ 才有，见 §5.4）；渲染、解码、进度、轨道 API 完全一致。

---

## 2. 架构分层

```
┌─────────────────────────────────────────────────────────┐
│ App（midplayer tv / iOS）                                │
│   SwiftUI 播放页 + CAMetalLayer 渲染视图                  │
│   业务播放引擎（如 MPVCorePlaybackEngine：状态机/进度/轨道）│
├─────────────────────────────────────────────────────────┤
│ MPVCore（swift/MPVCore，SwiftPM 包）                     │
│   MPVPlayer        —— libmpv C API 的 Swift 封装          │
│   MPVConfiguration —— 启动配置（.appleStandard 等预设）    │
│   MPVTrack / MPVEvent —— 轨道信息 / 事件                  │
├─────────────────────────────────────────────────────────┤
│ mpv-core.xcframework（dist/，二进制）                    │
│   mpv.framework                                         │
│     ├─ mpv（主二进制 = libmpv，已改名）                   │
│     ├─ libmpv.2.dylib + 全依赖 dylib（内嵌，@loader_path）│
│     ├─ MoltenVK_icd.json（Vulkan ICD manifest，见 §5）    │
│     └─ libMoltenVK.*.dylib（Vulkan → Metal 转译 ICD）     │
└─────────────────────────────────────────────────────────┘
```

**关键设计**：xcframework 每个 slice 是一个自包含 `.framework`——主二进制是 libmpv（改名 `mpv`），
全部依赖 dylib 内嵌进 framework 并把依赖归一为 `@loader_path/<soname>`，因此可被 Xcode 整体嵌入、
符合 SwiftPM 标准 schema，无外部 dylib 依赖。

---

## 3. 渲染链路（tvOS / iOS）

```
SwiftUI CAMetalLayer
   │  layerPointer（Int64）→ config.windowID
   ▼
MPVPlayer(configuration:)  →  mpv_initialize
   ▼
vo=gpu-next  →  gpuAPI=vulkan  →  gpuContext=moltenvk
   ▼
MoltenVK（Vulkan ICD）把 Vulkan 调用转译成 Metal，呈现到 CAMetalLayer
   ▼
硬件解码：videotoolbox（hevc/h264/av1 硬解）
```

- **VO 由 app 管**：MPVCore 不管 VO 生命周期；CAMetalLayer 的创建/销毁、drawableSize、
  VO reconfig 回调（旋转/锁屏）都留在 app 侧（见 MIDTV_INTEGRATION.md §7）。
- **windowID 必须在 `MPVPlayer.init` 前设好**（`config.windowID = metalLayerPointer`），
  否则 mpv 没有渲染目标。layer 未就绪时要延迟创建 player（参考 MPVCorePlaybackEngine 的
  `schedulePlayerCreation` 重试机制，最多 30 次 × 0.2s）。

---

## 4. 构建流程（从零重建 xcframework）

> 全新机器需要：Xcode（含 appletvos/iphoneos SDK）、meson + ninja、各平台 SDK。
> 所有脚本在 `scripts/`，从底向上跑。

### 4.1 依赖链（macOS host 先建，再交叉）

```bash
# 0) 生成交叉编译 cross file（每个目标平台一次）
./scripts/gen-cross.sh tvos arm64        # → build/prefix-tvos-arm64/cross.txt + env.sh
./scripts/gen-cross.sh tvos-sim arm64
./scripts/gen-cross.sh ios arm64
./scripts/gen-cross.sh ios-sim arm64

# 1) macOS host 全依赖（libmpv 本机版，供 mpv-lgpl）
./scripts/build-deps.sh

# 2) iOS/tvOS Vulkan 链（Vulkan-Headers → SPIRV-Headers → SPIRV-Tools → glslang → shaderc）
./scripts/build-deps-vulkan.sh

# 3) MoltenVK（Vulkan ICD）——真机用设备 SDK 交叉，模拟器用 macOS 本机（见 §5 坑）
./scripts/build-moltenvk.sh

# 4) libplacebo（LGPL，色彩管理/tone-mapping）
./scripts/build-libplacebo.sh

# 5) libdovi（Dolby Vision RPU 解析，MIT）
./scripts/build-deps-libdovi.sh

# 6) FFmpeg LGPL（--disable-gpl --disable-version3 --disable-nonfree --disable-libzvbi）
./scripts/build-ffmpeg-lgpl.sh

# 7) libmpv 交叉构建（每个目标平台）
./scripts/build-mpv-cross.sh tvos        # ios / ios-sim / tvos-sim 同理
```

### 4.2 打包

```bash
./scripts/build-xcframework.sh all       # 或 macos / ios / tvos
# → dist/mpv-core.xcframework（当前 4 个 slice：ios-arm64 / ios-arm64-simulator / tvos-arm64 / tvos-arm64-simulator；
#   macos slice 需先跑 build-deps.sh 建 macOS host prefix）
```

打包脚本会：把 libmpv 改名为主二进制 `mpv`、内嵌全部依赖 dylib、归一 `@loader_path`、
**在 framework 根生成 `MoltenVK_icd.json`**（Vulkan ICD manifest，见 §5）、ad-hoc 签名全部 dylib。

### 4.3 Swift 包

`swift/MPVCore` 是标准 SwiftPM 包（`swift-tools-version:5.9`，platforms macOS 12 / iOS 15 / tvOS 15）。
依赖 `mpv` target（xcframework 的 modulemap）。`swift build` 在 mac 上可编译；真机用 xcodebuild。

---

## 5. 关键坑（真机踩过，务必读）

### 5.1 MoltenVK 真机必须用设备 SDK 交叉构建
**坑**：`build-moltenvk.sh` 早期用 macOS 本机 SDK 构建，产物链接了 AppKit/IOKit，
真机 dyld 加载 `libMoltenVK.dylib` 失败 → Vulkan 驱动加载不了 → `VK_ERROR_INCOMPATIBLE_DRIVER`
→ **有声无画面**（音频走 audiounit 正常，视频渲染全挂）。
**解法**：真机 slice 改用 **设备 SDK 交叉构建**（iOS/tvOS 链接 UIKit + CoreGraphics，不链 AppKit/IOKit）；
模拟器 slice 仍用 macOS 本机构建。已固化在 `build-moltenvk.sh`（commit 409faee4）。

### 5.2 Vulkan ICD manifest 必须随 framework 分发
**坑**：Vulkan loader 找不到 ICD（`MoltenVK_icd.json`）就枚举不到 MoltenVK 驱动。
**解法**：`build-xcframework.sh` 在 framework 根生成：
```json
{
  "file_format_version": "1.0.0",
  "ICD": { "library_path": "./libMoltenVK.1.4.3.dylib",
           "api_version": "1.4.0", "is_portability_driver": true }
}
```
app 嵌入 framework 后，loader 通过 `VK_LAYER_PATH`/framework 资源找到它。**别删这个 json**。
**iOS/tvOS app 侧**：loader 在 Apple 平台扫 `<App>.app/vulkan/icd.d/*.json`（flat bundle 的
Resources 目录即 app 根）。宿主 app 需在 postBuildScript 里把 framework 根的 manifest 拷到
`<App>.app/vulkan/icd.d/` 并把 `library_path` 改写成相对 app 根的路径
（`../../Frameworks/mpv.framework/libMoltenVK.<ver>.dylib`）。vidplay tv 工程与
`tests/ios-scene-host/project.yml` 都有这段脚本，照抄即可。
**调试**：`VK_DRIVER_FILES=/abs/path/MoltenVK_icd.json` 可强制 loader 只读该 manifest
（绕过搜索路径）；`VULKAN_LOADER_DEBUG=driver` 打印 ICD 加载过程。

### 5.3 dylib 必须用 team 证书签名（ad-hoc 不够）
**坑**：真机 dyld 要求**每个加载的 Mach-O** 都带有效 team-certificate 签名——ad-hoc 或缺签
都会被拒（`code signature invalid` / `missing code signature`）。mpv.framework 是 flat framework，
根目录内嵌 ~39 个依赖 dylib；Xcode 的 embed+sign 阶段**只签 framework 主二进制**，不签这些内嵌
dylib，于是真机一加载就崩。
**解法**：宿主 app 加 postBuildScript，对 `Frameworks/mpv.framework/*.dylib` 逐个
`codesign --force --sign "<team cert>"`，再重签 framework 本身（sealed resources 变了）。
打包脚本里的 ad-hoc 签名只是本地占位，**真机分发前必须被 team 证书重签覆盖**。
vidplay tv 工程与 `tests/ios-scene-host/project.yml` 都有这段脚本（IDENTITY 换成自己的证书）。

### 5.4 HDR10 直通（tvOS 26+，方案 A）
tvOS 上 HDR 不是默认点亮的，需要一条「display_csp 协商」链路：

```
apple-tv Vulkan context（deps/mpv/video/out/vulkan/context_apple_tv.m）
  ├─ apple_tv_probe_hdr10()      查 swapchain 是否支持 ST2084 surface format（缓存）
  ├─ apple_tv_preferred_csp()    仅当：layer 有效 + ST2084 可用 + tvOS 26+
  │                              + 视频 transfer=PQ/HLG + 未设 MPV_APPLE_TV_HDR_FALLBACK
  │                              → 返回 HDR10 csp{BT.2020, PQ, 1000 nits}；否则返回未知
  └─ 挂到 ra_ctx_params.preferred_csp
        ▼
vo_gpu_next 见 display_csp 已知（target-colorspace-hint=auto）
  → libplacebo pick_surf_format 选 ST2084 swapchain，不再 tone-map 到 SDR
        ▼
app 侧（MPVCorePlaybackEngine.applyHDRPassthroughTuningIfNeeded）
  → 检测 metadata.isHDR（videoGamma==pq/hlg 或 videoLight==hlg）
  → setStringProperty("options/target-peak", "auto")   ← 关键：不改回 auto 会被 120 nit 压暗
```

**要点**：
- `--target-peak=120`（SDR 兜底值）在 hint 模式下**会覆盖** hint.hdr.max_luma，
  所以 HDR 片源必须把 target-peak 改回 `auto`，否则目标被压成 120 nit（画面发暗）。
- app 侧渲染兜底：`config.extraOptions["target-peak"]="120"` + `target-colorspace-hint=auto`
  （SDR 片源保持 120；HDR 片源运行时改 auto）。
- **运行时回退看门狗**：HDR swapchain 创建/呈现失败只在 mpv 日志里出现
  （`Failed (re)creating swapchain!` / `Failed presenting frame!` 等，见
  `MPVCorePlaybackEngine.hdrPassthroughFailureMarkers`）。tick 检测命中 →
  `setenv("MPV_APPLE_TV_HDR_FALLBACK","1")` + target-peak 回 120 → 退回 SDR 路径（不停在黑屏）。
- **真机验证结论**（2026-12-19，AV 4 等 HDR 片 + 合成测试片）：
  - HDR10 PQ 直通 ✅：`config 4(SDR)→config 54(ST2084)→target-peak=auto`，画面明显变亮、颜色正常。
  - HLG 直通 ✅：同样 `config 54 + target-peak=auto`，无回退。
  - SDR ✅：只 `config 4`，正确不触发 HDR。
  - 回退 ✅：设 `MPV_APPLE_TV_HDR_FALLBACK=1` 播 PQ 片 → 只 `config 4`、无 target-peak=auto、正常播放。

### 5.5 屏保（tvOS）
tvOS 屏保在「无 app 交互」约 1min 后触发。mpv 渲染进自己的 Metal layer，**SwiftUI 不算交互**，
所以播放中也会出屏保（声音还在）。解法：播放页 `.onAppear` 设
`UIApplication.shared.isIdleTimerDisabled = true`、`.onDisappear` 设回 `false`
（见 vidplay `StorePlayerScreen.swift`）。

### 5.6 播放进度可信度（防「看了 30 秒显示已看完」）
mpv 的 `time-pos` 偶尔会跳到末尾（EOF 假信号 / seek / 缓冲异常 / duration 估算突变），
无条件落库会把 `position==duration`（100%「已看完」）写进历史。解法是纯状态机
`PlaybackProgressTrust`（vidplay `MidplayerStoreCore`，有单测）：
- near-end（最后 5s）样本只有在**连续前进逼近**时才可持久化；
- 跳变判据 `delta > elapsed*rate*1.5+3` 或后退 >3s；跳进近尾 → 拒绝，须连续前进 ≥20s 才恢复可信；
- duration 显著变化（>max(5s,2%)）重置基线；显著缩小（<prev*0.9）同跳变处理；
- invalid（NaN / duration≤1 / position<1 / position>duration+1）完全忽略。

### 5.7 iOS 26+ Scene Lifecycle
iOS 26+ 要求 app 采用 Scene Lifecycle（UIApplicationSceneManifest），否则启动即 SIGTRAP。
详见 [INTEGRATION_TEST_REPORT.md](INTEGRATION_TEST_REPORT.md)「重要发现」。

### 5.8 User-Agent
libmpv 在 iOS 上对 `http-header-fields` 里的 User-Agent 会返回 400。MPVCore 已自动处理：
UA 走专用 `user-agent` option，其余 headers 走 `http-header-fields`（换行分隔）。

### 5.9 macOS 嵌入渲染（wid + CAMetalLayer，补丁 0004）
原版 mpv 的 `video/out/vulkan/context_mac.m`（`gpu-context=macvk`）在 macOS 上**总是创建独立的
`MacCommon NSWindow`、忽略 `wid`**，导致 SwiftUI/AppKit 嵌入时「有声音无画面」或弹出双窗口。
补丁 `0004`（`de5df70`）新增 `resolve_external_metal_layer(int64_t wid)`：宿主经
`MPVConfiguration.windowID` 传入 `CAMetalLayer*`（或持有它的 `NSView*`）时，直接绑定为
`VkMetalSurfaceCreateInfoEXT.pLayer`，跳过独立窗口创建。配套：
- `external_layer` 模式下 `uninit/swap_buffers/get_vsync/check_visible/update_render_opts` 空指针保护；
- `resize()`/`mac_vk_reconfig()` 直接读 `external_layer.drawableSize`（回退 `frame.size`）；
- `mac_vk_control()` 的 `VOCTRL_CHECK_EVENTS` 检测 `drawableSize` 变化自动 `ra_vk_ctx_resize` +
  上报 `VO_EVENT_RESIZE|VO_EVENT_EXPOSE`，窗口缩放/全屏切换实时响应。

嵌入要点（Midplayer macOS `1.0.0` 实测）：`maximumDrawableCount = 3`；窗口进入/退出原生全屏
（`willEnterFullScreen`/`willExitFullScreen` + 1.2s 兜底）及 live resize 期间**延迟 `drawableSize` 更新**，
消除 MoltenVK swapchain 连续重建造成的全屏卡顿；退出原生全屏后触发 `ao-reload` 防 CoreAudio 静默。
已通过 Mac App Store 严格沙盒（`com.apple.security.app-sandbox=true`）+ `codesign --verify --deep --strict`。

### 5.10 三端统一弱网缓存与缓冲（MPV 配置层，不写盘）
防闪存磨损与 Jetsam 内存暴涨，三端统一纯内存环形缓存 + 弱网断流重连：

| 配置项 | 统一策略 |
|---|---|
| `cache-on-disk` | `no`（纯内存环形缓存） |
| `demuxer-max-bytes`/`max-back-bytes` | iOS/tvOS `250MB`+`40MB`；macOS 动态分档（≤8GB 物理内存 `160MB`+`32MB`，>8GB `250MB`+`40MB`）；内存警告回落 `4MB` |
| `cache-secs`/`demuxer-readahead-secs` | 放开至 `240s`（由字节上限兜底：4K 约 30–60s，1080p 约 3–6 分钟） |
| `stream-lavf-o` | `reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=3,rw_timeout=15000000`（tvOS 放宽 `20000000`/`network-timeout=20` 兼容海外慢站） |
| `cache-pause-wait` | `1.0s` + `demuxer-donate-buffer=yes` + `stream-buffer-size=2MB` |
| 缓存进度显示 | 全端统一读相对前向缓存 `demuxer-cache-duration`（`bufferedAhead`），`bufferEnd = time + bufferedAhead`；防 iOS 绝对时间戳二次叠加 `time-pos` 的 2 倍虚假进度 |

### 5.11 iOS PiP 低开销链路（screenshot-raw + SIMD + DisplayImmediately）
`vo=gpu-next` + MoltenVK 无法直接对接 `AVPlayerLayer`，PiP 走 `AVSampleBufferDisplayLayer` +
`AVPictureInPictureController`（Midplayer iOS `1.0.19` 落地）：
- **内存安全**：`screenshotRaw` 返回持有裸指针的 `RawFrame` 前若先 `mpv_free_node_contents`，iPad 上
  帧 >1MB 触发 `libmalloc` 立即 `vm_deallocate` → 点 PiP 必崩（SIGSEGV use-after-free）。解法是闭包
  生命周期 `withScreenshotRaw(mpv:) { frame in ... }`，确保整帧拷贝完成后再释放 `mpv_node`；
- **SIMD alpha 填充**：逐像素 Swift 循环（Debug 每帧 ~35ms）→ `Accelerate`
  `vImageOverwriteChannelsWithScalar_ARGB8888(..., copyMask: 0x1)`（<0.2ms），同 stride 单次 `memcpy`；
- **紧凑分辨率**：PiP 读回上限 iPhone `640×360`、iPad `854×480`（保持宽高比 + 偶数尺寸），
  `vf=lavfi=[hwdownload,format=nv12,scale=W:H:flags=fast_bilinear]`，像素带宽降 ~65%；
- **60Hz 去重**：`16ms` 周期先读 `time-pos`，仅在推进 ≥4ms 或 250ms 心跳到期才 `screenshot-raw`；
- **离主线程直推**：高优先级串行 `displayQueue` 直接入队 + 每帧 `kCMSampleAttachmentKey_DisplayImmediately=true`，
  消除 PTS 与 `CMTimebase` 微漂移导致的系统丢帧；
- **退 PiP 防 1 帧卡顿**：`willStopPictureInPicture`（~250ms 缩回动画期间）提前卸载 `vf` 切回零拷贝
  VideoToolbox→MoltenVK；`recoverInlineAfterPiP()` 用健康检查 `verifyAudioOutput(alwaysReload:false)` 替代无条件 `ao-reload`。

### 5.12 tvOS 非阻塞起播（防遥控器冻结）
旧实现在 `@MainActor` 同步 `loadFile(..., timeout: 20, waitForFileLoaded: true)`，海外站 TLS/HLS 首包慢时
冻结主线程 20s 导致 Siri Remote `Menu` 无响应。改为 `loadFile(..., timeout: 0, waitForFileLoaded: false)`
毫秒级返回，`250ms` `tick()` 非阻塞 `mpv_wait_event(handle, 0)` 消费 `FILE_LOADED`/`END_FILE`（区分 `ERROR`/`EOF`）/`SHUTDOWN`，
配套 25s 墙钟起播看门狗 + 20s `networkTimeout`/`rw_timeout`。

---

## 6. 集成步骤（正式 midplayer）

1. **嵌入 xcframework**：把 `dist/mpv-core.xcframework` 拖入工程（Embed & Sign）。
2. **依赖 Swift 包**：`swift/MPVCore` 加为本地 package（或远程 release）。
3. **建播放引擎**：实现一个 `PlaybackEngine`（参考 vidplay `MPVCorePlaybackEngine.swift`）：
   - `open(url:)` → 建 CAMetalLayer → `MPVPlayer(configuration: .appleStandard)`（设 windowID）
     → `loadFile(url, headers:, startAt:)` → `play()`。
     （`.appleStandard` 预设 = `audioOutput:"audiounit"` + `gpuContext:"apple-tv"`，
     其余走 MPVConfiguration 默认：videoOutput gpu-next / gpuAPI vulkan / hwdec videotoolbox。）
   - 定时器 tick：读 `timePos`/`duration`/`pausedForCache`/`bufferedAhead` 驱动 UI + 进度落库。
   - 事件：`observeProperty` + `waitForEvent` 处理 fileLoaded / endFile / propertyChange。
   - 渲染调优：`applyRenderTuning`（target-peak/target-colorspace-hint）+ HDR 直通/回退（§5.4）。
4. **渲染视图**：CAMetalLayer 管理、旋转/锁屏 surface sync、HDR headroom（§5.4）。
5. **进度落库**：接 `PlaybackProgressTrust`（§5.6）。
6. **屏保**：播放页禁 idle timer（§5.5）。

> 逐方法迁移对照（KSPlayer/MPVPlaybackController → MPVCore）见 [MIDTV_INTEGRATION.md](MIDTV_INTEGRATION.md)。

### iOS 接入差异（相对 tvOS）

MPVCore 包与渲染链 iOS/tvOS 完全一致，差异只在 app 侧三点：

1. **渲染视图无 HDR headroom**：`MPVCoreMetalView` 的 tvOS 版在 tvOS 26+ 设
   `preferredDynamicRange=.high` + `contentsHeadroom=5.0`；iOS 版不设（iPhone 的 HDR 呈现
   走另一套，且 MPVCore 的 HDR 直通协商 `apple_tv_preferred_csp` 只在 tvOS 26+ 返回 HDR10
   csp，iOS 一律走 SDR tone-map，安全）。最小 iOS 渲染视图见
   `tests/ios-scene-host/Sources/MPVCoreMetalView.swift`。
2. **Scene Lifecycle**：iOS 26+ 强制 `UIApplicationSceneManifest`（否则启动 SIGTRAP），
   测试宿主 `SceneDelegate.swift` 是最小样板。
3. **postBuildScript 同款**：dylib team 证书重签 + ICD manifest 拷贝（§5.2/§5.3），
   `tests/ios-scene-host/project.yml` 是可直接照抄的 iOS 版。

> iOS 真机验证记录（2026-12-19，iPhone 15 Pro Max / iOS 27.2 / A17 Pro）：headless API 7/7；
> 真实渲染 `vo-configured=true`、playhead 推进、MoltenVK 驱动 A17 Pro GPU、swapchain 430x932
> 创建成功。**结论：MPVCore 平台无关，iOS 可直接复用，可交付其他 Apple 开发者。**

---

## 7. 发布清单（checklist）

- [ ] `./scripts/build-xcframework.sh all` 产出目标平台 slice（当前 dist 含 4 个：ios-arm64 / ios-arm64-simulator / tvos-arm64 / tvos-arm64-simulator），`dist/mpv-core.xcframework` 完整。
- [ ] 每个 slice 的 framework 根有 `MoltenVK_icd.json`，且 `library_path` 指向实际 dylib 名。
- [ ] 全部内嵌 dylib 已用 **team 证书**重签（postBuildScript，§5.3；打包脚本的 ad-hoc 只是占位）。
- [ ] 宿主 app 的 postBuildScript 把 ICD manifest 拷到 `<App>.app/vulkan/icd.d/` 并改写 `library_path`（§5.2）。
- [ ] `otool -L` 抽查：依赖全为 `@loader_path/...`，无绝对路径、无系统外 dylib。
- [ ] 真机冒烟：播放本地 + 网络 URL（带 headers）、暂停/seek/倍速、音轨/字幕切换、EOF 回调。
- [ ] tvOS 真机：HDR10 直通点亮（§5.4 序列）、SDR 正常、回退兜底可用。
- [ ] tvOS 真机：播放中不出屏保（§5.5）。
- [ ] 进度落库经 `PlaybackProgressTrust`，历史不出现假 100%（§5.6）。
- [ ] `./scripts/gen-sbom.sh` 更新 [SBOM.md](SBOM.md)，许可审计通过（全 LGPL/宽松，无 GPL/nonfree）。
- [ ] xcframework 二进制入库（`dist/` 在 .gitignore 但二进制被 git 跟踪，`git add` 直接生效）。

---

## 8. 已知限制

- **VO 生命周期不在 MPVCore 内**：CAMetalLayer/旋转/锁屏 surface sync 由 app 管。
- **MPVPlayer 非线程安全**：所有方法同一线程（事件循环线程）调用；`terminate()` 在事件循环停止后调。
- **HDR 直通依赖 tvOS 26+**：低版本走 SDR tone-map（`preferred_csp` 返回未知）。
- **缓存目录**：tvOS/iOS 应指向 app Caches 目录，勿用临时目录（系统会清理）。
- **AV1**：LGPL 构建无 GPL 组件，软解用 dav1d（BSD-2）+ FFmpeg 原生 av1dec 双保险；硬解需 A17 Pro / M 系。