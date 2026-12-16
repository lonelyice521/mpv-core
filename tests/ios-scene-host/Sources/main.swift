import UIKit
import MPVCore

class TestViewController: UIViewController {
    let textView = UITextView()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.isEditable = false
        textView.textColor = .white
        view.addSubview(textView)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.runTests()
        }
    }
    
    func log(_ msg: String) {
        textView.text += msg + "\n"
        print(msg)
    }
    
    func runTests() {
        log("=== MPVCore iOS API Test (scene lifecycle) ===")
        
        let testVideoPath = Bundle.main.path(forResource: "test-lgpl", ofType: "mp4") ?? "/tmp/test-lgpl.mp4"
        log("video: \(testVideoPath)")
        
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
        
        log("")
        log("passed=\(passed) failed=\(failed)")
        log(failed == 0 ? "✅ ALL PASSED" : "❌ SOME FAILED")
        
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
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
