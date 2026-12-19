// MPVConfiguration — mpv 启动配置
// 封装 createHandle 阶段需要设置的全部 option，宿主注入偏好值。
import Foundation

// MARK: - 字幕语言偏好

public enum MPVSubtitleLanguage: String, Sendable, CaseIterable {
    case off
    case chinese
    case english
    case auto

    /// mpv `sid` 预设值；nil 表示不设置（交给 mpv 自动挑）。
    var mpvSid: String? {
        switch self {
        case .off: return "no"
        case .chinese: return "chi"
        case .english: return "eng"
        case .auto: return nil
        }
    }
}

// MARK: - 播放配置

/// mpv 实例的完整启动配置。
///
/// 设计原则：
/// - 所有字段都有合理默认值，宿主只覆盖需要的部分
/// - 视频/音频输出默认 gpu-next + moltenvk（Apple 平台硬件加速）
/// - 缓存默认开启（网络源需要）
/// - 字幕样式可配（字体/大小/粗细/描边/ASS 覆盖）
public struct MPVConfiguration: Sendable {

    // MARK: 视频输出

    /// mpv `vo` 选项。默认 "gpu-next"（Vulkan 渲染管线）。
    public var videoOutput: String = "gpu-next"
    /// mpv `gpu-api`。默认 "vulkan"。
    public var gpuAPI: String = "vulkan"
    /// mpv `gpu-context`。nil 表示不设置，由 mpv 按平台自动探测。
    ///
    /// 自动探测在 Apple 平台会选到正确的 context（macOS→macvk、
    /// iOS/tvOS→apple-tv），但宿主显式设置可强制指定。注意各平台可用的
    /// context 名不同：macOS 是 "macvk"，iOS/tvOS 是 "apple-tv"，没有
    /// "moltenvk" 这个值（MoltenVK 是 Vulkan ICD，不是 gpu-context 名）。
    public var gpuContext: String? = nil
    /// mpv `wid`：渲染目标窗口标识（iOS/tvOS 上是 CAMetalLayer 指针，macOS 上是 NSView 指针）。
    /// nil 表示不设置（无画面场景）。
    public var windowID: Int64? = nil
    /// mpv `hwdec`：硬件解码。Apple 平台默认 "videotoolbox"。
    public var hardwareDecoding: String = "videotoolbox"

    // MARK: 音频输出

    /// mpv `ao`。iOS/tvOS 默认 "audiounit"，macOS 默认 "coreaudio"。
    public var audioOutput: String = "audiounit"
    /// mpv `audio-fallback-to-null`。默认 "no"（音频设备失败时报错而非静默）。
    public var audioFallbackToNull: Bool = false

    // MARK: 缓存

    /// mpv `cache`。默认 true（网络源需要 demuxer 缓存）。
    public var cacheEnabled: Bool = true
    /// 缓存上限（字节）。默认 512MB。写入 `demuxer-max-bytes`。
    public var cacheBytes: Int64 = 512 * 1024 * 1024
    /// 回退缓存上限（字节）。默认 cacheBytes / 2。写入 `demuxer-max-back-bytes`。
    public var cacheBackBytes: Int64? = nil
    /// 磁盘缓存目录。nil 表示纯内存缓存。写入 `demuxer-cache-dir`。
    public var cacheDirectory: String? = nil
    /// 磁盘缓存开关。默认 true（有 cacheDirectory 时生效）。写入 `cache-on-disk`。
    public var cacheOnDisk: Bool = true
    /// 播放完成后是否删除缓存文件。默认 false（保留，便于秒切）。写入 `demuxer-cache-unlink-files`。
    public var cacheUnlinkFiles: Bool = false
    /// 缓冲暂停等待秒数。默认 3。写入 `cache-pause-wait`。
    public var cachePauseWait: Int = 3
    /// 前瞻预读时长上限（秒）。nil 表示用 mpv 默认。写入 `cache-secs`。
    public var cacheSecs: Int? = nil
    /// 是否把未使用的回退缓存额度借给前向预读。写入 `demuxer-donate-buffer`。
    public var demuxerDonateBuffer: Bool = false
    /// 网络流单次读取缓冲（字节）。> 0 时写入 `stream-buffer-size`。
    public var streamBufferSize: Int = 0

    // MARK: 字幕

