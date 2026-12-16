# mpv-core

预编译的 [libmpv](https://github.com/mpv-player/mpv) 静态库 + Swift 封装，通过 XCFramework 分发。
为 Apple 平台（macOS / iOS / tvOS）应用提供开箱即用的 mpv 播放内核，无需自行编译 ffmpeg/mpv。

## 平台支持

| 平台 | 架构 | 状态 |
|------|------|------|
| macOS | arm64 | ✅ |
| iOS | arm64 | ✅ |
| tvOS | arm64 | ✅ |

## 快速开始

### Swift Package Manager

```swift
// Package.swift
.binaryTarget(
    name: "mpv",
    url: "https://github.com/your-org/mpv-core/releases/download/v0.1.0/mpv-core.xcframework.zip",
    checksum: "<sha256>"
)
```

```swift
import MPVCore

let player = try MPVPlayer(configuration: .appleStandard)
try? player.loadFile("https://example.com/video.mp4")
player.play()
```

### Xcode 工程

1. 把 `dist/mpv-core.xcframework` 拖入工程（Embed & Sign）
2. 添加 `swift/MPVCore` 为本地 Swift Package 依赖（或直接拖入 `Sources/MPVCore` 的源文件）
3. `import MPVCore`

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

### macOS（NSView / CAMetalLayer）

类似，用 NSView 的 windowNumber 或 CAMetalLayer 指针。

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
# 构建 xcframework（需要 mpv 源码 + ffmpeg 构建环境）
./build.sh

# 构建 Swift 包
cd swift/MPVCore
swift build

# 测试（需要测试视频）
MPV_TEST_VIDEO=/path/to/video.mp4 swift test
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

## License

mpv 核心库基于 GPL/LGPL（取决于构建配置），Swift 封装层 MIT。
详见 [docs/SBOM.md](docs/SBOM.md)。