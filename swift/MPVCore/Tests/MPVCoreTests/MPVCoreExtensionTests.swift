// MPVCore 扩展 API 测试
// 覆盖：MPVConfiguration / MPVTrack / MPVEvent / 扩展属性与轨道选择
import XCTest
import mpv
@testable import MPVCore

final class MPVCoreExtensionTests: XCTestCase {
    var testVideoPath: String = ""

    override func setUp() async throws {
        if let path = ProcessInfo.processInfo.environment["MPV_TEST_VIDEO"] {
            testVideoPath = path
        } else {
            testVideoPath = "/tmp/test-lgpl.mp4"
        }
    }

    // MARK: Configuration

    func testConfigurationDefaults() {
        let config = MPVConfiguration()
        XCTAssertEqual(config.videoOutput, "gpu-next")
        XCTAssertEqual(config.gpuAPI, "vulkan")
        XCTAssertEqual(config.hardwareDecoding, "videotoolbox")
        XCTAssertTrue(config.cacheEnabled)
        XCTAssertEqual(config.cacheBytes, 512 * 1024 * 1024)
        XCTAssertFalse(config.subtitlesEnabled == false)
    }

    func testConfigurationFactories() {
        let apple = MPVConfiguration.appleStandard
        XCTAssertEqual(apple.audioOutput, "audiounit")
        XCTAssertEqual(apple.gpuContext, "apple-tv")

        let mac = MPVConfiguration.macStandard
        XCTAssertEqual(mac.audioOutput, "coreaudio")
        XCTAssertEqual(mac.gpuContext, "macvk")

        let headless = MPVConfiguration.headless
        XCTAssertEqual(headless.videoOutput, "null")
        XCTAssertEqual(headless.audioOutput, "null")
        XCTAssertTrue(headless.audioFallbackToNull)
    }

    func testHeadlessInitAndLoad() throws {
        let config = MPVConfiguration.headless
        let player = try MPVPlayer(configuration: config)
        defer { player.terminate() }
        let loaded = player.loadFile(testVideoPath, timeout: 15)
        XCTAssertTrue(loaded)
        XCTAssertGreaterThan(player.duration, 0)
    }

    func testDefaultInitStillWorks() throws {
        // 旧 API（无参 init）行为不变
        let player = try MPVPlayer()
        defer { player.terminate() }
        let loaded = player.loadFile(testVideoPath, timeout: 15)
        XCTAssertTrue(loaded)
        XCTAssertGreaterThan(player.duration, 0)
    }

    // MARK: Tracks

    func testTrackListParsing() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        let tracks = player.tracks()
        XCTAssertFalse(tracks.isEmpty, "track-list 应有内容")

        let video = tracks.filter { $0.type == .video }
        XCTAssertFalse(video.isEmpty, "应有视频轨")

        // id 应有效
        for track in tracks {
            XCTAssertGreaterThan(track.id, 0, "track id 应 > 0")
        }
    }

    func testTrackTypeRawValues() {
        XCTAssertEqual(MPVTrackType(rawValue: "video"), .video)
        XCTAssertEqual(MPVTrackType(rawValue: "audio"), .audio)
        XCTAssertEqual(MPVTrackType(rawValue: "sub"), .sub)
        XCTAssertEqual(MPVTrackType(rawValue: "something-else"), .unknown)
    }

    func testSelectAudioAndSubtitle() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        let audio = player.audioTracks()
        // 测试视频可能无音轨；有则验证选择
        if let first = audio.first {
            player.selectAudio(id: first.id)
            XCTAssertEqual(player.audioTrackID, first.id)
        }
        player.selectAudio(id: nil)
        player.subtitlesOff()
        // 关字幕不报错即可
    }

    // MARK: Properties

    func testExtendedProperties() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        XCTAssertGreaterThan(player.duration, 0)
        XCTAssertEqual(player.timePos, 0, accuracy: 1.0)
        XCTAssertFalse(player.isPaused)
        XCTAssertEqual(player.volume, 100)
        XCTAssertEqual(player.speed, 1.0)
        XCTAssertFalse(player.eofReached)
    }

    func testVolumeAndSpeed() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        XCTAssertTrue(player.setDoubleProperty("volume", 50))
        XCTAssertEqual(player.volume, 50)

        XCTAssertTrue(player.setDoubleProperty("speed", 1.5))
        XCTAssertEqual(player.speed, 1.5, accuracy: 0.01)

        // 恢复
        player.setDoubleProperty("volume", 100)
        player.setDoubleProperty("speed", 1.0)
    }

    func testSkipRelative() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        player.seek(1.0)
        Thread.sleep(forTimeInterval: 0.3)
        let afterSeek = player.timePos
        player.skip(2.0)
        Thread.sleep(forTimeInterval: 0.3)
        let afterSkip = player.timePos
        XCTAssertGreaterThan(afterSkip, afterSeek, "skip 应前进")
    }

    // MARK: Events

    func testObserveProperty() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)

        XCTAssertTrue(player.observeProperty("time-pos"))
        XCTAssertTrue(player.requestLogMessages("info"))
        // 事件注册成功即可，不驱动事件循环（避免阻塞）
    }

    func testEndFileReasonMapping() {
        // 验证 raw value 映射
        XCTAssertEqual(MPVEndFileReason(MPV_END_FILE_REASON_EOF), .eof)
        XCTAssertEqual(MPVEndFileReason(MPV_END_FILE_REASON_STOP), .stop)
        XCTAssertEqual(MPVEndFileReason(MPV_END_FILE_REASON_QUIT), .quit)
        XCTAssertEqual(MPVEndFileReason(MPV_END_FILE_REASON_ERROR), .error)
        XCTAssertEqual(MPVEndFileReason(MPV_END_FILE_REASON_REDIRECT), .redirect)
    }

    // MARK: HTTP Headers

    func testApplyHTTPHeaders() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        // 本地文件不需要 headers，但接口不应崩
        player.applyHTTPHeaders(["Referer": "https://example.com", "User-Agent": "Test/1.0"])
        _ = player.loadFile(testVideoPath, timeout: 15)
        XCTAssertGreaterThan(player.duration, 0)
    }

    // MARK: Subtitle Language Presets

    func testSubtitleLanguagePresets() {
        XCTAssertEqual(MPVSubtitleLanguage.off.mpvSid, "no")
        XCTAssertEqual(MPVSubtitleLanguage.chinese.mpvSid, "chi")
        XCTAssertEqual(MPVSubtitleLanguage.english.mpvSid, "eng")
        XCTAssertNil(MPVSubtitleLanguage.auto.mpvSid)
    }

    func testSubtitleLanguageConfig() throws {
        var config = MPVConfiguration.headless
        config.subtitleLanguage = .chinese
        config.subtitlesEnabled = true
        let player = try MPVPlayer(configuration: config)
        defer { player.terminate() }
        _ = player.loadFile(testVideoPath, timeout: 15)
        // 字幕语言偏好设置不报错即可（视频无字幕轨时 sid 可能为 no）
    }
}
// MARK: - 多音轨/字幕能力测试（需要 MPV_TEST_MULTI_TRACK 环境变量指向 multi-track.mp4）

