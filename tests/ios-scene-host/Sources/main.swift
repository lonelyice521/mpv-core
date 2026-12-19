import UIKit
import MPVCore

/// iOS MPVCore integration test host.
///
/// Two suites:
/// 1. Headless API tests — init/terminate, loadFile, duration, time-pos,
///    play/pause/seek/stop, error handling, multiple instances. No window.
/// 2. Render tests — create a CAMetalLayer, hand its pointer to mpv via
///    `MPVConfiguration.windowID`, load a video, and assert the VO actually
///    comes up (`vo-configured`) and the playhead advances. This is the
///    "does MPVCore render on iOS" question, mirroring the tvOS integration.
class TestViewController: UIViewController {
    let textView = UITextView()
    let metalView = MPVCoreMetalView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.isEditable = false
        textView.textColor = .white
        view.addSubview(textView)
        // The render view lives in the view tree so UIKit lays it out and the
        // CAMetalLayer gets a real size. It sits behind the log text.
        metalView.frame = view.bounds
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(metalView, at: 0)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.runHeadlessTests()
        }
    }

    func log(_ msg: String) {
        textView.text += msg + "\n"
        print(msg)
    }

    var testVideoPath: String {
        Bundle.main.path(forResource: "test-lgpl", ofType: "mp4") ?? "/tmp/test-lgpl.mp4"
    }

    // MARK: - Suite 1: headless API

    func runHeadlessTests() {
        log("=== MPVCore iOS API Test ===")
        log("--- Suite 1: headless ---")

        var passed = 0
        var failed = 0

        func test(_ name: String, _ block: () throws -> Bool) {
            do {
                if try block() { passed += 1; log("✅ \(name)") }
                else { failed += 1; log("❌ \(name)") }
            } catch {
                failed += 1
                log("❌ \(name): \(error)")
            }
        }

        test("init+terminate") {
            let p = try MPVPlayer()
            p.terminate()
            return true
        }
        test("loadFile") {
            let p = try MPVPlayer()
            let ok = p.loadFile(testVideoPath, timeout: 15)
            p.terminate()
            return ok
        }
        test("duration > 0") {
            let p = try MPVPlayer()
            _ = p.loadFile(testVideoPath, timeout: 15)
            let d = p.duration
            p.terminate()
            return d > 0
        }
        test("time-pos >= 0") {
            let p = try MPVPlayer()
            _ = p.loadFile(testVideoPath, timeout: 15)
            let t = p.timePos
            p.terminate()
            return t >= 0
        }
        test("play/pause/seek/stop") {
            let p = try MPVPlayer()
            _ = p.loadFile(testVideoPath, timeout: 15)
            p.play()
            p.pause()
            p.seek(0.5)
            p.stop()
            p.terminate()
            return true
        }
        test("loadFile nonexistent returns false") {
            let p = try MPVPlayer()
            let ok = p.loadFile("/nonexistent.mp4", timeout: 2)
            p.terminate()
            return !ok
        }
        test("multiple instances") {
            var players: [MPVPlayer] = []
            for _ in 0..<3 { players.append(try MPVPlayer()) }
            for p in players { p.terminate() }
            return true
        }

        log("--- Suite 1: passed=\(passed) failed=\(failed) ---")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.runRenderTests()
        }
    }

    // MARK: - Suite 2: real render (CAMetalLayer + windowID)

    func runRenderTests() {
        log("--- Suite 2: render (CAMetalLayer) ---")

        var passed = 0
        var failed = 0

        func test(_ name: String, _ block: () throws -> Bool) {
            do {
                if try block() { passed += 1; log("✅ \(name)") }
                else { failed += 1; log("❌ \(name)") }
            } catch {
                failed += 1
                log("❌ \(name): \(error)")
            }
        }

        // Wait until the metal layer is laid out and its pointer is stable.
        guard metalView.isLayerReady, let pointer = metalView.layerPointer else {
            log("❌ render: metal layer not ready")
            log("=== render suite skipped (layer not ready) ===")
            return
        }
        log("metal layer pointer=\(pointer) drawable=\(metalView.bounds)")

        // mpv log path so we can diagnose loadFile failures from the device.
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let mpvLog = docDir.appendingPathComponent("mpv.log").path

        test("render: VO comes up (vo-configured)") {
            var config = MPVConfiguration.appleStandard
            config.windowID = pointer
            config.logLevel = "info"
            config.logFile = mpvLog
            let p = try MPVPlayer(configuration: config)
            defer { p.terminate() }
            let loaded = p.loadFile(testVideoPath, timeout: 15)
            log("  render: loaded=\(loaded) vo-configured=\(p.boolProperty("vo-configured")) path=\(testVideoPath)")
            guard loaded else { return false }
            // Give the VO a moment to configure after loadfile.
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if p.boolProperty("vo-configured") { return true }
                Thread.sleep(forTimeInterval: 0.1)
            }
            return p.boolProperty("vo-configured")
        }

        test("render: playhead advances") {
            var config = MPVConfiguration.appleStandard
            config.windowID = pointer
            let p = try MPVPlayer(configuration: config)
            defer { p.terminate() }
            guard p.loadFile(testVideoPath, timeout: 15) else { return false }
            p.play()
            let t0 = p.timePos
            Thread.sleep(forTimeInterval: 1.5)
            let t1 = p.timePos
            log("  render: time-pos \(t0) -> \(t1)")
            return t1 > t0
        }

        log("--- Suite 2: passed=\(passed) failed=\(failed) ---")

        try? (textView.text).write(to: docDir.appendingPathComponent("mpv-test-result.txt"), atomically: true, encoding: .utf8)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            exit(0)
        }
    }
}

class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))