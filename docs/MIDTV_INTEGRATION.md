# Midplayer tv 集成指南

> 面向：MIDTVPlayerKit（CatPlayerPlayer / tvOS + iOS 播放器）从 KSPlayer/MPVPlaybackController 迁移到 MPVCore
> 日期：2026-12-16

## 现状 vs 目标

### 现状（KSPlayer 方案）

```
CatPlayerPlayer
  └─ PlayerScreen.swift (SwiftUI)
       └─ MPVPlaybackController.swift (1496 行，直接调 libmpv C API)
            ├─ mpv_create / mpv_initialize / mpv_terminate_destroy
            ├─ mpv_set_option_string / mpv_get_property / mpv_set_property
            ├─ mpv_command / mpv_command_async / mpv_wait_event
            ├─ 手写 track-list NODE 解析
            ├─ 手写事件分发（FILE_LOADED / END_FILE / PROPERTY_CHANGE / LOG_MESSAGE）
            └─ 手写 HTTP headers（http-header-fields 换行分隔）
```

### 目标（MPVCore 方案）

```
CatPlayerPlayer
  └─ PlayerScreen.swift (SwiftUI)
       └─ MPVPlayer (MPVCore)
            ├─ init(configuration:)  ← 替代 createHandle + 全部 option 设置
            ├─ loadFile(url, headers:, startAt:)  ← 替代 load() + applyHTTPHeaders
            ├─ tracks() / audioTracks() / subtitleTracks()  ← 替代手写 track-list 解析
            ├─ selectAudio(id:) / selectSubtitle(id:) / subtitlesOff()
            ├─ volume / speed / timePos / duration / ...  ← 替代手写 property 读写
            ├─ observeProperty / waitForEvent / toMPVEvent  ← 替代手写事件分发
            └─ terminate()
```

## 迁移步骤

### 1. 添加 MPVCore 依赖

**Swift Package 方式**（推荐）：

```swift
// MIDTV/Packages/MIDTVPlayerKit/Package.swift
dependencies: [
    .package(path: "../../mpv-core/swift/MPVCore"),  // 本地开发
    // 或远程：
    // .package(url: "https://github.com/lonelyice521/mpv-core", from: "0.1.0"),
],
targets: [
    .target(
        name: "MIDTVPlayerKit",
        dependencies: ["MPVCore"],  // 替代 KSPlayer/MPVPlayer
        ...
    ),
]
```

**Xcode 工程方式**：

把 `mpv-core/dist/mpv-core.xcframework` 拖入工程（Embed & Sign），
再把 `mpv-core/swift/MPVCore` 加为本地 package 依赖。

### 2. 替换 MPVPlaybackController

MPVPlaybackController 的核心职责可以全部映射到 MPVCore：

| MPVPlaybackController 方法 | MPVCore 等价 |
|---|---|
| `createHandle()` + 全部 `setOption` | `MPVPlayer.init(configuration:)` |
| `load(url:headers:rate:volume:startAt:resume:)` | `player.loadFile(url, headers:, startAt:)` + `setDoubleProperty("speed"/"volume")` + `setStringProperty("pause")` |
| `applyHTTPHeaders(_:)` | `player.applyHTTPHeaders(_:)` |
| `intProperty(_:)` / `doubleProperty(_:)` | `player.intProperty(_:)` / `player.doubleProperty(_:)` |
| 手写 track-list 解析 | `player.tracks()` / `player.audioTracks()` / `player.subtitleTracks()` |
| `reselect(subtitleID:audioID:)` | `player.selectAudio(id:)` / `player.selectSubtitle(id:)` |
| `subtitlesOff` | `player.subtitlesOff()` |
| 事件循环 `mpv_wait_event` + switch | `toMPVEvent()` + switch |
| `resizeRenderTarget` / `scheduleSurfaceSync` | 保留（平台特定，MPVCore 不管 VO） |
| `terminate()` | `player.terminate()` |

### 3. 配置映射

MPVPlaybackController 的 option 设置 → MPVConfiguration 字段：

```swift
var config = MPVConfiguration.appleStandard  // 或 .macStandard

// 视频输出（这些是 appleStandard 默认值，显式列出供参考）
config.videoOutput = "gpu-next"
config.gpuAPI = "vulkan"
config.gpuContext = "moltenvk"
config.hardwareDecoding = "videotoolbox"

// 音频输出
config.audioOutput = "audiounit"  // iOS/tvOS

// 缓存
config.cacheEnabled = true
config.cacheBytes = 512 * 1024 * 1024
config.cachePauseWait = 3

// 字幕
config.subtitleLanguage = .chinese
config.subtitleFontSize = 55
config.subtitleBold = true
config.subtitleOutline = 1.0
config.subtitlesEnabled = true
config.subtitleFontProvider = "fontconfig"
config.subtitleFontsDirectory = myFontsDir  // 如果有内置字体
config.subtitleFont = "PingFang SC"

// 音轨
config.audioLanguage = "eng"  // 或 nil 自动

// 音量
config.initialVolume = 100
config.volumeMax = 100

// 播放行为
config.highResolutionSeek = true
config.keepOpen = true

// 日志/调试
config.disableTerminal = true
config.disableOSC = true
config.disableInputBindings = true
config.disableMediaKeys = true
// config.logLevel = "all=v"   // 调试时打开
// config.logFile = "/tmp/mpv.log"

// HTTP
config.userAgent = "MyApp/1.0"
config.networkTimeout = 30

// 渲染目标（必须在 init 前设好）
config.windowID = myMetalLayerPointer

let player = try MPVPlayer(configuration: config)
```

### 4. 事件循环迁移

**旧方式**（MPVPlaybackController 内手写）：