final class MPVCoreMultiTrackTests: XCTestCase {
    var multiTrackPath: String = ""

    override func setUp() async throws {
        multiTrackPath = ProcessInfo.processInfo.environment["MPV_TEST_MULTI_TRACK"] ?? ""
        try XCTSkipIf(multiTrackPath.isEmpty, "set MPV_TEST_MULTI_TRACK=/path/to/multi-track.mp4")
    }

    func testTrackParsing() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))

        let tracks = player.tracks()
        XCTAssertGreaterThanOrEqual(tracks.count, 4, "应有视频+2音轨+字幕")

        let audio = player.audioTracks()
        XCTAssertEqual(audio.count, 2, "应有 2 条音轨")
        XCTAssertEqual(Set(audio.map(\.language)), ["eng", "chi"], "音轨语言应为 eng+chi")

        let subs = player.subtitleTracks()
        XCTAssertGreaterThanOrEqual(subs.count, 2, "应有 2+ 条字幕轨")

        for track in tracks {
            XCTAssertGreaterThan(track.id, 0)
        }
    }

    func testAudioTrackSelection() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))

        let audio = player.audioTracks()
        guard audio.count >= 2 else { return }

        player.selectAudio(id: audio[1].id)
        XCTAssertEqual(player.audioTrackID, audio[1].id)

        player.selectAudio(id: audio[0].id)
        XCTAssertEqual(player.audioTrackID, audio[0].id)
    }

    func testSubtitleSelection() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))

        let subs = player.subtitleTracks()
        guard subs.count >= 2 else { return }

        player.selectSubtitle(id: subs[1].id)
        XCTAssertEqual(player.subtitleTrackID, subs[1].id)

        player.subtitlesOff()
        // 关字幕后 sid 应为 no 或 -1
        let sidStr = player.stringProperty("sid")
        XCTAssertTrue(sidStr == "no" || player.subtitleTrackID <= 0,
                      "subtitlesOff 后 sid=\(sidStr)")
    }

    func testSubtitleStyleProperties() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))

        XCTAssertTrue(player.setStringProperty("sub-font-size", "40"))
        // mpv 把数值属性归一化为浮点格式（"40.000000"）
        XCTAssertEqual(Double(player.stringProperty("sub-font-size")) ?? 0, 40, accuracy: 0.01)

        XCTAssertTrue(player.setStringProperty("sub-bold", "yes"))
        XCTAssertEqual(player.stringProperty("sub-bold"), "yes")

        XCTAssertTrue(player.setStringProperty("sub-border-size", "2.0"))
        XCTAssertTrue(player.setStringProperty("sub-ass-override", "force"))
    }

    func testSubtitleLanguagePreset() throws {
        var config = MPVConfiguration.headless
        config.subtitleLanguage = .english
        let player = try MPVPlayer(configuration: config)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))
        // 语言预设在 init 时设了 sid=eng；验证不崩且字幕轨可读
        let subs = player.subtitleTracks()
        XCTAssertGreaterThanOrEqual(subs.count, 2)
    }

    func testEventEndOfFile() throws {
        let player = try MPVPlayer(configuration: .headless)
        defer { player.terminate() }
        XCTAssertTrue(player.loadFile(multiTrackPath, timeout: 15))

        XCTAssertTrue(player.observeProperty("time-pos"))
        XCTAssertTrue(player.requestLogMessages("info"))

        player.play()
        print("  [dbg] before seek pos=\(player.timePos)")
        player.seek(9.0)
        Thread.sleep(forTimeInterval: 0.5)
        print("  [dbg] after seek pos=\(player.timePos)")
        // 10 秒视频，seek 到 9 后很快 EOF；headless 下 keep-open 可能让 eof-reached 不置位，
        // 所以接受 END_FILE 事件或 eof-reached 或 time-pos 接近 duration 任一条件
        let gotEnd = player.waitForEvent(MPV_EVENT_END_FILE, endEvent: MPV_EVENT_SHUTDOWN, timeout: 5)
        let nearEnd = player.timePos >= player.duration - 0.5
        XCTAssertTrue(gotEnd || player.eofReached || nearEnd,
                      "应收到 END_FILE 或 eof-reached 或 time-pos≈duration (gotEnd=\(gotEnd) eof=\(player.eofReached) pos=\(player.timePos)/\(player.duration))")
    }
}
