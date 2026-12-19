import UIKit
import MPVCore

/// Minimal, dependency-free demo: pick a video (bundled sample or a remote
/// URL), render it into a CAMetalLayer with MPVCore, and drive play/pause/seek
/// from a handful of buttons. This is the smallest iOS app that shows mpv-core
/// working end-to-end — copy `MPVCoreMetalView.swift` + this file into your own
/// project and you have playback.
///
/// Integration checklist (full version in README):
///  1. Add the MPVCore Swift package (local path or remote .package(url:)).
///  2. Embed dist/mpv-core.xcframework (Embed & Sign).
///  3. postBuildScript: re-sign every Frameworks/mpv.framework/*.dylib with your
///     team cert + copy the Vulkan ICD manifest into <App>.app/vulkan/icd.d/.
final class DemoViewController: UIViewController {
    private let metalView = MPVCoreMetalView()
    private var player: MPVPlayer?
    private let statusLabel = UILabel()
    private var tickTimer: Timer?
    private var isPlaying = false

    // A small public-domain sample so the demo works with no setup. Replace with
    // your own URL, or drop a file into the bundle and pass its name below.
    private let sampleURL = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // 1. Rendering host: mpv draws into this CAMetalLayer.
        metalView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(metalView)
        NSLayoutConstraint.activate([
            metalView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            metalView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            metalView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            metalView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // 2. Status + controls overlay.
        statusLabel.textColor = .white
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.numberOfLines = 2
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: metalView.topAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: metalView.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: metalView.trailingAnchor, constant: -12),
        ])

        let controls = UIStackView(arrangedSubviews: [
            button("Play/Pause", togglePlay),
            button("Seek +10s", { [weak self] in self?.seek(10) }),
            button("Stop", { [weak self] in self?.stop() }),
        ])
        controls.distribution = .fillEqually
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            controls.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            controls.heightAnchor.constraint(equalToConstant: 44),
        ])

        // 3. Load + play once the Metal layer pointer is stable.
        metalView.whenLayerReady { [weak self] in self?.loadAndPlay() }
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        b.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        b.layer.cornerRadius = 8
        b.addAction(.init(handler: { _ in action() }), for: .touchUpInside)
        return b
    }

    private func togglePlay() {
        guard let p = player else { return }
        if p.isPaused { p.play(); isPlaying = true } else { p.pause(); isPlaying = false }
    }

    private func seek(_ delta: Double) { player?.skip(delta) }

    private func stop() {
        player?.stop()
        isPlaying = false
        statusLabel.text = "stopped"
    }

    private func loadAndPlay() {
        guard let pointer = metalView.layerPointer else { return }
        var config = MPVConfiguration.appleStandard
        config.windowID = pointer
        do {
            let p = try MPVPlayer(configuration: config)
            player = p
            try p.loadFile(sampleURL)
            p.play()
            isPlaying = true
            statusLabel.text = "loading…"
            startTicking()
            DispatchQueue.global().async {
                _ = p.waitForEvent(MPV_EVENT_FILE_LOADED, endEvent: MPV_EVENT_END_FILE, timeout: 15)
                DispatchQueue.main.async { self.statusLabel.text = "loaded · \(self.durationText())" }
            }
        } catch {
            statusLabel.text = "load failed: \(error.localizedDescription)"
        }
    }

    private func durationText() -> String {
        guard let p = player else { return "-" }
        let pos = Int(p.timePos), dur = Int(p.duration)
        return String(format: "%d:%02d / %d:%02d", pos / 60, pos % 60, dur / 60, dur % 60)
    }

    private func startTicking() {
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.statusLabel.text = self.durationText()
        }
    }

    deinit { tickTimer?.invalidate() }
}