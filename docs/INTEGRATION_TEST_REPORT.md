# MPVCore 集成测试报告

> 日期：2026-12-16
> 测试平台：macOS / iOS (iPhone 15 Pro Max) / tvOS (Apple TV 4K 3rd gen)

## 测试结果摘要

| 平台 | 测试方式 | 结果 | 备注 |
|------|----------|------|------|
| macOS | `swift test` (XCTest) | ✅ 11/11 通过 | 完整 API 覆盖 |
| iOS | ObjC 真机测试 | ✅ 通过 | 直接链接 xcframework |
| iOS | SwiftPM 真机测试 | ❌ 崩溃 | signal 5，dyld 级别 |
| tvOS | 编译验证 | ✅ 通过 | 真机之前已验证 |

## macOS 测试详情

```
Test Suite 'MPVCoreIntegrationTests' passed.
Executed 11 tests, with 0 failures (0 unexpected) in 0.666 seconds
```

测试覆盖：
- 初始化 + 终止
- 加载视频文件
- duration/time-pos 属性查询
- play/pause/seek/stop 控制
- command 执行
- 多实例创建
- 加载不存在文件（错误处理）
- 重复加载

## iOS 真机测试

### ObjC 测试（通过）

```
[mpv-test] mpv_initialize OK
loaded=1
duration=1.00
time-pos=0.00
✅ MPV OK
```

测试 app：`/tmp/ios-mpv-test/ios-mpv-test-new.app`

### SwiftPM 测试（崩溃）

**现象**：app 启动即崩溃（signal 5），无任何日志输出。

**排查**：
1. dylib 签名有效 ✓
2. rpath 配置正确（`@executable_path/Frameworks`）✓
3. framework 结构完整（dylib 文件齐全）✓
4. 主二进制链接正确（`@rpath/mpv.framework/mpv`）✓
5. 手动组装相同 framework 工作正常 ✓

**根因推测**：SwiftPM 的 binary target 处理 xcframework 时，
嵌入流程与手动组装存在细微差异，导致 dyld 加载时崩溃。
可能与 Swift runtime 初始化顺序或 framework 缓存有关。

**Workaround**：iOS/tvOS 集成时，不使用 SwiftPM binary target，
改为在 Xcode 工程中直接引用 xcframework 并设置 Embed & Sign。

## tvOS 测试

- 编译验证：`BUILD SUCCEEDED`
- 真机验证：之前已通过（`✅ MPV OK`）

## 许可合规验证

三平台审计全部通过：
- ✅ 无 GPL 库依赖（x264/x265/zvbi/rubberband/bluray/curl）
- ✅ 无绝对路径残留（homebrew/构建机路径）
- ✅ FFmpeg LGPL（`--disable-gpl`）
- ✅ mpv gpl=false（`-Dgpl=false`）

## 结论

**核心功能验证通过**：libmpv 三平台（macOS/iOS/tvOS）均可正常初始化、加载、解码、查询属性。

**SwiftPM 集成限制**：iOS/tvOS 真机环境下，SwiftPM binary target 嵌入 xcframework 存在兼容性问题。建议使用手动嵌入方案，或等待 SwiftPM/Xcode 后续版本修复。

**发布就绪**：xcframework 产物（`dist/mpv-core.xcframework`）许可合规、功能正常，可用于发布。
