// MPVEvent — mpv 事件的 Swift 封装
import Foundation
import mpv

// MARK: - 事件类型（Swift 友好命名）

/// mpv 事件的 Swift 封装。宿主用 `switch event` 分发。
///
/// 除 `propertyChange` 外都是纯值类型，可安全跨线程。
/// `propertyChange` 携带的裸指针只在事件回调期间有效（见 toMPVEvent 注释），
/// 因此整个 enum 不标记 Sendable——需要跨线程时先转成值拷贝。
public enum MPVEvent {
    /// 文件加载完成（可以开始读 duration/track-list 等）
    case fileLoaded
    /// 视频输出重新配置（分辨率变化/旋转）
    case videoReconfig
    /// 播放重启（seek/track 切换后）
    case playbackRestart
    /// 文件结束
    /// - Parameter reason: end_file reason（EOF/error/stop/quit/...）
    case endFile(reason: MPVEndFileReason)
    /// 属性变化（observeProperty 注册的属性）。
    /// `data` 指向 mpv 内部内存，仅在事件回调期间有效（见 toMPVEvent 注释）。
    /// 用 `nonisolated(unsafe)` 绕过 Sendable 限制：该值只在回调线程短暂使用。
    case propertyChange(name: String, format: mpv_format, data: UnsafeMutableRawPointer?)
    /// 日志消息
    case logMessage(level: String, prefix: String, text: String)
    /// 其他/未知事件（携带原始 event_id）
    case other(id: mpv_event_id)
}

// MARK: - end_file reason

public enum MPVEndFileReason: Equatable, Sendable {
    case eof
    case stop
    case quit
    case error
    case redirect
    case unknown(raw: UInt32)

    public init(_ raw: mpv_end_file_reason) {
        switch raw.rawValue {
        case 0: self = .eof
        case 2: self = .stop
        case 3: self = .quit
        case 4: self = .error
        case 5: self = .redirect
        default: self = .unknown(raw: raw.rawValue)
        }
    }
}

// MARK: - 事件转换

/// 把原始 mpv_event 转换为 MPVEvent。
///
/// 注意：`propertyChange` 的 `data` 指向 mpv 内部内存，仅在事件回调期间有效；
/// 需要保留的值必须当场拷贝（string 用 String(cString:)、node 用 mpv_node_make_copy）。
/// 其余事件不持有 mpv 内存，可安全跨线程。
public func toMPVEvent(_ event: mpv_event) -> MPVEvent? {
    let id = event.event_id
    // NONE 是 wait_event 超时的哨兵，不是真事件
    if id == MPV_EVENT_NONE { return nil }

    switch id {
    case MPV_EVENT_FILE_LOADED:
        return .fileLoaded
    case MPV_EVENT_VIDEO_RECONFIG:
        return .videoReconfig
    case MPV_EVENT_PLAYBACK_RESTART:
        return .playbackRestart
    case MPV_EVENT_END_FILE:
        guard let data = event.data else { return .endFile(reason: .stop) }
        let end = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        return .endFile(reason: MPVEndFileReason(end.reason))
    case MPV_EVENT_PROPERTY_CHANGE:
        guard let data = event.data else { return nil }
        let prop = data.assumingMemoryBound(to: mpv_event_property.self).pointee
        guard let name = prop.name else { return nil }
        return .propertyChange(name: String(cString: name), format: prop.format, data: prop.data)
    case MPV_EVENT_LOG_MESSAGE:
        guard let data = event.data else { return nil }
        let log = data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
        let level = log.level.map { String(cString: $0) } ?? "?"
        let prefix = log.prefix.map { String(cString: $0) } ?? ""
        let text = log.text.map { String(cString: $0) } ?? ""
        return .logMessage(level: level, prefix: prefix, text: text)
    default:
        return .other(id: id)
    }
}