// MPVPlayer — libmpv 的 Swift 封装（核心引擎）
//
// 设计：一个 MPVPlayer 实例 = 一个 mpv handle。宿主负责：
// - 渲染视图管理（wid 设置）
// - 事件循环驱动（event loop 或 wait_event 轮询）
// - 属性轮询（time-pos/duration 等）
//
// MPVPlayer 本身不拥有 UI，也不自动起线程——这些由宿主决定。
import Foundation
import mpv

// MARK: - 错误

public enum MPVError: Error {
    case createFailed
    case initializeFailed(rc: Int32)
}

// MARK: - 播放器

public final class MPVPlayer {
    /// 原始 mpv handle。高级宿主可直接用（需要 import mpv）。
    public private(set) var handle: OpaquePointer?
    private var terminated = false
    private let config: MPVConfiguration

    // MARK: 初始化

    /// 用给定配置创建 mpv 实例。
    ///
    /// 注意：`windowID` 必须在 init 前设好（mpv 在 initialize 时读取 wid 建立 VO）。
    /// 画面尺寸变化时宿主要自己更新 wid 指向的视图，或 destroy 重建。
    public init(configuration: MPVConfiguration = .headless) throws {
        self.config = configuration
        let h = mpv_create()
        guard let h else { throw MPVError.createFailed }
        handle = h
        applyConfiguration(h)
        // 默认配置（无 config 时的等价行为）：null 视频/音频输出 + idle。
        // 需要画面/声音的宿主用带 MPVConfiguration 的 init 覆盖 vo/ao/wid。
        mpv_set_option_string(h, "vo", "null")
        mpv_set_option_string(h, "ao", "null")
        mpv_set_option_string(h, "idle", "yes")
        mpv_set_option_string(h, "terminal", "no")
        mpv_set_option_string(h, "osc", "no")
        mpv_set_option_string(h, "input-default-bindings", "no")
        let rc = mpv_initialize(h)
        guard rc >= 0 else {
            mpv_terminate_destroy(h)
            handle = nil
            throw MPVError.initializeFailed(rc: rc)
        }
    }

    deinit {
        terminate()
    }

    private func applyConfiguration(_ h: OpaquePointer) {
        // 视频输出
        setOptionString(h, "vo", config.videoOutput)
        if config.videoOutput != "null" {
            setOptionString(h, "gpu-api", config.gpuAPI)
            setOptionString(h, "gpu-context", config.gpuContext)
            setOptionString(h, "hwdec", config.hardwareDecoding)
        }
        if let wid = config.windowID {
            var layerId = wid
            mpv_set_option(h, "wid", MPV_FORMAT_INT64, &layerId)
        }
        // 音频输出
        setOptionString(h, "ao", config.audioOutput)
        setOptionString(h, "audio-fallback-to-null", config.audioFallbackToNull ? "yes" : "no")
        // 缓存
        setOptionString(h, "cache", config.cacheEnabled ? "yes" : "no")
        setOptionString(h, "demuxer-max-bytes", String(config.cacheBytes))
        setOptionString(h, "demuxer-max-back-bytes", String(config.cacheBackBytes ?? config.cacheBytes / 2))
        if let dir = config.cacheDirectory {
            setOptionString(h, "cache-on-disk", config.cacheOnDisk ? "yes" : "no")
            setOptionString(h, "demuxer-cache-unlink-files", config.cacheUnlinkFiles ? "yes" : "no")
            setOptionString(h, "demuxer-cache-dir", dir)
        }
        setOptionString(h, "cache-pause-wait", String(config.cachePauseWait))
        // 字幕
        setOptionString(h, "sub-ass-override", config.subtitleOverrideStyle ? "force" : "no")
        setOptionString(h, "sub-font-size", String(config.subtitleFontSize))
        setOptionString(h, "sub-bold", config.subtitleBold ? "yes" : "no")
        setOptionString(h, "sub-border-size", String(format: "%.1f", config.subtitleOutline))
        setOptionString(h, "sub-font-provider", config.subtitleFontProvider)
        if let fontsDir = config.subtitleFontsDirectory {
            setOptionString(h, "sub-fonts-dir", fontsDir)
        }
        if let font = config.subtitleFont {
            setOptionString(h, "sub-font", font)
        }
        if !config.subtitlesEnabled {
            setOptionString(h, "sid", "no")
        } else if let sid = config.subtitleLanguage.mpvSid {
            setOptionString(h, "sid", sid)
        }
        // 音轨
        if let alang = config.audioLanguage, !alang.isEmpty {
            setOptionString(h, "alang", alang)
        }
        // 音量
        setOptionString(h, "volume", String(config.initialVolume))
        setOptionString(h, "volume-max", String(max(100, config.volumeMax)))
        // 播放行为
        setOptionString(h, "hr-seek", config.highResolutionSeek ? "yes" : "no")
        setOptionString(h, "keep-open", config.keepOpen ? "yes" : "no")
        setOptionString(h, "subs-match-os-language", config.matchOSLanguage ? "yes" : "no")
        // 日志/调试
        setOptionString(h, "terminal", config.disableTerminal ? "no" : "yes")
        setOptionString(h, "osc", config.disableOSC ? "no" : "yes")
        setOptionString(h, "input-default-bindings", config.disableInputBindings ? "no" : "yes")
        setOptionString(h, "input-media-keys", config.disableMediaKeys ? "no" : "yes")
        if let level = config.logLevel {
            setOptionString(h, "msg-level", level)
        }
        if let file = config.logFile {
            setOptionString(h, "log-file", file)
        }
        // HTTP
        if let ua = config.userAgent {
            setOptionString(h, "user-agent", ua)
        }
        if let timeout = config.networkTimeout {
            setOptionString(h, "network-timeout", String(timeout))
        }
        // 倍速（property，不是 option）
        var rate = config.playbackRate
        mpv_set_property(h, "speed", MPV_FORMAT_DOUBLE, &rate)
    }

