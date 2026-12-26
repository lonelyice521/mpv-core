# mpv-core 组件升级与接入标准流程

> 把 mpv-core 当成一个**标准化组件**：升级内部组件（mpv/FFmpeg/…）或对外接线，都按本文流程走。
> 产物：`dist/mpv-core.xcframework`（5 slice）+ `swift/MPVCore`（Swift 封装包）。
> 当前版本基线见 [`docs/SBOM.md`](SBOM.md)。

---

## 0. 组件构成与版本基线

mpv-core 不是单一库，而是 **mpv + 一整套音视频/图形依赖** 的自包含闭包。全部源码自建
（`deps/` 与 `build/` 都在 `.gitignore`，不入库），版本由 `docs/SBOM.md` 锁定。

| 层 | 组件 | 当前版本 | 许可 | 作用 |
|----|------|---------|------|------|
| 内核 | mpv (libmpv) | 0.42 系（含 4 个 Apple 定制 commit） | LGPL-2.1+ | 播放内核 + gpu-next |
| 编解码 | FFmpeg | 9.1（libavcodec 63.31.100） | LGPL-2.1+ | 音视频编解码 |
| 渲染 | libplacebo | v7.419 | LGPL-2.1+ | GPU 色调映射 / HDR |
| GPU | MoltenVK | 1.4.3 | Apache-2.0 | Vulkan→Metal |
| GPU | Vulkan-Loader / Headers / SPIRV-Tools / glslang / shaderc | 见 SBOM | Apache/MIT | Vulkan 链 |
| 字幕 | libass / libdovi | 0.17.5 / 3.4.0 | ISC / MIT | ASS 字幕 / Dolby Vision |
| 字体 | freetype / harfbuzz / fontconfig / fribidi / libunibreak | 见 SBOM | FTL/MIT/Zlib | 文本 |
| 解码 | dav1d / opus / lcms2 / zlib | 见 SBOM | BSD/Zlib/MIT | AV1 / 音频 / 色彩 / 压缩 |

**许可红线**：FFmpeg + libmpv 必须 LGPL（`--disable-gpl --disable-version3 --disable-nonfree
--disable-libzvbi` / `-Dgpl=false -Dlibmpv=true`）。任何升级不得引入 GPL/version3/nonfree 组件。

---

## 1. 目录与产物布局

```
mpv-core/
├── deps/            # 许可敏感组件源码（mpv/FFmpeg/libdovi，gitignore，含定制 commit）
├── build/
│   ├── src-ios-arm64/       # 全部依赖源码树（交叉构建复用）
│   ├── prefix/              # macOS host 产物
│   ├── prefix-ios-arm64/    # iOS 真机产物 + cross.txt
│   ├── prefix-ios-sim-arm64/
│   ├── prefix-tvos-arm64/
│ └── prefix-tvos-sim-arm64/
├── scripts/         # 构建脚本（见 §2）
├── swift/MPVCore/   # Swift 封装包（Package.swift + Sources）
├── dist/
│   ├── mpv-core.xcframework/      # 最终产物（5 slice）
│   └── mpv-core.xcframework.zip   # 发布资产
├── docs/SBOM.md     # 版本 + 许可权威清单
└── examples/ios-quickstart/       # 接入示例
```

每个 `prefix-<platform>/` 是自包含的：`lib/`（dylib + pkgconfig）、`include/`、`cross.txt`
（meson 交叉配置）。**升级某个组件 = 重建对应 prefix，再重打 xcframework。**

---

## 2. 构建脚本速查（升级时按需用哪个）