```swift
while !shouldStop {
    guard let event = mpv_wait_event(handle, 0.05) else { continue }
    let id = event.pointee.event_id
    switch id {
    case MPV_EVENT_FILE_LOADED: ...
    case MPV_EVENT_END_FILE:
        let end = event.pointee.data!.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        if end.reason == MPV_END_FILE_REASON_EOF { ... }
    case MPV_EVENT_PROPERTY_CHANGE:
        let prop = event.pointee.data!.assumingMemoryBound(to: mpv_event_property.self).pointee
        ...
    case MPV_EVENT_LOG_MESSAGE:
        let log = event.pointee.data!.assumingMemoryBound(to: mpv_event_log_message.self).pointee
        ...
    }
}
```

**新方式**（MPVCore）：

```swift
// 注册观测
player.observeProperty("time-pos")
player.observeProperty("pause", format: MPV_FORMAT_FLAG)
player.requestLogMessages("info")

// 事件循环
while !shouldStop {
    guard let e = mpv_wait_event(player.handle, 0.05) else { continue }
    if let event = toMPVEvent(e.pointee) {
        switch event {
        case .fileLoaded:
            // 文件加载完成
        case .endFile(let reason):
            if reason == .eof { /* 播放结束 */ }
        case .propertyChange(let name, let format, let data):
            // data 指向 mpv 内部内存，当场拷贝需要的值
            // 例如读 time-pos：
            // var v: Double = 0
            // mpv_get_property(player.handle, "time-pos", MPV_FORMAT_DOUBLE, &v)
        case .logMessage(let level, let prefix, let text):
            // 日志
        default:
            break
        }
    }
}
```

### 5. 轨道选择迁移

**旧方式**（手写 track-list 解析）：

```swift
var node = mpv_node()
mpv_get_property(handle, "track-list", MPV_FORMAT_NODE, &node)
// ... 手写 NODE_ARRAY → NODE_MAP 解析 ...
mpv_free_node_contents(&node)
```

**新方式**：

```swift
let audio = player.audioTracks()
for track in audio {
    print(track.id, track.title, track.language, track.codec)
}
player.selectAudio(id: 2)  // 选第 2 条音轨
player.selectAudio(id: nil) // 自动
```

### 6. 属性读写迁移

**旧方式**：

```swift
var pos: Double = 0
mpv_get_property(handle, "time-pos", MPV_FORMAT_DOUBLE, &pos)

var vol: Double = 100
mpv_set_property(handle, "volume", MPV_FORMAT_DOUBLE, &vol)

var pause: Int32 = 1
mpv_set_property(handle, "pause", MPV_FORMAT_FLAG, &pause)
```

**新方式**：

```swift
let pos = player.timePos          // Double
player.setDoubleProperty("volume", 50)
// pause 用命令：
player.pause()  // cycle pause
// 或直接：
player.setStringProperty("pause", "yes")  // 注意：pause 是 FLAG 不是 string
// 更推荐：
player.command("cycle", "pause")
```

### 7. 不需要迁移的部分（保留平台特定代码）

以下功能与 mpv 内核无关，保留在 MIDTVPlayerKit 中：

- **渲染视图管理**：CAMetalLayer 创建/销毁、drawableSize 更新、VO reconfig 回调
- **旋转处理**：`resizeRenderTarget` / `scheduleSurfaceSync`（MoltenVK 只在 VO reconfig 时采样 drawableSize）
- **音频会话**：`AVAudioSession` 配置（iOS）
- **PiP**：`MPVPiPFrameSource`（如果 tvOS 需要）
- **UI 状态**：`@Published` 属性、播放/暂停状态机、缓冲指示器

## 注意事项

### iOS 26+ Scene Lifecycle

iOS 26 以上系统要求 app 采用 Scene Lifecycle（UIApplicationSceneManifest），
否则启动即 SIGTRAP。详见 [INTEGRATION_TEST_REPORT.md](INTEGRATION_TEST_REPORT.md) 的「重要发现」节。

### User-Agent 特殊处理

libmpv 在 iOS 上对 `http-header-fields` 里的 User-Agent 会返回 400。
MPVCore 已自动处理：UA 走专用 `user-agent` option，其余 headers 走 `http-header-fields`（换行分隔）。

### 缓存目录

tvOS/iOS 上 `cacheDirectory` 应指向 app 的 Caches 目录（`FileManager.default.urls(for: .cachesDirectory, ...)`），
不要用临时目录（系统可能清理）。

### 线程安全

MPVPlayer 不是线程安全的。所有方法应在同一线程调用（通常是事件循环线程）。
`terminate()` 应在事件循环停止后调用。

### 属性观测 vs 轮询

- **observeProperty**：注册后属性变化会在事件里收到 `propertyChange`，适合低频属性（pause/volume）
- **轮询**：适合高频属性（time-pos/bufferEnd），用 Timer 或事件循环间隔读
- 两者可以混用，但注意不要重复读（observeProperty 已经触发事件了）

## 验证清单

迁移完成后，逐项验证：

- [ ] 播放本地视频文件
- [ ] 播放网络 URL（带 Referer/Cookie/UA headers）
- [ ] 暂停/恢复
- [ ] 绝对 seek + 相对 seek
- [ ] 音量调节
- [ ] 倍速播放
- [ ] 音轨选择（多音轨视频）
- [ ] 字幕开关 + 字幕轨选择
- [ ] 播放结束（EOF）回调
- [ ] 缓冲状态显示（pausedForCache / bufferEnd）
- [ ] 旋转后画面正常（iOS）
- [ ] 锁屏/解锁后播放正常（iOS 后台保留内核）
- [ ] PiP（如果支持）