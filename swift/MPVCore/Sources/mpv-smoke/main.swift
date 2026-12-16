import MPVCore
import Foundation

let player = try MPVPlayer()
print("mpv_initialize OK")
let ok = player.loadFile("/tmp/test-lgpl.mp4")
print("loaded=\(ok ? 1 : 0) duration=\(player.duration) \(ok && player.duration > 0 ? "OK" : "FAIL")")
exit(ok && player.duration > 0 ? 0 : 1)