| 脚本 | 作用 | 何时用 |
|------|------|--------|
| `gen-cross.sh <ios\|ios-sim\|tvos\|tvos-sim> arm64` | 生成 `prefix-*/cross.txt` 交叉配置 | 新平台/换 SDK 后，重建 prefix 前 |
| `build-deps.sh` | macOS host 全依赖（→ `build/prefix`） | 升 macOS 侧组件 |
| `build-deps-cross.sh <mode>` | iOS/tvOS 交叉全依赖（字体/解码链） | 升 libass/freetype/harfbuzz/dav1d/opus 等 |
| `build-deps-vulkan.sh` | Vulkan 链（Headers/SPIRV-Tools/glslang/shaderc/Loader） | 升 Vulkan 组件 |
| `build-deps-libdovi.sh` | libdovi（Dolby Vision RPU） | 升 libdovi |
| `build-ffmpeg-cross.sh` | FFmpeg LGPL 交叉构建 | 升 FFmpeg |
| `build-mpv-cross.sh` | libmpv 交叉构建 | 升 mpv |
| `build-libplacebo.sh` / `build-moltenvk.sh` | 渲染层交叉构建 | 升 libplacebo / MoltenVK |
| `build-xcframework.sh [macos\|ios\|tvos\|all]` | 把各 prefix 组装成 5-slice xcframework | **每次组件升级后最后一步** |
| `gen-sbom.sh [xcframework]` | 重新生成 SBOM 版本/许可清单 | 升级后更新 `docs/SBOM.md` |

> 所有 `build-*` 脚本**可重跑、幂等**：每个依赖独立构建目录，失败只重跑那一个。
> 构建顺序即依赖顺序，脚本内部已编排好。

---

## 3. 升级一个内部组件（标准 6 步）

以「升级 FFmpeg 到新版」为例，换成任意组件同理：

### ① 更新源码
```bash
cd deps/FFmpeg            # 或 build/src-ios-arm64/<组件>
git fetch origin
git checkout <新版本tag或commit>
# 若有定制 patch（如 mpv 的 apple-tv commit），rebase 回去：
#   git rebase --onto <新版本> <旧基线> <定制分支>
```
**⚠️ mpv/FFmpeg/libdovi 有本地定制 commit**（见 §5），升级 mpv 前先从 fork 的 `apple-tv` 分支 rebase 或用 `docs/mpv-patches/` 兜底。

### ② 重建该组件的 prefix
```bash
# FFmpeg（iOS/tvOS 交叉）：
./scripts/build-ffmpeg-cross.sh          # 默认全平台
# 或单平台：先 ./scripts/gen-cross.sh ios arm64，再对应 build 脚本
# 验证产物：
ls build/prefix-ios-arm64/lib/libavcodec*.dylib
otool -L build/prefix-ios-arm64/lib/libavcodec.63.dylib | head
```

### ③ 重建依赖它的上层（若 ABI 变了）
FFmpeg 升级 → libmpv/libplacebo 可能要重编（链了 FFmpeg 头）：
```bash
./scripts/build-mpv-cross.sh
./scripts/build-libplacebo.sh
```

### ④ 重打 xcframework
```bash
./scripts/build-xcframework.sh all       # 5 slice 全打
# 或只打了某平台：./scripts/build-xcframework.sh ios
```
产物落 `dist/mpv-core.xcframework`。脚本会自动：主二进制改名 mpv、依赖 dylib 内嵌、
`@loader_path` 归一、Vulkan ICD manifest 注入。

### ⑤ 验证
```bash
# a. 结构完整（5 slice）
ls dist/mpv-core.xcframework/
# b. min OS 正确（App Store 90208 防线）
vtool -show-build dist/mpv-core.xcframework/ios-arm64/mpv.framework/libvulkan.1.4.371.dylib | grep minos
# c. 真机/模拟器跑一遍集成测试（见 §4.3）
```

### ⑥ 更新 SBOM + 发版
```bash
./scripts/gen-sbom.sh                    # 刷新 docs/SBOM.md 版本表
git add docs/SBOM.md dist/ swift/
git commit -m "build: bump <组件> to <版本>"
git tag v0.1.x && git push && git push --tags
# 重打 zip + 上传 Release（见 §6）
```

---

## 4. 对外接线（消费方接入 mpv-core）

### 4.1 三种接入方式

