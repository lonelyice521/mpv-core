import Metal
import QuartzCore
import UIKit

/// CAMetalLayer-backed rendering host for the MPVCore engine on iOS.
///
/// Mirrors vidplay's `MPVCoreMetalView` (tvOS) minus the tvOS-26 HDR headroom
/// path, which is tvOS-only. mpv gpu-next + MoltenVK renders into this
/// CAMetalLayer; its pointer is handed to libmpv through
/// `MPVConfiguration.windowID`.
///
/// NOTE: must hand mpv the *metalLayer* pointer, not self.layer (a plain
/// CALayer). mpv's apple-tv context casts wid to CAMetalLayer* and calls
/// drawableSize on it — passing self.layer crashes with
/// "-[CALayer drawableSize]: unrecognized selector".
@MainActor
final class MPVCoreMetalView: UIView {
    /// True once the CAMetalLayer exists and its pointer is stable.
    private(set) var isLayerReady = false

    /// Stable pointer to the CAMetalLayer, for `MPVConfiguration.windowID`.
    var layerPointer: Int64? {
        guard let metalLayer else { return nil }
        return Int64(bitPattern: UInt64(UInt(bitPattern:
            Unmanaged.passUnretained(metalLayer).toOpaque())))
    }

    private var metalLayer: CAMetalLayer?
    private var readyCallbacks: [() -> Void] = []

    /// Run `body` once the CAMetalLayer pointer is stable (immediately if it
    /// already is). mpv needs a non-nil, stable `windowID`, so callers should
    /// load the player from here rather than from `viewDidLoad`.
    func whenLayerReady(_ body: @escaping () -> Void) {
        if isLayerReady { body(); return }
        readyCallbacks.append(body)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        isUserInteractionEnabled = false
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        ensureMetalLayer()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ensureMetalLayer()
        metalLayer?.frame = bounds
        syncDrawableSize()
    }

    private func ensureMetalLayer() {
        guard metalLayer == nil else { return }
        guard let device = MTLCreateSystemDefaultDevice() else {
            NSLog("[MPVCoreView] MTLCreateSystemDefaultDevice failed")
            return
        }
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
        // bounds may be empty before the first layout pass; use the screen
        // size so the very first swapchain is not stuck at a tiny size.
        let screenSize = UIScreen.main.bounds.size
        let fallback = screenSize.width > 0 && screenSize.height > 0
            ? screenSize : CGSize(width: 1920, height: 1080)
        let size = bounds.isEmpty
            ? CGRect(origin: .zero, size: fallback) : bounds
        layer.frame = size
        layer.contentsGravity = .resize
        let scale = bounds.isEmpty ? UIScreen.main.scale : contentScaleFactor
        layer.drawableSize = CGSize(width: size.width * scale,
                                    height: size.height * scale)
        self.layer.addSublayer(layer)
        metalLayer = layer
        isLayerReady = true
        let pending = readyCallbacks
        readyCallbacks.removeAll()
        pending.forEach { $0() }
        NSLog("[MPVCoreView] CAMetalLayer ready pointer=%lld drawable=%.0fx%.0f",
              layerPointer ?? -1, layer.drawableSize.width, layer.drawableSize.height)
    }

    func syncDrawableSize() {
        guard let layer = metalLayer else { return }
        let scale = contentScaleFactor
        layer.drawableSize = CGSize(width: bounds.width * scale,
                                    height: bounds.height * scale)
    }
}