# iOS Scene Lifecycle 测试宿主

验证 MPVCore 通过 SwiftPM 集成到 iOS app 的完整测试工程。

## 用途

iOS 26+ 强制要求 app 采用 Scene Lifecycle，否则启动即被系统 SIGTRAP
（`UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`）。
本工程演示了正确配置 + 完整 API 测试。

## 运行

```bash
# 生成 Xcode 工程（需 xcodegen）
xcodegen generate

# 构建（真机签名）
xcodebuild build -scheme MPVCoreAPITest \
  -destination "generic/platform=iOS" \
  -derivedDataPath /tmp/build \
  CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM=<TEAM>

# 签 framework 内 dylib（Xcode 不自动签）
APP=/tmp/build/Build/Products/Debug-iphoneos/MPVCoreAPITest.app
find "$APP" -name "*.dylib" -exec codesign --force --sign "<IDENTITY>" {} \;
codesign --force --sign "<IDENTITY>" "$APP/Frameworks/mpv.framework"

# 安装 + 启动
xcrun devicectl device install app --device <UDID> "$APP"
xcrun devicectl device process launch --console --device <UDID> com.mpvcore.apitest
```

## 关键配置

Info.plist 必须含 `UIApplicationSceneManifest`；
AppDelegate 实现 `application(_:configurationForConnecting:options:)`；
SceneDelegate 创建 UIWindow。

## 测试结果

iOS 真机（iPhone 15 Pro Max, iOS 27.2.1）：7/7 通过。
