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

**当前版本基线**（2026-12-19）：
- mpv `0.42.0-UNKNOWN`（libmpv 2）
- FFmpeg `9.1.git`（libavcodec 63.31.100）
- libplacebo `v7.419.0`（API v419）
- MoltenVK `1.4.3`（Vulkan ICD，api_version 1.4.0）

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
# → dist/mpv-core.xcframework（当前 3 个 slice：ios-arm64-simulator / tvos-arm64 / tvos-arm64-simulator；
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

### 5.3 dylib 必须签名（ad-hoc 即可）
**坑**：未签名的 dylib 在真机/新版 dyld 下报 `code signature invalid` 或被拒加载。
**解法**：打包脚本对 framework 内全部 dylib 做 ad-hoc 签名（`codesign -s -`）。
tv 工程另有 postBuildScript 处理 team-certificate 重签（见 docs/PLAN.md 提到的 dyld 签名要求）。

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

---

## 7. 发布清单（checklist）

- [ ] `./scripts/build-xcframework.sh all` 产出目标平台 slice（当前 dist 含 3 个：ios-arm64-simulator / tvos-arm64 / tvos-arm64-simulator），`dist/mpv-core.xcframework` 完整。
- [ ] 每个 slice 的 framework 根有 `MoltenVK_icd.json`，且 `library_path` 指向实际 dylib 名。
- [ ] 全部内嵌 dylib 已 ad-hoc 签名（`codesign -dv` 验证）。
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