    // MARK: 命令

    /// 加载文件/URL（replace 模式）。
    ///
    /// - Parameters:
    ///   - target: 文件路径或 URL 字符串
    ///   - headers: HTTP 请求头（如 Referer/User-Agent/Cookie）；nil 表示不带
    ///   - startAt: 起播位置（秒）；> 1 时通过 loadfile 的 start= 参数指定
    ///   - timeout: 等待 FILE_LOADED 的超时秒数
    @discardableResult
    public func loadFile(_ target: String, headers: [String: String]? = nil,
                         startAt: Double? = nil, timeout: Double = 10) -> Bool {
        guard let handle else { return false }
        if let headers, !headers.isEmpty {
            applyHTTPHeaders(headers)
        }
        var cmd = ["loadfile", target, "replace"]
        if let startAt, startAt > 1 {
            cmd.append("-1")
            cmd.append(String(format: "start=%.3f", startAt))
        }
        var cArgs: [UnsafePointer<CChar>?] = cmd.map { UnsafePointer<CChar>(strdup($0)) }
        cArgs.append(nil)
        let rc = mpv_command(handle, &cArgs)
        for pointer in cArgs where pointer != nil { free(UnsafeMutablePointer(mutating: pointer!)) }
        guard rc >= 0 else { return false }
        return waitForEvent(MPV_EVENT_FILE_LOADED, endEvent: MPV_EVENT_END_FILE, timeout: timeout)
    }

    private func setOptionString(_ name: String, _ value: String) {
        guard let handle else { return }
        name.withCString { cName in
            value.withCString { cValue in
                _ = mpv_set_option_string(handle, cName, cValue)
            }
        }
    }

    /// 应用 HTTP 头到 mpv（loadfile 前自动调用；也可手动提前设置）。
    ///
    /// 注意：User-Agent 走专用 `user-agent` option（libmpv 在 iOS 上对
    /// http-header-fields 里的 UA 会 400）；其余走 `http-header-fields`，
    /// 用换行分隔（避免逗号分隔与 cookie 值冲突）。
    public func applyHTTPHeaders(_ headers: [String: String]) {
        var fields: [String] = []
        for key in ["Referer", "User-Agent", "Cookie", "Authorization", "Origin",
                    "Accept", "Accept-Language"] {
            if let value = headers[key] ?? headers[key.lowercased()] {
                if key == "User-Agent" {
                    setOptionString("user-agent", value)
                } else {
                    fields.append("\(key): \(value)")
                }
            }
        }
        guard !fields.isEmpty else { return }
        setOptionString("http-header-fields", fields.joined(separator: "\n"))
    }

