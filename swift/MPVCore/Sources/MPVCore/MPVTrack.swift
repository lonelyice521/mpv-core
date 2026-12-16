// MPVTrack — 轨道信息（从 mpv `track-list` 属性解析）
import Foundation
import mpv

// MARK: - 轨道类型

public enum MPVTrackType: String, Sendable, CaseIterable {
    case video
    case audio
    case sub
    case unknown

    public init(rawValue: String) {
        switch rawValue {
        case "video": self = .video
        case "audio": self = .audio
        case "sub": self = .sub
        default: self = .unknown
        }
    }
}

// MARK: - 轨道

/// 一条媒体轨道（音轨/字幕轨/视频轨），对应 mpv `track-list` 数组的一个元素。
///
/// `id` 是 mpv 全局轨道 id，可直接写入 `aid`/`sid` 属性做选择。
public struct MPVTrack: Identifiable, Hashable, Sendable {
    /// mpv 全局轨道 id（写入 aid/sid 用）
    public let id: Int64
    /// FFmpeg 流索引（诊断用）
    public let ffIndex: Int64
    /// 轨道类型
    public let type: MPVTrackType
    /// 轨道标题（可能为空）
    public let title: String
    /// 语言代码（mpv 风格，如 "eng"/"chi"；可能为空）
    public let language: String
    /// 编码（如 "aac"/"hdmv_pgs_subtitle"；可能为空）
    public let codec: String
    /// 当前是否选中
    public let selected: Bool
    /// 声道数（音轨；0 表示未知）
    public let channels: Int
    /// 是否为默认轨道
    public let isDefault: Bool
    /// 是否为图像字幕（PGS/DVD subtitle 等，无法文本化）
    public let isImageSubtitle: Bool

    public init(id: Int64, ffIndex: Int64, type: MPVTrackType, title: String,
                language: String, codec: String, selected: Bool, channels: Int,
                isDefault: Bool, isImageSubtitle: Bool) {
        self.id = id
        self.ffIndex = ffIndex
        self.type = type
        self.title = title
        self.language = language
        self.codec = codec
        self.selected = selected
        self.channels = channels
        self.isDefault = isDefault
        self.isImageSubtitle = isImageSubtitle
    }
}

// MARK: - track-list 解析

/// 把 mpv `track-list`（MPV_FORMAT_NODE）解析为 [MPVTrack]。
///
/// 调用方负责在解析后 `mpv_free_node_contents(&node)`。
/// 非 node 格式或结构异常时返回空数组（不抛错——轨道列表缺失不应中断播放）。
public func parseMPVTracks(_ node: mpv_node) -> [MPVTrack] {
    guard node.format == MPV_FORMAT_NODE_ARRAY, let list = node.u.list else { return [] }
    var result: [MPVTrack] = []
    let count = Int(list.pointee.num)
    result.reserveCapacity(count)
    for index in 0..<count {
        let entry = list.pointee.values[index]
        guard entry.format == MPV_FORMAT_NODE_MAP, let map = entry.u.list else { continue }
        var fields: [String: String] = [:]
        let fieldCount = Int(map.pointee.num)
        for item in 0..<fieldCount {
            guard let key = map.pointee.keys[item] else { continue }
            let value = map.pointee.values[item]
            switch value.format {
            case MPV_FORMAT_STRING:
                if let raw = value.u.string { fields[String(cString: key)] = String(cString: raw) }
            case MPV_FORMAT_INT64:
                fields[String(cString: key)] = String(value.u.int64)
            case MPV_FORMAT_FLAG:
                fields[String(cString: key)] = value.u.flag != 0 ? "yes" : "no"
            default:
                break
            }
        }
        result.append(MPVTrack(
            id: Int64(fields["id"] ?? "") ?? 0,
            ffIndex: Int64(fields["ff-index"] ?? "") ?? 0,
            type: MPVTrackType(rawValue: fields["type"] ?? ""),
            title: fields["title"] ?? "",
            language: fields["lang"] ?? "",
            codec: fields["codec"] ?? "",
            selected: (fields["selected"] ?? "no") == "yes",
            channels: Int(fields["demux-channel-count"] ?? "") ?? 0,
            isDefault: (fields["default"] ?? "no") == "yes",
            isImageSubtitle: (fields["image"] ?? "no") == "yes"
        ))
    }
    return result
}