| 方式 | 适用 | 配置 |
|------|------|------|
| **A. 本地 package** | 同机多项目（如 vidplay） | Xcode 加 `swift/MPVCore` 为 local package reference |
| **B. 远端 SPM** | 跨仓库（仓库已 public） | `.package(url: "https://github.com/lonelyice521/mpv-core", from: "0.1.1")` |
| **C. binaryTarget** | 只要二进制不要源码 | `.binaryTarget(url: ".../v0.1.1/mpv-core.xcframework.zip", checksum: "...")` |

> 方式 A/B 拿到 **Swift 源码 + xcframework**；方式 C 只拿 xcframework 二进制。
> Swift 层改动（MPVPlayer/MPVConfiguration）只有 A/B 能拿到；纯二进制改动三者都有。

### 4.2 最小接线（3 步）

```swift
import MPVCore
import MetalKit

// ① 渲染宿主：CAMetalLayer 的指针给 mpv
final class MetalHost: UIView {
    let metalLayer = CAMetalLayer()
    var layerPointer: Int64? { metalLayer.map { Int64(bitPattern: UInt64(UInt(bitPattern:
        Unmanaged.passUnretained($0).toOpaque()))) } }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, metalLayer.superlayer == nil else { return }
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = true
        metalLayer.frame = bounds
        layer.addSublayer(metalLayer)
    }
}

// ② 建 player（layer 就绪后，指针要稳定非空）
var config = MPVConfiguration.appleStandard
config.windowID = metalHost.layerPointer
let player = try MPVPlayer(configuration: config)

// ③ 播放
try player.loadFile(url)
player.play()
```

完整可跑示例：[`examples/ios-quickstart/`](../examples/ios-quickstart)。

### 4.3 集成验证（升级后必跑）

```bash
# 真机/模拟器渲染 + headless API 全测
./tests/ios-scene-host 的 xcodebuild（见该目录 README）
# 关键断言：
#   - MPVPlayer init/terminate 不崩
#   - loadFile + play 后 time-pos 前进
#   - vo-configured == true（渲染 VO 真的起来了）
#   - applyHTTPHeaders 后带签名 Referer 的流能 206（不被截断）
```

### 4.4 设备端必做的两件事（App 集成）

1. **Embed & Sign** `mpv.framework`（Xcode target → General → Frameworks）。
2. **重签依赖 dylib**：Xcode 只签主二进制，`mpv.framework` 根目录 ~39 个依赖 dylib
   必须用 team 证书重签，否则设备 dyld 拒载崩溃。`examples/ios-quickstart/project.yml`
   的 post-compile script 就是干这个的，抄过去即可。同时写 `vulkan/icd.d/MoltenVK_icd.json`。

---

## 5. ⚠️ 关键风险：定制 commit（已全部备份到 fork）

`deps/` 在 `.gitignore` 里，组件源码不入库。**三个许可敏感组件全部建了 fork 备份**：

| 组件 | fork | 分支 | 内容 | 定制？ |
|------|------|------|------|--------|
| mpv | `lonelyice521/mpv` | `apple-tv` | 4 个 Apple 平台 patch + 基线 9880c3f | **是** |
| FFmpeg | `lonelyice521/FFmpeg` | `mpv-core` | pin 2a47545（LGPL 构建基线） | 否（纯 upstream） |
| libdovi | `lonelyice521/dovi_tool` | `mpv-core` | pin 41dae64（libdovi 3.4.0） | 否（纯 upstream） |

**mpv 的 4 个定制 commit**（丢了 iOS/tvOS/macOS 就渲染不出来）：
```
de5df70 feat(macvk): support external CAMetalLayer via wid for embedded macOS
6bdad7e feat(apple-tv): HDR10 passthrough via preferred_csp display colour space
c6d05b9 fix(apple-tv): detect host drawableSize changes in control(), trigger VO_EVENT_RESIZE
d2bee03 feat(vulkan): add apple-tv rendering context for iOS/tvOS
9880c3f vo_gpu_next/context: swap OpenGL buffers through libplacebo  ← upstream 基线
```

