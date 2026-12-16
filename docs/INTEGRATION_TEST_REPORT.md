# MPVCore 集成测试报告

> 日期：2026-12-16（修订：根因更正）
> 测试平台：macOS / iOS (iPhone 15 Pro Max, iOS 27.2.1) / tvOS (Apple TV 4K 3rd gen, tvOS 27.2.1)

## 测试结果摘要

| 平台 | 测试方式 | 结果 |
|------|----------|------|
| macOS | `swift test`（XCTest，11 用例） | ✅ 11/11 通过 |
| iOS | SwiftPM 包真机（scene lifecycle） | ✅ 7/7 通过 |
| iOS | ObjC 真机（直接链接） | ✅ 通过 |
| tvOS | 编译验证 + 之前真机验证 | ✅ 通过 |

## macOS 测试详情

```
Test Suite 'MPVCoreIntegrationTests' passed.
Executed 11 tests, with 0 failures (0 unexpected) in 0.666 seconds
```

覆盖：初始化/终止、加载文件、duration/time-pos、play/pause、seek、stop、command、多实例、加载不存在文件（返回 false）、重复加载。

## iOS 真机测试（SwiftPM 集成，7/7 通过）

```
✅ init+terminate
✅ loadFile
✅ duration > 0
✅ time-pos >= 0
✅ play/pause/seek/stop
✅ loadFile nonexistent returns false
✅ multiple instances
passed=7 failed=0  ✅ ALL PASSED
```

## ⚠️ 重要发现：iOS 26+ Scene Lifecycle 强制要求

**现象**：早期测试中，通过 SwiftPM 引入 MPVCore 的 iOS app 启动即崩（SIGTRAP / signal 5），
曾误判为 SwiftPM binary target 嵌入 xcframework 的兼容性问题。

**根因（经 crash log 确认）**：iOS 26+ 对未采用 Scene Lifecycle 的 app 强制执行
`UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`，直接 SIGTRAP。
崩溃栈：

```
0 UIKitCore  ___UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption_block_invoke
3 UIKitCore  -[UIApplication workspace:didCreateScene:withTransitionContext:completion:]
23 UIKitCore UIApplicationMain
24 MPVCoreAPITest main
```

**与 SwiftPM / xcframework / 签名均无关**——纯 UIKit 的 Swift app 同样会触发
（触发时机与 scene 创建路径有关，故部分 app 表现不稳定）。

**修复**：Info.plist 加 `UIApplicationSceneManifest` + AppDelegate 实现
`application(_:configurationForConnecting:options:)` 返回 `UISceneConfiguration`，
并配 `SceneDelegate`。加上后 SwiftPM 集成完全正常。

**对集成方的要求**：宿主 app 必须采用 Scene Lifecycle（iOS 26+ 强制），
MPVCore 本身无此要求，但宿主工程需正确配置。

## tvOS 测试

- 编译验证：`BUILD SUCCEEDED`
- 真机验证：`loaded=1 duration=1.00 ✅ MPV OK`（tvos-mpv-test.app）

## 许可合规验证

三平台审计全部通过：
- ✅ 无 GPL 库依赖（x264/x265/zvbi/rubberband/bluray/curl）
- ✅ 无绝对路径残留
- ✅ FFmpeg LGPL（`--disable-gpl`）
- ✅ mpv gpl=false（`-Dgpl=false`）

## 结论

**三平台全部验证通过**，SwiftPM 集成在正确配置 Scene Lifecycle 后完全可用。
xcframework 产物（`dist/mpv-core.xcframework`）许可合规、功能正常，可用于发布。

**集成注意**：宿主 app（iOS 26+）必须采用 Scene Lifecycle，否则启动即被系统 SIGTRAP。
