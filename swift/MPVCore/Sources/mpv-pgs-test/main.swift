// mpv-pgs-test — PGS 图像字幕端到端验证
//
// 验证项：
//  1. PGS 字幕轨道被识别（track-list 里有 hdmv_pgs_subtitle）
//  2. 字幕轨道可选择（sid 切换不崩）
//  3. 字幕渲染不崩（headless 下 sub-visibility + 播放到 cue 时间点）
//  4. 字幕属性可查询（sub-count 等）
//
// 用法：mpv-pgs-test <video.mkv>
import MPVCore
import Foundation
import mpv

func fail(_ msg: String) -> Never {
    print("FAIL: \(msg)")
    exit(1)
}

func pass(_ msg: String) { print("PASS: \(msg)") }

guard CommandLine.arguments.count >= 2 else {
    print("usage: mpv-pgs-test <video.mkv>")
    exit(2)
}
let videoPath = CommandLine.arguments[1]

// 用 headless 配置（无窗口），但开启字幕
var config = MPVConfiguration.headless
config.subtitlesEnabled = true
config.subtitlesEnabled = true
config.logLevel = "info"

let player: MPVPlayer
do {
    player = try MPVPlayer(configuration: config)
} catch {
    fail("MPVPlayer init: \(error)")
}
defer { player.terminate() }
pass("mpv_initialize OK")

// 1. 加载
guard player.loadFile(videoPath, timeout: 15) else {
    fail("loadFile failed")
}
pass("loadFile OK duration=\(player.duration)")

// 2. 轨道列表
let allTracks = player.tracks()
let subTracks = player.subtitleTracks()
print("tracks: \(allTracks.map { "\($0.type)/\($0.codec)" }.joined(separator: ", "))")
print("subtitle tracks: \(subTracks.count)")

guard !subTracks.isEmpty else {
    fail("no subtitle tracks found")
}
pass("subtitle track found: codec=\(subTracks[0].codec) id=\(subTracks[0].id)")

// PGS 轨道必须是 hdmv_pgs_subtitle
let pgsTrack = subTracks.first { $0.codec.contains("pgs") || $0.codec.contains("hdmv") }
guard let pgs = pgsTrack else {
    fail("no PGS subtitle track (found: \(subTracks.map(\.codec)))")
}
pass("PGS track identified: id=\(pgs.id) codec=\(pgs.codec)")

// 3. 选择 PGS 轨道
player.selectSubtitle(id: pgs.id)
let currentSid = player.intProperty("sid")
guard currentSid == pgs.id else {
    fail("selectSubtitle: sid=\(currentSid) expected=\(pgs.id)")
}
pass("selectSubtitle OK sid=\(currentSid)")

// 4. 播放到第一个 cue（0.5s），验证字幕渲染不崩
player.seek(0.6)
Thread.sleep(forTimeInterval: 0.5)
let timePos = player.timePos
print("time-pos after seek: \(timePos)")

// 检查 sub-count（当前显示的字幕数）
let subCount = player.intProperty("sub-count")
print("sub-count at 0.6s: \(subCount)")

// 播放到第二个 cue（1.5s，text 模式）
player.seek(1.6)
Thread.sleep(forTimeInterval: 0.5)
let subCount2 = player.intProperty("sub-count")
print("sub-count at 1.6s: \(subCount2)")

// 5. 字幕轨道切换不崩
player.subtitlesOff()
let sidOff = player.intProperty("sid")
print("sid after off: \(sidOff)")
player.selectSubtitle(id: pgs.id)
let sidBack = player.intProperty("sid")
guard sidBack == pgs.id else {
    fail("re-select subtitle failed sid=\(sidBack)")
}
pass("subtitle off/re-select OK")

// 6. 播放到结束，验证不崩
player.seek(2.6)
Thread.sleep(forTimeInterval: 0.8)
let eof = player.eofReached
print("eof-reached: \(eof)")

// 7. 清理
player.stop()
pass(" PGS SUBTITLE TEST COMPLETE")
print("all checks passed")
exit(0)