FFmpeg/libdovi 目前无定制（纯 upstream commit），fork 分支只是 pin 住构建基线，
方便复现和将来打 patch。本地 `deps/{mpv,FFmpeg,libdovi}` 都加了 `fork` remote（无 token，需推时临时带）。

**升级 mpv 的标准动作**（有定制，要 rebase）：
```bash
cd deps/mpv
git fetch fork
git checkout -b apple-tv-<新版本> fork/apple-tv   # 或 checkout 新 upstream tag 后 rebase
# 若 upstream 大改导致冲突，逐 commit resolve；patch 文件在 docs/mpv-patches/ 兜底
```

**升级 FFmpeg/libdovi 的标准动作**（无定制，直接换基线）：
```bash
cd deps/FFmpeg   # 或 deps/libdovi
git fetch origin && git checkout <新版本tag>
# 若要打本地 patch：git checkout -b mpv-core-<新版本> && 提交，再推 fork/mpv-core-<新版本>
```

---

## 6. 发版流程（升级组件后对外发布）

```bash
# 1. 重打 xcframework（§3 ④）+ 验证（§3 ⑤）
./scripts/build-xcframework.sh all
# 2. 更新 SBOM
./scripts/gen-sbom.sh
# 3. 打 zip
cd dist && zip -rq mpv-core.xcframework.zip mpv-core.xcframework -x "*.DS_Store" && cd ..
shasum -a 256 dist/mpv-core.xcframework.zip   # 记下 checksum
# 4. 打 tag + 推送
git add -A && git commit -m "release: v0.1.x"
git tag -a v0.1.x -m "<变更摘要>" && git push && git push --tags
# 5. 建 GitHub Release + 上传资产（用 token，见 docs/mpv-core-github.md）
#    API: POST /repos/.../releases  →  POST /releases/{id}/assets?name=mpv-core.xcframework.zip
# 6. 更新 README 的 binaryTarget url + checksum
# 7. 验证免鉴权直链：curl -sIL .../releases/download/v0.1.x/mpv-core.xcframework.zip
```

> token 存于 `docs/mpv-core-github.md`（已 gitignore）。仓库已 public，资产免鉴权可下。

---

## 7. 升级决策树（要不要升、升到哪）

```
要升 mpv-core 吗？
├── 只要 Swift 层改动（MPVPlayer API/配置字段）
│     → 改 swift/MPVCore/Sources，不用重打 xcframework
│     → 发版只需打 tag（源码包用户自动拿到）
├── 要升某个 C 组件（mpv/FFmpeg/libplacebo/…）
│     → 走 §3 六步：更新源码 → 重建 prefix → 重打 xcframework → 验证 → SBOM → 发版
│     → 升 mpv 先从 fork/apple-tv rebase（§5），patch 兜底
├── 只修二进制元数据（如 min OS、签名）
│     → 改对应 dylib（vtool/codesign）→ 重打 zip → 发版
└── 换 Xcode SDK 版本
      → 重跑 gen-cross.sh + build-deps-* + build-xcframework.sh all
```

---

## 附：常用命令 Cheat Sheet

```bash
# 全量重建（换 SDK / 大版本升级）
./scripts/gen-cross.sh ios arm64 && ./scripts/gen-cross.sh tvos arm64
./scripts/build-deps.sh && ./scripts/build-deps-cross.sh ios && ./scripts/build-deps-cross.sh tvos
./scripts/build-ffmpeg-cross.sh && ./scripts/build-mpv-cross.sh
./scripts/build-xcframework.sh all

# 只升一个组件（例：libplacebo）
./scripts/build-libplacebo.sh && ./scripts/build-xcframework.sh all

# 验证产物
ls dist/mpv-core.xcframework/                      # 5 slice
vtool -show-build dist/.../ios-arm64/mpv.framework/libvulkan*.dylib | grep minos

# 发版
./scripts/gen-sbom.sh && cd dist && zip -rq mpv-core.xcframework.zip mpv-core.xcframework
```