    public func play() { _ = command("play") }
    public func pause() { _ = command("cycle", "pause") }
    public func stop() { _ = command("stop") }

    /// 绝对 seek（秒）。
    public func seek(_ seconds: Double) {
        guard let handle else { return }
        var args: [UnsafePointer<CChar>?] = [
            "seek".withCString { $0 },
            String(format: "%.3f", seconds).withCString { $0 },
            "absolute".withCString { $0 },
            nil,
        ]
        _ = mpv_command_async(handle, 0, &args)
    }

    /// 相对 seek（秒，正向前进/后退）。
    public func skip(_ seconds: Double) {
        guard let handle else { return }
        var args: [UnsafePointer<CChar>?] = [
            "seek".withCString { $0 },
            String(format: "%.3f", seconds).withCString { $0 },
            "relative".withCString { $0 },
            nil,
        ]
        _ = mpv_command_async(handle, 0, &args)
    }

    @discardableResult
    public func command(_ args: String...) -> Int32 {
        guard let handle else { return -1 }
        var cArgs: [UnsafePointer<CChar>?] = args.map { $0.withCString { $0 } }
        cArgs.append(nil)
        return mpv_command(handle, &cArgs)
    }

    // MARK: 属性（类型化读取）

    public func doubleProperty(_ name: String) -> Double {
        guard let handle else { return 0 }
        var v: Double = 0
        var result: Int32 = -1
        name.withCString { cName in
            result = mpv_get_property(handle, cName, MPV_FORMAT_DOUBLE, &v)
        }
        return result >= 0 ? v : 0
    }

    public func intProperty(_ name: String) -> Int64 {
        guard let handle else { return 0 }
        var v: Int64 = 0
        var result: Int32 = -1
        name.withCString { cName in
            result = mpv_get_property(handle, cName, MPV_FORMAT_INT64, &v)
        }
        return result >= 0 ? v : 0
    }

    public func boolProperty(_ name: String) -> Bool {
        guard let handle else { return false }
        var v: Int32 = 0
        var result: Int32 = -1
        name.withCString { cName in
            result = mpv_get_property(handle, cName, MPV_FORMAT_FLAG, &v)
        }
        return result >= 0 && v != 0
    }

    public func stringProperty(_ name: String) -> String {
        guard let handle else { return "" }
        var cValue: UnsafeMutablePointer<CChar>?
        name.withCString { cName in
            cValue = mpv_get_property_string(handle, cName)
        }
        guard let cValue else { return "" }
        defer { mpv_free(UnsafeMutableRawPointer(cValue)) }
        return String(cString: cValue)
    }

    /// 设置属性（string 形式）。
    @discardableResult
    public func setStringProperty(_ name: String, _ value: String) -> Bool {
        guard let handle else { return false }
        var ok = false
        name.withCString { cName in
            value.withCString { cValue in
                ok = mpv_set_property_string(handle, cName, cValue) >= 0
            }
        }
        return ok
    }

    /// 设置数值属性。
    @discardableResult
    public func setDoubleProperty(_ name: String, _ value: Double) -> Bool {
        guard let handle else { return false }
        var v = value
        var ok = false
        name.withCString { cName in
            ok = mpv_set_property(handle, cName, MPV_FORMAT_DOUBLE, &v) >= 0
        }
        return ok
    }

    // MARK: 常用属性快捷方式

    public var duration: Double { doubleProperty("duration") }
    public var timePos: Double { doubleProperty("time-pos") }
    public var isPaused: Bool { boolProperty("pause") }
    public var volume: Int { Int(doubleProperty("volume")) }
    public var speed: Double { doubleProperty("speed") }
    public var eofReached: Bool { boolProperty("eof-reached") }
    public var pausedForCache: Bool { boolProperty("paused-for-cache") }
    public var voConfigured: Bool { boolProperty("vo-configured") }

