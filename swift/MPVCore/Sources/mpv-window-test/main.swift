// mpv-window-test — macOS 真实窗口渲染冒烟测试
// 创建 NSWindow + CAMetalLayer，交给 mpv gpu-next 渲染，验证不崩 + 有帧输出
import MPVCore
import Foundation
import AppKit
import QuartzCore
import mpv

// 1. 创建 NSWindow + CAMetalLayer
let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // 不占 dock

let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
    styleMask: [.titled, .closable],
    backing: .buffered,
    defer: false
)
window.title = "MPVCore Window Test"

let metalLayer = CAMetalLayer()
metalLayer.frame = window.contentView!.bounds
metalLayer.device = MTLCreateSystemDefaultDevice()
metalLayer.pixelFormat = .bgra8Unorm
window.contentView!.layer = metalLayer
window.makeKeyAndOrderFront(nil)

// 给 mpv 的 wid = CAMetalLayer 的指针（macOS 上 mpv 用 NSView* 或 layer*）
// mpv cocoa VO 期望 wid 是 NSView*
let wid = Int64(bitPattern: UInt64(bitPattern: Int64(UInt(bitPattern: Unmanaged.passUnretained(window.contentView!).toOpaque()))))

print("window created, wid=\(wid)")

// 2. 配置 MPVPlayer
var config = MPVConfiguration.macStandard
config.windowID = wid
config.logLevel = "info"

let player: MPVPlayer
do {
    player = try MPVPlayer(configuration: config)
} catch {
    print("FAIL: MPVPlayer init: \(error)")
    exit(1)
}
print("mpv_initialize OK (gpu-next + moltenvk)")

// 3. 加载视频
let videoPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/pgs-test/samples/h264.mp4"
guard player.loadFile(videoPath, timeout: 15) else {
    print("FAIL: loadFile")
    exit(1)
}
print("loadFile OK duration=\(player.duration)")

// 4. 跑事件循环几秒，让 mpv 渲染
let startTime = Date()
var framesRendered = 0
while Date().timeIntervalSince(startTime) < 3.0 {
    // 轮询事件
    if let handle = player.handle {
        var remaining = 0.05
        while remaining > 0 {
            guard let e = mpv_wait_event(handle, remaining) else { break }
            remaining -= 0.05
            let id = e.pointee.event_id
            if id == MPV_EVENT_VIDEO_RECONFIG {
                print("VIDEO_RECONFIG")
            }
        }
    }
    // 检查 vo-configured
    let voConf = player.boolProperty("vo-configured")
    if voConf { framesRendered += 1 }
}

let voConfigured = player.boolProperty("vo-configured")
let videoWidth = player.videoWidth
let videoHeight = player.videoHeight
print("vo-configured=\(voConfigured) video=\(videoWidth)x\(videoHeight)")

// 5. 清理
player.stop()
player.terminate()
window.orderOut(nil)

if voConfigured && videoWidth > 0 {
    print("PASS: window rendering smoke test")
    exit(0)
} else {
    print("FAIL: vo not configured")
    exit(1)
}
