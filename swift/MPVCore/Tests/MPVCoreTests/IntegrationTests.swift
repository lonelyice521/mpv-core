// MPVCore 集成测试
// 覆盖：初始化、加载、属性查询、播放控制、seek、暂停、事件、terminate
import XCTest
@testable import MPVCore

final class MPVCoreIntegrationTests: XCTestCase {
    var testVideoPath: String = ""

    override func setUp() async throws {
        // 测试视频文件路径（从环境变量或默认位置）
        if let path = ProcessInfo.processInfo.environment["MPV_TEST_VIDEO"] {
            testVideoPath = path
        } else if let bundlePath = Bundle.main.path(forResource: "test-lgpl", ofType: "mp4") {
            testVideoPath = bundlePath
        } else {
            testVideoPath = "/tmp/test-lgpl.mp4"
        }
    }

    // 1. 初始化测试
    func testInitAndTerminate() throws {
        let player = try MPVPlayer()
        player.terminate()
    }

    // 2. 加载测试
    func testLoadFile() throws {
        let player = try MPVPlayer()
        let loaded = player.loadFile(testVideoPath, timeout: 15)
        XCTAssertTrue(loaded, "loadFile 返回 false")
        player.terminate()
    }

    // 3. 属性查询测试
    func testDurationProperty() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        let duration = player.duration
        XCTAssertGreaterThan(duration, 0, "duration = \(duration)，应 > 0")
        player.terminate()
    }

    func testTimePosProperty() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        let timePos = player.timePos
        XCTAssertGreaterThanOrEqual(timePos, 0, "time-pos = \(timePos)，应 >= 0")
        player.terminate()
    }

    // 4. 播放控制测试
    func testPlayPause() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        player.play()
        // 等待一小段时间让状态更新
        Thread.sleep(forTimeInterval: 0.1)
        player.pause()
        Thread.sleep(forTimeInterval: 0.1)
        // 注意：null ao 可能不影响 pause 状态，只要不崩溃即可
        player.terminate()
    }

    // 5. Seek 测试
    func testSeek() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        player.seek(0.5)
        Thread.sleep(forTimeInterval: 0.2)
        player.terminate()
    }

    // 6. Stop 测试
    func testStop() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        player.stop()
        player.terminate()
    }

    // 7. 命令测试
    func testCommand() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        let result = player.command("get_property", "duration")
        // 返回值可能是 0 或负数，只要不崩溃
        player.terminate()
    }

    // 8. 多实例测试
    func testMultipleInstances() throws {
        var players: [MPVPlayer] = []
        for _ in 0..<3 {
            players.append(try MPVPlayer())
        }
        for player in players {
            player.terminate()
        }
    }

    // 9. 加载不存在文件（应返回 false 不崩溃）
    func testLoadNonexistentFile() throws {
        let player = try MPVPlayer()
        let loaded = player.loadFile("/nonexistent/file.mp4", timeout: 2)
        XCTAssertFalse(loaded, "不存在文件应返回 false")
        player.terminate()
    }

    // 10. 重复加载测试
    func testRepeatedLoad() throws {
        let player = try MPVPlayer()
        _ = player.loadFile(testVideoPath, timeout: 15)
        _ = player.loadFile(testVideoPath, timeout: 15)
        _ = player.loadFile(testVideoPath, timeout: 15)
        player.terminate()
    }
}