    /// 缓存已缓冲到的位置（time-pos + demuxer-cache-time）。
    public var bufferEnd: Double {
        let cacheTime = doubleProperty("demuxer-cache-time")
        return cacheTime >= 0 ? timePos + cacheTime : 0
    }

    /// 缓存速度（字节/秒）。
    public var cacheSpeed: Double { doubleProperty("cache-speed") }

    /// 当前音轨 id（-1 = 无）。
    public var audioTrackID: Int64 { intProperty("aid") }
    /// 当前字幕轨 id（-1 = 无）。
    public var subtitleTrackID: Int64 { intProperty("sid") }

    /// 视频解码尺寸（width/height）。
    public var videoWidth: Int { Int(intProperty("width")) }
    public var videoHeight: Int { Int(intProperty("height")) }
    /// 源视频尺寸（video-params/w, video-params/h）。
    public var sourceWidth: Int { Int(intProperty("video-params/w")) }
    public var sourceHeight: Int { Int(intProperty("video-params/h")) }
    /// 视频编码。
    public var videoCodec: String { stringProperty("video-codec") }

    // MARK: 轨道

    /// 读取并解析 `track-list`，返回全部轨道。
    public func tracks() -> [MPVTrack] {
        guard let handle else { return [] }
        var node = mpv_node()
        guard mpv_get_property(handle, "track-list", MPV_FORMAT_NODE, &node) >= 0 else { return [] }
        defer { mpv_free_node_contents(&node) }
        return parseMPVTracks(node)
    }

    /// 音轨列表。
    public func audioTracks() -> [MPVTrack] {
        tracks().filter { $0.type == .audio }
    }

    /// 字幕轨列表。
    public func subtitleTracks() -> [MPVTrack] {
        tracks().filter { $0.type == .sub }
    }

    /// 选择音轨（id 来自 MPVTrack.id；nil = auto）。
    public func selectAudio(id: Int64?) {
        setStringProperty("aid", id.map(String.init) ?? "auto")
    }

    /// 选择字幕轨（id 来自 MPVTrack.id；nil = auto）。
    public func selectSubtitle(id: Int64?) {
        setStringProperty("sid", id.map(String.init) ?? "auto")
    }

    /// 关闭字幕。
    public func subtitlesOff() {
        setStringProperty("sid", "no")
        setStringProperty("sub-visibility", "no")
    }

    // MARK: 事件

    /// 等待指定事件（轮询 wait_event）；返回是否等到。
    ///
    /// 注意：这会消费事件队列里的事件。如果宿主同时跑事件循环，
    /// 二者会互相抢事件——二选一。
    public func waitForEvent(_ want: mpv_event_id, endEvent: mpv_event_id, timeout: Double) -> Bool {
        guard let handle else { return false }
        var remaining = timeout
        let step: Double = 0.05
        while remaining > 0 {
            guard let e = mpv_wait_event(handle, step) else { break }
            remaining -= step
            let id = e.pointee.event_id
            if id == want { return true }
            if id == endEvent { return false }
            if id == MPV_EVENT_SHUTDOWN { return false }
        }
        return false
    }

    /// 注册属性观测（变化时在事件里收到 propertyChange）。
    public func observeProperty(_ name: String, format: mpv_format = MPV_FORMAT_DOUBLE, replyUserdata: UInt64 = 1) -> Bool {
        guard let handle else { return false }
        var ok = false
        name.withCString { cName in
            ok = mpv_observe_property(handle, replyUserdata, cName, format) >= 0
        }
        return ok
    }

    /// 请求日志消息事件（默认不推，要 request 才有）。
    public func requestLogMessages(_ level: String = "info") -> Bool {
        guard let handle else { return false }
        return level.withCString { mpv_request_log_messages(handle, $0) >= 0 }
    }

    // MARK: 生命周期

    public func terminate() {
        guard !terminated, let handle else { return }
        terminated = true
        mpv_terminate_destroy(handle)
        self.handle = nil
    }

    // MARK: 内部

    private func setOptionString(_ h: OpaquePointer, _ name: String, _ value: String) {
        name.withCString { cName in
            value.withCString { cValue in
                _ = mpv_set_option_string(h, cName, cValue)
            }
        }
    }
}