    /// 是否强制用自己的样式覆盖 ASS 内嵌样式。写入 `sub-ass-override`。
    public var subtitleOverrideStyle: Bool = false
    /// 字幕字号。写入 `sub-font-size`。
    public var subtitleFontSize: Int = 55
    /// 字幕是否粗体。写入 `sub-bold`。
    public var subtitleBold: Bool = false
    /// 字幕描边大小。写入 `sub-border-size`。
    public var subtitleOutline: Double = 1.0
    /// 字幕语言偏好。写入 `sid` 预设。
    public var subtitleLanguage: MPVSubtitleLanguage = .auto
    /// 字幕总开关。false 时写入 `sid=no`。
    public var subtitlesEnabled: Bool = true
    /// 字幕渲染器。默认 "fontconfig"（Apple 平台）。写入 `sub-font-provider`。
    public var subtitleFontProvider: String = "fontconfig"
    /// 字幕字体目录。nil 表示用系统默认。写入 `sub-fonts-dir`。
    public var subtitleFontsDirectory: String? = nil
    /// 首选字幕字体。nil 表示不设置。写入 `sub-font`。
    public var subtitleFont: String? = "PingFang SC"

    // MARK: 音轨

    /// 首选音轨语言（mpv `alang` 代码，如 "eng"/"chi"）。nil 表示自动。
    public var audioLanguage: String? = nil

    // MARK: 音量

    /// 初始音量（0–100，100=原始）。写入 `volume`。
    public var initialVolume: Int = 100
    /// 最大音量增益（≥ initialVolume）。写入 `volume-max`。
    public var volumeMax: Int = 100

    // MARK: 播放行为

    /// 高精度 seek。默认 true。写入 `hr-seek`。
    public var highResolutionSeek: Bool = true
    /// 播放结束后保持打开（不自动退出）。默认 true。写入 `keep-open`。
    public var keepOpen: Bool = true
    /// 是否匹配 OS 语言选字幕。默认 false。写入 `subs-match-os-language`。
    public var matchOSLanguage: Bool = false
    /// 倍速。写入 `speed`。
    public var playbackRate: Double = 1.0

    // MARK: 日志/调试

    /// 是否关闭终端输出。默认 true。写入 `terminal`。
    public var disableTerminal: Bool = true
    /// 是否关闭 OSC。默认 true。写入 `osc`。
    public var disableOSC: Bool = true
    /// 是否关闭 OSD 进度/音量条（快进/调音量时 mpv 自带的那个小条）。默认 true。写入 `osd-bar`。
    public var disableOSDBar: Bool = true
    /// 是否关闭默认按键绑定。默认 true。写入 `input-default-bindings`。
    public var disableInputBindings: Bool = true
    /// 是否关闭媒体键。默认 true。写入 `input-media-keys`。
    public var disableMediaKeys: Bool = true
    /// 日志级别。nil 表示不设置。写入 `msg-level`（如 "all=v"）。
    public var logLevel: String? = nil
    /// 日志文件路径。nil 表示不写文件。写入 `log-file`。
    public var logFile: String? = nil

    // MARK: HTTP

    /// 自定义 User-Agent。写入 `user-agent`。
    public var userAgent: String? = nil
    /// 网络超时（秒）。写入 `network-timeout`。
    public var networkTimeout: Int? = nil

    // MARK: 透传选项

    /// 任意 mpv option 透传（键=option 名，值=option 值）。
    ///
    /// 在 `mpv_initialize` 前批量 `mpv_set_option_string`，**覆盖**前面所有
    /// 强类型字段已设置的同名 option（最后写入者优先）。用于本封装未建模的
    /// 选项，例如：
    /// - `stream-buffer-size` / `demuxer-readahead-secs`：网络缓冲调优
    /// - `hls-bitrate`：HLS 码率选择（如 "1000" 或 "max"）
    /// - `msg-level`：细节日志（如 "demuxer=v,ad=v"）
    /// - `video-sync` / `interpolation`：播放同步策略
    ///
    /// 注意：只支持字符串型 option。FLAG/数值型 option 或需要
    /// `mpv_set_option`（非 string）的场景，请用 `MPVPlayer.handle`
    /// 直接调 raw C API（MPVCore 已 `@_exported import mpv`）。
    public var extraOptions: [String: String] = [:]

    // MARK: 工厂方法

    /// Apple 平台标准配置（iOS/tvOS）。
    public static var appleStandard: MPVConfiguration {
        var config = MPVConfiguration()
        config.audioOutput = "audiounit"
        config.gpuContext = "apple-tv"
        return config
    }

    /// macOS 标准配置。
    public static var macStandard: MPVConfiguration {
        var config = MPVConfiguration()
        config.audioOutput = "coreaudio"
        config.gpuContext = "macvk"
        return config
    }

    /// 无画面/无音频的纯解码配置（测试/属性查询用）。
    public static var headless: MPVConfiguration {
        var config = MPVConfiguration()
        config.videoOutput = "null"
        config.audioOutput = "null"
        config.audioFallbackToNull = true
        return config
    }
}
