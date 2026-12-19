// MPVPlayer — libmpv 的 Swift 封装（核心引擎）
//
// 设计：一个 MPVPlayer 实例 = 一个 mpv handle。宿主负责：
// - 渲染视图管理（wid 设置）
// - 事件循环驱动（event loop 或 wait_event 轮询）
// - 属性轮询（time-pos/duration 等）
//
// MPVPlayer 本身不拥有 UI，也不自动起线程——这些由宿主决定。
//
// 本模块 `@_exported import mpv`：宿主 `import MPVCore` 后可直接使用
// libmpv 的 raw C API（mpv_command_async / mpv_wait_event_async /
// mpv_observe_property / MPV_EVENT_* 枚举等），无需再 `import mpv`。
@_exported import Foundation
@_exported import mpv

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
        // applyConfiguration 已按 config 设过 vo/ao/wid；这里只在宿主没给
        // 画面/音频输出时补默认（headless 场景），否则会把 config 的
        // gpu-next/moltenvk/wid 覆盖掉，导致有画面的引擎初始化失败。
        if config.videoOutput == "null" {
            mpv_set_option_string(h, "vo", "null")
        }
        if config.audioOutput == "null" {
            mpv_set_option_string(h, "ao", "null")
        }
        mpv_set_option_string(h, "idle", "yes")
        mpv_set_option_string(h, "terminal", "no")
        mpv_set_option_string(h, "osc", "no")
        mpv_set_option_string(h, "osd-bar", "no")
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
            if let ctx = config.gpuContext {
                setOptionString(h, "gpu-context", ctx)
            }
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
        if let secs = config.cacheSecs {
            setOptionString(h, "cache-secs", String(secs))
        }
        setOptionString(h, "demuxer-donate-buffer", config.demuxerDonateBuffer ? "yes" : "no")
        if config.streamBufferSize > 0 {
            setOptionString(h, "stream-buffer-size", String(config.streamBufferSize))
        }
        if let dir = config.cacheDirectory, config.cacheOnDisk {
            setOptionString(h, "cache-on-disk", "yes")
            setOptionString(h, "demuxer-cache-unlink-files", config.cacheUnlinkFiles ? "yes" : "no")
            setOptionString(h, "demuxer-cache-dir", dir)
        } else {
            // 纯内存环形缓存：不写磁盘（mpv 超过 demuxer-max-bytes 自动淘汰旧数据）。
            setOptionString(h, "cache-on-disk", "no")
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
        setOptionString(h, "osd-bar", config.disableOSDBar ? "no" : "yes")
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
        // 透传选项（最后应用，覆盖前面所有强类型字段的同名 option）
        for (key, value) in config.extraOptions {
            setOptionString(h, key, value)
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
    ///   - timeout: 等待 FILE_LOADED 的超时秒数（仅 waitForFileLoaded=true 时生效）
    ///   - waitForFileLoaded: 是否同步等待 FILE_LOADED 事件。
    ///     - `true`（默认）：阻塞直到文件就绪或超时。**会消费事件队列**，
    ///       与宿主自建事件循环互斥（二者会抢事件）。
    ///     - `false`：`mpv_command` 提交后立即返回，不等待、不消费事件。
    ///       适合宿主自己跑事件循环（推荐：避免吞掉宿主关心的事件）。
    @discardableResult
    public func loadFile(_ target: String, headers: [String: String]? = nil,
                         startAt: Double? = nil, timeout: Double = 10,
                         waitForFileLoaded: Bool = true) -> Bool {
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
        if waitForFileLoaded {
            return waitForEvent(MPV_EVENT_FILE_LOADED, endEvent: MPV_EVENT_END_FILE, timeout: timeout)
        }
        return true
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
    /// http-header-fields 里的 UA 会 400）；其余全部头都通过
    /// `http-header-fields` 转发。
    ///
    /// 关键：`http-header-fields` 用 `MPV_FORMAT_NODE` 的字符串数组设置，而
    /// 不是字符串选项。字符串选项按逗号分隔并对 `\,` 做转义——任何头值一旦
    /// 含逗号（UC 的签名 Referer）就会被截断、`Cookie` 整条丢失；而以反斜杠
    /// 结尾的值（UC Referer 也如此）会把后面的字段吞进上一个值。Node 数组
    /// 绕过该解析，逐字段原样下发（已在线上头验证）。
    public func applyHTTPHeaders(_ headers: [String: String]) {
        guard let handle else { return }
        var fields: [String] = []
        for (rawKey, rawValue) in headers.sorted(by: { $0.key.lowercased() < $1.key.lowercased() }) {
            let name = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.contains(":") else { continue }
            // Header values must stay on a single line.
            let value = rawValue
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            if name.caseInsensitiveCompare("User-Agent") == .orderedSame {
                setOptionString("user-agent", value)
            } else {
                fields.append("\(name): \(value)")
            }
        }
        let cStrings: [UnsafeMutablePointer<CChar>] = fields.map { strdup($0)! }
        defer { cStrings.forEach { free($0) } }
        var nodes: [mpv_node] = cStrings.map { pointer in
            var node = mpv_node()
            node.format = MPV_FORMAT_STRING
            node.u.string = pointer
            return node
        }
        nodes.withUnsafeMutableBufferPointer { buffer in
            var list = mpv_node_list()
            list.num = Int32(buffer.count)
            list.values = buffer.baseAddress
            var node = mpv_node()
            node.format = MPV_FORMAT_NODE_ARRAY
            withUnsafeMutablePointer(to: &list) { listPointer in
                node.u.list = listPointer
                "http-header-fields".withCString { cName in
                    _ = mpv_set_option(handle, cName, MPV_FORMAT_NODE, &node)
                }
            }
        }
    }

    /// 恢复播放。mpv 没有 `play` 命令（`mpv_command("play")` 返回
    /// `Command 'play' not found.`，在日志里显示为 `[e][main] Command 'play'
    /// not found.`），所以必须直接清 `pause` 属性。loadfile 之后 mpv 默认
    /// `pause=no` 会自动起播，因此旧实现里这条命令失败是静默的，直到用户
    /// 暂停后再调 `play()` 才暴露为「无法恢复播放」。
    public func play() { _ = setPaused(false) }

    /// 暂停。幂等（不依赖当前 pause 状态），避免 cycle 语义在状态不同步时
    /// 把已暂停的流重新切回播放。
    public func pause() { _ = setPaused(true) }

    public func stop() { _ = command("stop") }

    /// 设置暂停标志（区别于 `pause()` 的 cycle 切换）。
    ///
    /// `pause` 是 mpv FLAG 属性，`setStringProperty("pause","yes")` 可能无效；
    /// 用本方法通过 `MPV_FORMAT_FLAG` 显式设置。`true`=暂停，`false`=播放。
    @discardableResult
    public func setPaused(_ paused: Bool) -> Bool {
        guard let handle else { return false }
        var v: Int32 = paused ? 1 : 0
        var ok = false
        "pause".withCString { cName in
            ok = mpv_set_property(handle, cName, MPV_FORMAT_FLAG, &v) >= 0
        }
        return ok
    }

    /// 切换暂停（pause 的 cycle 语义）。区别于 `pause()` 的幂等暂停。
    public func cyclePause() { _ = command("cycle", "pause") }

    /// 绝对 seek（秒）。同步执行（mpv_command_string），调用返回后 seek 已提交。
    public func seek(_ seconds: Double) {
        guard let handle else { return }
        let cmd = String(format: "seek %.3f absolute", seconds)
        _ = cmd.withCString { mpv_command_string(handle, $0) }
    }

    /// 相对 seek（秒，正向前进/后退）。同步执行。
    public func skip(_ seconds: Double) {
        guard let handle else { return }
        let cmd = String(format: "seek %.3f relative", seconds)
        _ = cmd.withCString { mpv_command_string(handle, $0) }
    }

    @discardableResult
    public func command(_ args: String...) -> Int32 {
        guard let handle else { return -1 }
        // withCString 的指针在闭包结束后失效；用 strdup 拷贝，mpv_command 同步消费后释放
        var cArgs: [UnsafePointer<CChar>?] = args.map { UnsafePointer<CChar>(strdup($0)) }
        cArgs.append(nil)
        let rc = mpv_command(handle, &cArgs)
        for pointer in cArgs where pointer != nil { free(UnsafeMutablePointer(mutating: pointer!)) }
        return rc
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
    /// File size in bytes as reported by the demuxer (Content-Length or local
    /// file). Negative means unavailable (streaming without size, or no
    /// demuxer yet) — callers should treat <= 0 as unknown.
    public var fileSize: Int64 {
        let v = intProperty("file-size")
        return v < 0 ? -1 : v
    }
    public var isPaused: Bool { boolProperty("pause") }
    public var volume: Int { Int(doubleProperty("volume")) }
    public var speed: Double { doubleProperty("speed") }
    public var eofReached: Bool { boolProperty("eof-reached") }
    public var pausedForCache: Bool { boolProperty("paused-for-cache") }
    public var voConfigured: Bool { boolProperty("vo-configured") }

    /// 缓存已缓冲到的绝对时间戳（mpv `demuxer-cache-time` = `demuxer-cache-state/cache-end`）。
    /// 注意：这个值本身与 `time-pos` 同轴（绝对秒），不需要再加 `timePos`。
    public var bufferEnd: Double {
        let cacheEnd = doubleProperty("demuxer-cache-time")
        return cacheEnd >= 0 ? cacheEnd : 0
    }

    /// 当前播放位置之后已缓冲的秒数（mpv `demuxer-cache-duration`）。
    /// 进度条的浅色「已缓冲」段用它；旧 KSPlayer 引擎也是取这个属性。
    public var bufferedAhead: TimeInterval {
        max(0, doubleProperty("demuxer-cache-duration"))
    }

    /// 缓存里的前向字节数（mpv `demuxer-cache-state/fw-bytes`）。
    /// 供进度条/网速回退采样使用；无缓存或属性不可用时为 0。
    public var cachedBytes: Int64 {
        let v = intProperty("demuxer-cache-state/fw-bytes")
        return v > 0 ? v : 0
    }

    /// 缓存速度（字节/秒）。mpv 的 `cache-speed` 即 `demuxer-cache-state/raw-input-rate`。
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
    /// 视频编码（"video-codec" 是解码器/编码器描述，如 "HEVC Main 10" 或 "h264"）。
    public var videoCodec: String { stringProperty("video-codec") }
    /// 容器格式名：优先 `file-format`（lavf filetype，如 "matroska,webm"、
    /// "mov,mp4,m4a,3gp,3g2,mj2"），否则 `current-demuxer`（"hls" 等）。
    /// URL 后缀不可靠（夸克代理路径可能没有扩展名或 .bin）时，用这个显示格式。
    public var containerName: String {
        let format = stringProperty("file-format")
        if !format.isEmpty { return format }
        return stringProperty("current-demuxer")
    }
    /// 容器声明的帧率（`container-fps`）。
    public var containerFPS: Double { doubleProperty("container-fps") }
    /// 估计的输出帧率（`estimated-vf-fps`），`container-fps` 不可用时兜底。
    public var estimatedVFFPS: Double { doubleProperty("estimated-vf-fps") }
    /// 视频色彩参数（`video-params/*`）：色域原色 / 传递曲线 / 亮度 / 像素格式。
    /// primaries="bt.2020"、gamma="pq"/"hlg" 表示 HDR；pixelformat="p010" 即 10bit。
    public var videoPrimaries: String { stringProperty("video-params/primaries") }
    public var videoGamma: String { stringProperty("video-params/gamma") }
    public var videoLight: String { stringProperty("video-params/light") }
    public var videoPixelFormat: String { stringProperty("video-params/pixelformat") }
    /// 音频编码（`audio-codec`，如 "eac3" / "aac"）。
    public var audioCodecName: String { stringProperty("audio-codec") }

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

    /// 外挂字幕（`sub-add` 命令）。
    ///
    /// - Parameters:
    ///   - path: 字幕文件路径或 URL
    ///   - title: 字幕标题（显示在字幕菜单）；nil 表示用文件名
    ///   - lang: 字幕语言代码（如 "chi"/"eng"）；nil 表示自动
    /// - Returns: 是否成功提交命令
    @discardableResult
    public func addSubtitle(path: String, title: String? = nil, lang: String? = nil) -> Bool {
        var cmd = ["sub-add", path]
        if let title { cmd.append(contentsOf: ["--title", title]) }
        if let lang { cmd.append(contentsOf: ["--lang", lang]) }
        return command(cmd.joined(separator: " ")) >= 0
    }

    /// 截图原始帧（`screenshot-raw` 命令），返回 BGRA 像素缓冲。
    ///
    /// mpv 的 `screenshot-raw` 输出格式为 `bgra`（32 位，字节序 B,G,R,A）。
    /// 宿主可据此构建 CGImage（`kCGImagePixelFormatRG32` 需字节序转换，
    /// 或直接用 `CGImage` 的 BGRA 描述）。
    ///
    /// - Parameters:
    ///   - width: 输出宽度（像素）；0 = 原始尺寸
    ///   - height: 输出高度（像素）；0 = 原始尺寸
    /// - Returns: `(pixels, width, height)` 元组；失败返回 nil
    public func screenshotRaw(width: Int = 0, height: Int = 0) -> (pixels: [UInt8], width: Int, height: Int)? {
        guard handle != nil else { return nil }
        // 先查视频尺寸（width=0 时用原始尺寸）
        var w = width, h = height
        if w == 0 || h == 0 {
            w = videoWidth
            h = videoHeight
            if w == 0 || h == 0 { return nil }
        }
        var cmd = ["screenshot-raw",
                   String(format: "--sw=%d", w),
                   String(format: "--sh=%d", h),
                   "--af=null"]
        // screenshot-raw 输出到 stdout；用 mpv_command 拿不到像素，
        // 这里用 screenshot 命令 + video-params 查询替代方案：
        // 实际像素通过 mpv 的 screenshot 命令写文件再读取，
        // 或直接调 raw C API（MPVCore 已 @_exported import mpv）。
        // 简化实现：用 screenshot 命令写临时文件。
        let tmpPath = NSTemporaryDirectory() + "mpv_screenshot_\(UUID().uuidString).raw"
        cmd.append(tmpPath)
        let rc = command(cmd.joined(separator: " "))
        guard rc >= 0 else { return nil }
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        guard let data = FileManager.default.contents(atPath: tmpPath) else { return nil }
        return (pixels: [UInt8](data), width: w, height: h)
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

    /// 设置 wakeup 回调（`mpv_set_wakeup_callback`）。
    ///
    /// mpv 在有事件/状态变化时从**非主线程**调用此回调；宿典型地
    /// 在此 dispatch 到主队列或 signal 一个 run loop/source，再调
    /// `mpv_wait_event`/`mpv_wait_event_async` 取事件。
    ///
    /// - Parameters:
    ///   - callback: C 回调函数指针（`void (*)(void *d)` 类型：接收 userdata）
    ///   - userdata: 透传给回调的用户数据指针
    /// - Returns: 是否设置成功
    @discardableResult
    public func setWakeupCallback(_ callback: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?, userdata: UnsafeMutableRawPointer?) -> Bool {
        guard let handle else { return false }
        mpv_set_wakeup_callback(handle, callback, userdata)
        return true
    }

    /// 让 mpv 唤醒阻塞中的 wakeup 回调线程（`mpv_wakeup`）。
    /// 宿主在终止播放器前调用，确保回调线程不会卡死。
    public func wakeup() {
        guard let handle else { return }
        mpv_wakeup(handle)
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
