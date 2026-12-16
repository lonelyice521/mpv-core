// MPVCore — libmpv 的 Swift 封装
// 提供 create/load/play/pause/seek/property 观测 的 Swiftic API
import Foundation
import mpv

// MARK: - 错误

public enum MPVError: Error {
    case createFailed
    case initializeFailed
}

// MARK: - 播放器

public final class MPVPlayer {
    private var handle: OpaquePointer?
    private var terminated = false

    public init() throws {
        let h = mpv_create()
        guard let h else { throw MPVError.createFailed }
        handle = h
        // 默认配置：null 视频/音频输出 + 不 idle 退出（纯解码/属性查询场景）；
        // 需要画面/声音的宿主应自行覆盖 vo/ao。
        mpv_set_option_string(handle, "vo", "null")
        mpv_set_option_string(handle, "ao", "null")
        mpv_set_option_string(handle, "idle", "yes")
        mpv_set_option_string(handle, "terminal", "no")
        mpv_set_option_string(handle, "osc", "no")
        mpv_set_option_string(handle, "input-default-bindings", "no")
        guard mpv_initialize(handle) >= 0 else {
            mpv_terminate_destroy(handle)
            handle = nil
            throw MPVError.initializeFailed
        }
    }

    deinit {
        terminate()
    }

    // MARK: 命令

    /// 加载文件（replace 模式），同步等待 FILE_LOADED 或超时
    @discardableResult
    public func loadFile(_ path: String, timeout: Double = 10) -> Bool {
        guard let handle else { return false }
        // 用命令字符串形式（mpv_command_string 同步解析，无指针生命周期问题）
        let cmd = "loadfile \(path) replace"
        let submitted = cmd.withCString { mpv_command_string(handle, $0) } >= 0
        guard submitted else { return false }
        return waitForEvent(MPV_EVENT_FILE_LOADED, endEvent: MPV_EVENT_END_FILE, timeout: timeout)
    }

    public func play() { _ = command("play") }
    public func pause() { _ = command("cycle", "pause") }
    public func stop() { _ = command("stop") }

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

    @discardableResult
    public func command(_ args: String...) -> Int32 {
        guard let handle else { return -1 }
        var cArgs: [UnsafePointer<CChar>?] = args.map { $0.withCString { $0 } }
        cArgs.append(nil)
        return mpv_command(handle, &cArgs)
    }

    // MARK: 属性

    public func doubleProperty(_ name: String) -> Double {
        guard let handle else { return 0 }
        var v: Double = 0
        var result: Int32 = -1
        name.withCString { cName in
            result = mpv_get_property(handle, cName, MPV_FORMAT_DOUBLE, &v)
        }
        return result >= 0 ? v : 0
    }

    public var duration: Double { doubleProperty("duration") }
    public var timePos: Double { doubleProperty("time-pos") }
    public var isPaused: Bool { doubleProperty("pause") > 0 }

    // MARK: 事件

    /// 等待指定事件（轮询 wait_event）；返回是否等到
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

    /// 观测属性变化（回调在 wait_event 循环里触发）
    public func observeProperty(_ name: String, format: mpv_format = MPV_FORMAT_DOUBLE, replyUserdata: UInt64 = 1) -> Bool {
        guard let handle else { return false }
        var ok = false
        name.withCString { cName in
            ok = mpv_observe_property(handle, replyUserdata, cName, format) >= 0
        }
        return ok
    }

    public func terminate() {
        guard !terminated, let handle else { return }
        terminated = true
        mpv_terminate_destroy(handle)
        self.handle = nil
    }
}