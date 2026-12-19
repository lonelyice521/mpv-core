# MPVCore Quickstart — iOS

Minimal iOS app showing **mpv-core** playing video end-to-end: mpv draws into a
`CAMetalLayer` (via MoltenVK), with play/pause/seek controls. Copy this folder
into your own project, or read it as a working reference.

## What's here

| File | Role |
|---|---|
| `Sources/main.swift` | App entry (`UIApplicationMain` + scene config) |
| `Sources/SceneDelegate.swift` | Installs `DemoViewController` |
| `Sources/DemoViewController.swift` | The demo: Metal view + player + controls |
| `Sources/MPVCoreMetalView.swift` | `CAMetalLayer` host for mpv (copy this into your app) |
| `project.yml` | XcodeGen spec (package dep + the required post-build re-sign) |
| `Info.plist` | Scene manifest + ATS (allows the sample URL) |

## Run it

```bash
# 1. Generate the Xcode project (needs xcodegen: brew install xcodegen)
cd examples/ios-quickstart
xcodegen generate

# 2. Open in Xcode, pick your signing team, run on a device or simulator.
open MPVCoreQuickstart.xcodeproj
```

Or build from the command line:

```bash
xcodebuild -project MPVCoreQuickstart.xcodeproj -scheme MPVCoreQuickstart \
  -destination 'generic/platform=iOS' build
```

The demo loads a public Big Buck Bunny stream on launch. Swap `sampleURL` in
`DemoViewController.swift` for your own video, or drop a file into the app
bundle and pass its name.

## How it works (3 steps)

1. **Package dependency** — `project.yml` declares the local `swift/MPVCore`
   package. In your own project, add it via Xcode or as a remote `.package(url:)`
   once the repo is public.

2. **Render host** — `MPVCoreMetalView` is a `UIView` that owns a `CAMetalLayer`
   (BGRA8, opaque) and exposes `layerPointer` — the stable `Int64` pointer you
   pass to `MPVConfiguration.windowID`. Wait for `whenLayerReady` before
   creating the player; the pointer must be non-nil and stable.

3. **Play** —
   ```swift
   var config = MPVConfiguration.appleStandard
   config.windowID = metalView.layerPointer
   let player = try MPVPlayer(configuration: config)
   try player.loadFile(url)
   player.play()
   ```

## The one gotcha: re-signing the embedded dylibs

Xcode's "Embed & Sign" only signs the framework's main binary. `mpv.framework`
is a **flat framework** with ~39 dependency dylibs (`libavcodec`, `libplacebo`,
`libMoltenVK`, …) at its root. On a device, `dyld` requires **every** loaded
Mach-O to carry a valid team-certificate signature — ad-hoc or unsigned dylibs
are rejected and the app crashes on launch.

`project.yml` ships a **post-compile script** that:
- re-signs every `Frameworks/mpv.framework/*.dylib` with your team identity,
- re-signs the framework itself, and
- writes `vulkan/icd.d/MoltenVK_icd.json` into the app so the Vulkan loader
  finds the MoltenVK driver.

Set `MPV_CORE_SIGNING_IDENTITY` (or `DEVELOPMENT_TEAM`) in Xcode, or edit the
`IDENTITY=` line in `project.yml`. This is the same step as the integration-test
host in `tests/ios-scene-host`.

## Simulator note

The bundled `mpv-core.xcframework` includes simulator slices
(`ios-arm64-simulator`, `tvos-arm64-simulator`) **and** device slices. On the
iOS simulator mpv renders through the simulator's Metal, but GPU behavior can
differ from a real device — validate playback on hardware before shipping.