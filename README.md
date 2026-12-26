# mpv-core

预编译的 [libmpv](https://github.com/mpv-player/mpv) 静态库 + Swift 封装，通过 XCFramework 分发。
为 Apple 平台（macOS / iOS / tvOS）应用提供开箱即用的 mpv 播放内核，无需自行编译 ffmpeg/mpv。

> **仓库已公开。** Release 资产免鉴权下载：
> `https://github.com/lonelyice521/mpv-core/releases/download/v0.1.2/mpv-core.xcframework.zip`
> 快速接入示例工程见 [`examples/ios-quickstart/`](examples/ios-quickstart)——`xcodegen generate` 后打开即跑。
> 升级组件 / 对外接线的标准流程见 [`docs/COMPONENT-WORKFLOW.md`](docs/COMPONENT-WORKFLOW.md)。

## 平台支持

| 平台 | 架构 | 状态 | 验证 |
|------|------|------|------|
| macOS | arm64 | ✅ | 本机渲染（MoltenVK）；**已支持通过 `wid` 传入宿主 `CAMetalLayer`/`NSView` 嵌入渲染（`gpu-context=macvk`，补丁 `0004`）**，已在 Mac App Store 沙盒版 Midplayer `1.0.0`（Apple Silicon）验证通过 |
| iOS 真机 | arm64 | ✅ | iPhone 15 Pro Max 真机渲染 + headless API 全过；已在 Midplayer `1.0.19` 全量替换旧裸 C 播放层，完成 iPhone & iPad 真机全屏自适应、弱网重连环形缓存、基于 `screenshot-raw` + SIMD `vImage` + `DisplayImmediately` 的低开销 30fps 画中画（PiP）验证 |
| tvOS 真机 | arm64 | ✅ | vidplay tv 生产在用，HDR10 直通已验证；已在 Midplayer `1.9.17` 验证非阻塞起播（`waitForFileLoaded: false` + 宿主事件消费）与弱网断流重连 |
| iOS 模拟器 | arm64 | ✅ | macOS 本机 MoltenVK |
| tvOS 模拟器 | arm64 | ✅ | macOS 本机 MoltenVK |

> 5 个 slice 全部自包含：依赖经 `install_name_tool` 改为 `@loader_path`/`@rpath`，无绝对路径、无系统外 dylib；
> 每个 slice 内嵌全套依赖 dylib + `MoltenVK_icd.json`（Vulkan ICD manifest）。
> 重建方式与逐平台坑见 [docs/MPVCORE_ARCHITECTURE.md](docs/MPVCORE_ARCHITECTURE.md)。
> 三端生产验证基线（均通过真机实测并提交 App Store 审核）：iOS/iPadOS Midplayer `1.0.19 (Build 54)`、tvOS Midplayer `1.9.17 (Build 374)`、macOS Midplayer `1.0.0 (Build 3)`。

## 格式支持矩阵

mpv 内核（FFmpeg 63 + libavcodec 63.31.100）开箱支持主流容器与编码，三平台一致。

### 容器

| 容器 | 扩展名 | 状态 |
|------|--------|------|
| Matroska / WebM | `.mkv` `.webm` | ✅ |
| QuickTime / MP4 / M4A / 3GP | `.mov` `.mp4` `.m4a` `.3gp` `.3g2` | ✅ |
| AVI | `.avi` | ✅ |
| MPEG-TS / M2TS | `.ts` `.m2ts` | ✅ |
| FLV | `.flv` | ✅ |
| HLS / DASH 流 | `.m3u8` `.mpd` | ✅ |

### 视频编码

| 编码 | 解码器 | 硬解 | 状态 |
|------|--------|------|------|
| H.264 / AVC | h264 | VideoToolbox | ✅ |
| HEVC / H.265 | hevc | VideoToolbox | ✅ |
| AV1 | **libdav1d**（软解）+ 原生 av1 | VideoToolbox（A17 Pro / M 系） | ✅ |
| VP9 | vp9 | — | ✅ |
| VP8 | vp8 | — | ✅ |
| ProRes | prores | — | ✅ |
| MPEG-4 Part 2 | mpeg4 | — | ✅ |
| MPEG-2 | mpeg2video | — | ✅ |
| VC-1 | vc1 | — | ✅ |
| Theora | theora | — | ✅ |

### 音频编码

| 编码 | 解码器 | 状态 |
|------|--------|------|
| AAC | aac | ✅ |
| MP3 | mp3 | ✅ |
| MP2 | mp2 | ✅ |
| AC-3 / E-AC-3 | ac3 / eac3 | ✅ |
| **DTS / DTS-HD** | dca（core + MA/HRA/XLL/LBR 扩展） | ✅ |
| FLAC | flac | ✅ |
| Opus | opus | ✅ |
| Vorbis | vorbis | ✅ |
| TrueHD | truehd | ✅ |
| ALAC | alac | ✅ |
| WMA 系 | wmav1 / wmav2 / wmapro / wmalossless | ✅ |

### 字幕

| 字幕 | 解码器 | 状态 |
|------|--------|------|
| PGS（蓝光图像字幕） | pgssub | ✅ |
| SubRip / SRT | subrip | ✅ |
| ASS / SSA | ass / ssa | ✅ |
| DVD subtitle | dvdsub | ✅ |
| DVB subtitle | dvbsub | ✅ |
| WebVTT | webvtt | ✅ |
| Mov text | mov_text | ✅ |

### 高动态范围 / Dolby Vision

| 特性 | 实现 | 状态 |
|------|------|------|
| HDR10 / HLG | libplacebo 色调映射 | ✅ |
| **Dolby Vision** | mpv dovi_split → FFmpeg dovi_split BSF → libdovi RPU 解析 → libplacebo `pl_shader_dovi_reshape` 颜色映射 | ✅ |
| DV Profile 5 / 7 / 8 | 支持（Profile 7 拆 BL+EL，BL 为 HDR10 兼容流叠加 RPU 元数据还原 DV 色彩） | ✅ |

> **DTS 说明**：DTS-HD High Resolution Audio (HRA) 与 Master Audio (MA) 均可解码；
> DTS:X（基于 MA 的对象音频）解出核心 + 对象元数据，对象渲染需设备端支持。

> **AV1 说明**：LGPL 构建不含 GPL 组件，AV1 软解用 dav1d（BSD-2）+ FFmpeg 原生 av1dec.c 双保险；
> 硬解走 VideoToolbox（A17 Pro 芯片 / M 系芯片支持 AV1 硬解）。

## 渲染能力

| 能力 | 说明 |
|------|------|
| gpu-next + MoltenVK | 默认渲染链，Vulkan → Metal（iOS/tvOS/macOS 一致） |
| CAMetalLayer 直渲 | iOS/tvOS/macOS 均支持外部 layer 渲染 |
| 硬件解码 | VideoToolbox（H.264/HEVC/AV1，视芯片代际） |
| 字幕渲染 | libass（ASS/SSA/SRT）+ mpv 内置 OSD（PGS/DVD/DVB 图像字幕） |

## 快速开始

### 方式 A · Xcode 工程（最快）

1. 把 `dist/mpv-core.xcframework` 拖入工程（**Embed & Sign**）
2. 添加 `swift/MPVCore` 为本地 Swift Package 依赖（或直接拖入 `Sources/MPVCore` 的源文件）
3. 在 app 的 **Build Phases → Post-Actions** 加一段脚本：对 `Frameworks/mpv.framework/*.dylib`
   用 team 证书重签，并把 ICD manifest 拷到 `<App>.app/vulkan/icd.d/`（照抄
   [tests/ios-scene-host/project.yml](tests/ios-scene-host/project.yml) 的 postBuildScript，
   真机 dyld 要求每个内嵌 dylib 都有有效签名，详见
   [docs/MPVCORE_ARCHITECTURE.md](docs/MPVCORE_ARCHITECTURE.md) §5.3）
4. `import MPVCore`

```swift
import MPVCore

var config = MPVConfiguration.appleStandard   // iOS/tvOS
config.windowID = metalLayerHandle           // CAMetalLayer 指针
let player = try MPVPlayer(configuration: config)
try? player.loadFile("https://example.com/video.mp4")
player.play()
```

### 方式 B · 私有仓库 + Swift Package（团队/多工程复用）

把本仓库作为依赖加进宿主工程的 Package Dependencies：

```swift
// Package.swift（宿主工程）
.package(url: "https://github.com/lonelyice521/mpv-core.git", from: "0.1.0"),
// 或在 Xcode 里 File → Add Package Dependencies → 输入仓库 URL
```

然后在 target 里依赖 `MPVCore` 产品（`swift/MPVCore/Package.swift` 已声明库产品 + 二进制 target）。

### 方式 C · 二进制 release（跨仓库分发，MPV-KIT 式）

发版时把 `dist/mpv-core.xcframework` 打成 zip 附到 GitHub Release，消费方用 `.binaryTarget` 引用：

```swift
.binaryTarget(
    name: "mpv-core",
    url: "https://github.com/lonelyice521/mpv-core/releases/download/v0.1.2/mpv-core.xcframework.zip",
    checksum: "378cfae5c56fbc44a7871a4e173d0588b6b0bb948b083ef8947f1b497d7c1da6"
)
```

> **私有仓注意**：本仓库已转 public，Release 资产免鉴权下载，消费方无需 `gh auth login`。

> 完整构建（从源码重建 5 个 slice）见 [docs/MPVCORE_ARCHITECTURE.md](docs/MPVCORE_ARCHITECTURE.md) §4；
> 组件版本基线、格式支持矩阵、真机验证记录见下文与同文档 §1。

## API 概览

### MPVPlayer — 核心引擎

一个 `MPVPlayer` 实例 = 一个 mpv handle。封装了 create / initialize / load / command / property / event / terminate 全流程。

```swift
// 无配置（headless 默认：vo/ao=null，适合纯属性查询）
let player = try MPVPlayer()

// 带配置（推荐）
var config = MPVConfiguration.appleStandard  // 或 .macStandard / .headless
config.windowID = myLayerHandle  // 渲染目标（iOS/tvOS 上是 CAMetalLayer 指针）
let player = try MPVPlayer(configuration: config)
```

**播放控制**

```swift
player.loadFile(url)                  // 加载文件/URL（replace 模式）
player.loadFile(url, headers: [...])  // 带 HTTP 头（Referer/Cookie/UA 等）
player.loadFile(url, startAt: 30.0)   // 从 30 秒开始
player.play()
player.pause()
player.stop()
player.seek(60.0)     // 绝对 seek（秒）
player.skip(10.0)     // 相对 seek（正=快进，负=快退）
player.command("sub-reload")  // 任意 mpv 命令
```

**属性查询**

```swift
player.duration      // Double，总时长（秒）
player.timePos       // Double，当前位置
player.isPaused      // Bool
player.volume        // Int（0-100+）
player.speed         // Double，倍速
player.eofReached    // Bool，是否播放结束
player.pausedForCache // Bool，是否因缓冲暂停
player.bufferEnd     // Double，已缓冲到的位置
player.cacheSpeed    // Double，缓存速度（字节/秒）
player.videoWidth / videoHeight   // 解码尺寸
player.sourceWidth / sourceHeight // 源尺寸
player.videoCodec    // 编码（如 "h264"）
player.audioTrackID  // 当前音轨 id（-1=无）
player.subtitleTrackID // 当前字幕轨 id（-1=无）

// 任意属性
player.doubleProperty("demuxer-cache-time")
player.intProperty("width")
player.boolProperty("pause")
player.stringProperty("current-vo")
```

**属性设置**

```swift
player.setStringProperty("aid", "2")    // 选音轨
player.setStringProperty("sid", "no")   // 关字幕
player.setDoubleProperty("volume", 50)
player.setDoubleProperty("speed", 1.5)
```

**轨道**

```swift
let all = player.tracks()               // 全部轨道
let audio = player.audioTracks()        // 音轨
let subs = player.subtitleTracks()      // 字幕轨

for track in audio {
    print(track.id, track.title, track.language, track.codec)
}

player.selectAudio(id: 2)   // 选 id=2 的音轨
player.selectAudio(id: nil) // 自动选择
player.subtitlesOff()       // 关闭字幕
```

**事件**

```swift
// 注册属性观测（变化时在事件循环里收到 propertyChange）
player.observeProperty("time-pos")
player.observeProperty("pause", format: MPV_FORMAT_FLAG)

// 请求日志消息
player.requestLogMessages("info")

// 等待特定事件（同步）
player.waitForEvent(MPV_EVENT_FILE_LOADED, endEvent: MPV_EVENT_END_FILE, timeout: 10)

// 事件循环中转换事件
while true {
    guard let e = mpv_wait_event(player.handle, 0.05) else { break }
    if let event = toMPVEvent(e.pointee) {
        switch event {
        case .fileLoaded:          // 文件加载完成
        case .endFile(let reason): // 播放结束（reason: .eof/.error/.stop/...）
        case .propertyChange(let name, _, let data): // 属性变化
        case .logMessage(let level, _, let text):     // 日志
        default: break
        }
    }
}
```

### MPVConfiguration — 启动配置

```swift
var config = MPVConfiguration()

// 视频输出
config.videoOutput = "gpu-next"      // VO
config.gpuAPI = "vulkan"             // GPU API
config.gpuContext = "moltenvk"       // GPU 上下文（Apple 平台）
config.windowID = myLayer            // 渲染目标（CAMetalLayer/NSView 指针）
config.hardwareDecoding = "videotoolbox"

// 音频输出
config.audioOutput = "audiounit"     // iOS/tvOS
// config.audioOutput = "coreaudio"  // macOS

// 缓存
config.cacheEnabled = true
config.cacheBytes = 512 * 1024 * 1024  // 512MB
config.cacheDirectory = "/tmp/mpv-cache" // 磁盘缓存
config.cachePauseWait = 3

// 字幕
config.subtitleLanguage = .chinese   // 语言偏好
config.subtitleFontSize = 55
config.subtitleBold = true
config.subtitlesEnabled = true

// 音轨
config.audioLanguage = "eng"

// 音量
config.initialVolume = 80
config.volumeMax = 130

// HTTP
config.userAgent = "MyApp/1.0"
config.networkTimeout = 30

// 工厂
let apple = MPVConfiguration.appleStandard  // iOS/tvOS
let mac = MPVConfiguration.macStandard      // macOS
let headless = MPVConfiguration.headless    // 无画面/无音频
```

### MPVTrack — 轨道信息

```swift
struct MPVTrack {
    let id: Int64          // mpv 全局轨道 id（写入 aid/sid 用）
    let ffIndex: Int64     // FFmpeg 流索引
    let type: MPVTrackType // .video / .audio / .sub
    let title: String
    let language: String   // "eng" / "chi" / ...
    let codec: String      // "aac" / "hdmv_pgs_subtitle" / ...
    let selected: Bool
    let channels: Int
    let isDefault: Bool
    let isImageSubtitle: Bool  // PGS/DVD 等图像字幕
}
```

### MPVEvent — 事件类型

```swift
enum MPVEvent {
    case fileLoaded
    case videoReconfig
    case playbackRestart
    case endFile(reason: MPVEndFileReason)  // .eof/.stop/.quit/.error/.redirect
    case propertyChange(name: String, format: mpv_format, data: UnsafeMutableRawPointer?)
    case logMessage(level: String, prefix: String, text: String)
    case other(id: mpv_event_id)
}
```

## 渲染集成

MPVPlayer 不拥有 UI。宿主负责：

### iOS / tvOS（CAMetalLayer + MoltenVK）

```swift
let metalLayer = CAMetalLayer()
metalLayer.device = MTLCreateSystemDefaultDevice()
metalLayer.pixelFormat = .bgra8Unorm
metalLayer.frame = view.bounds
view.layer.addSublayer(metalLayer)

// 把 CAMetalLayer 指针传给 mpv（wid = layer 指针的 Int64 表示）
var config = MPVConfiguration.appleStandard
config.windowID = Int64(bitPattern: UInt64(UInt(bitPattern:
    Unmanaged.passUnretained(metalLayer).toOpaque())))
let player = try MPVPlayer(configuration: config)
```

### macOS（NSView / CAMetalLayer 嵌入）

macOS 上用 `gpu-context=macvk`，把宿主 `CAMetalLayer`（或持有它的 `NSView`）指针经 `wid` 传入，
mpv 直接渲染进宿主 layer，**不再创建独立 `MacCommon` 窗口**（补丁 `0004`，修复"有声音无画面/双窗口"）：

```swift
let metalLayer = CAMetalLayer()
metalLayer.device = MTLCreateSystemDefaultDevice()
metalLayer.pixelFormat = .bgra8Unorm
metalLayer.frame = view.bounds
view.layer?.addSublayer(metalLayer)

var config = MPVConfiguration.macStandard   // gpu-context = macvk
config.windowID = Int64(bitPattern: UInt64(UInt(bitPattern:
    Unmanaged.passUnretained(metalLayer).toOpaque())))
let player = try MPVPlayer(configuration: config)
```

> 嵌入要点（Midplayer macOS `1.0.0` 实测）：`maximumDrawableCount = 3`；窗口进入/退出原生全屏
> 及 live resize 期间延迟 `drawableSize` 更新，消除 MoltenVK swapchain 连续重建造成的全屏卡顿；
> 退出原生全屏后触发 `ao-reload` 防 CoreAudio 静默。

## 事件循环模式

MPVCore 不自动起线程。宿主选择一种：

1. **wait_event 轮询**（简单，适合主线程）：
   ```swift
   Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
       guard let e = mpv_wait_event(player.handle, 0) else { return }
       // 处理事件
   }
   ```

2. **mpv_set_wakeup_callback + 专用线程**（推荐，适合生产）：
   ```swift
   mpv_set_wakeup_callback(player.handle, wakeupCallback, context)
   // 在回调里 signal 一个 dispatch source，事件处理在专用线程
   ```

3. **mpv_render_context + 外部渲染循环**（最灵活，适合 Metal/OpenGL 直渲）：
   参考 mpv 的 `libmpv_render` API。

## 构建

```bash
# 1) 从源码重建全部依赖 + 5 个 slice（首次约数十分钟；逐平台细节见 docs/MPVCORE_ARCHITECTURE.md §4）
./scripts/build-deps.sh          # macOS host 依赖（libmpv 本机版）
./scripts/build-deps-vulkan.sh   # Vulkan 链（MoltenVK / SPIRV-Tools / glslang）
./scripts/build-moltenvk.sh ios  # iOS 真机 MoltenVK（设备 SDK 交叉，见 §5.1）
./scripts/build-moltenvk.sh tvos # tvOS 真机 MoltenVK
./scripts/build-xcframework.sh all   # → dist/mpv-core.xcframework（5 slice）

# 2) 构建 / 测试 Swift 包
cd swift/MPVCore && swift build
MPV_TEST_VIDEO=/path/to/video.mp4 swift test

# 3) iOS 真机渲染冒烟（照抄 tests/ios-scene-host）
```

## 目录结构

```
mpv-core/
├── dist/
│   └── mpv-core.xcframework/    # 预编译 XCFramework
├── swift/
│   └── MPVCore/
│       ├── Package.swift
│       ├── Sources/MPVCore/
│       │   ├── MPVPlayer.swift        # 核心引擎
│       │   ├── MPVConfiguration.swift # 启动配置
│       │   ├── MPVTrack.swift         # 轨道信息
│       │   └── MPVEvent.swift         # 事件类型
│       └── Tests/MPVCoreTests/
│           ├── IntegrationTests.swift       # 基础集成测试
│           └── MPVCoreExtensionTests.swift  # 扩展 API 测试
├── docs/
│   ├── PLAN.md                 # 构建计划
│   ├── SBOM.md                 # 软件物料清单
│   └── INTEGRATION_TEST_REPORT.md  # 集成测试报告
└── README.md
```

## Roadmap

### v0.2.0（计划中）— MPVCore Swift SDK 通用 API 沉淀

三端（iOS `1.0.19` / tvOS `1.9.17` / macOS `1.0.0`）真机落地中验证出的通用能力，
计划沉淀进 `swift/MPVCore`，让宿主无需直接写 raw C `mpv_wait_event` 指针转换或自行处理帧生命周期：

- **内存安全的 `withScreenshotRaw` API**：现有 `MPVPlayer.screenshotRaw` 写临时文件且较慢，且
  早期版本曾因「返回持有裸指针的 `RawFrame` 前先 `mpv_free_node_contents`」在 iPad 上触发
  use-after-free（帧 >1MB 时 `libmalloc` 立即 `vm_deallocate` → 点 PiP 必崩）。计划在 `MPVPlayer`
  提供 `withScreenshotRaw(_ body: (RawFrame) -> T)`：闭包内保活 `mpv_node`，整帧拷贝完成后才释放，
  从根上杜绝悬空指针。
- **非阻塞事件消费封装**：暴露 `pollEvent() -> MPVEvent?` 辅助方法，宿主用 250ms `tick()` 非阻塞
  `mpv_wait_event(handle, 0)` 消费 `FILE_LOADED`/`END_FILE`/`SHUTDOWN`，无需手写指针转换。
- **Apple Silicon / 弱网配置预设**：`MPVConfiguration` 补充 `.appleWeakNetworkDefaults` /
  `.macOSEmbedded` 推荐预设（含 `stream-lavf-o` 重连参数、`cache-secs=240`、M1 8GB
  `swapchain-depth=2`、动态分档缓存等三端实测最优项）。
- **集成坑点文档**：把真机踩坑沉淀进 `docs/`（iOS 后台 `ao-reload` 稳态重建、iOS PiP
  `DisplayImmediately` 防 PTS 丢帧、macOS 全屏动画期间延迟 `drawableSize`、App Store
  `repack-mpv-frameworks.py` 框架重打包规则）。

> 这些是 Swift 封装层增强，**不改变已发布的 xcframework 二进制**；v0.1.2 的
> `mpv-core.xcframework` 与上述 API 落地相互独立。

## License

mpv 核心库基于 **LGPL-2.1+**（LGPL 构建：FFmpeg 未启用 GPL/version3/nonfree 组件，mpv `-Dgpl=false`，排除 x264/x265/libbluray/libcurl/rubberband/libzvbi）；Swift 封装层 MIT。
完整组件许可清单见 [docs/SBOM.md](docs/SBOM.md)，许可文本在 `dist/licenses/`。