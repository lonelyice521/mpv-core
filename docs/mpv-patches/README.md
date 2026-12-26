# mpv Apple 平台定制 patch

这 4 个 patch 是 mpv-core 对 upstream mpv 的定制（iOS/tvOS/macOS 渲染支持），
基线为 upstream mpv commit `9880c3f`（vo_gpu_next/context: swap OpenGL buffers through libplacebo）。
已备份到 fork `lonelyice521/mpv` 的 `apple-tv` 分支（含全部 4 个 commit）。

| patch | commit | 作用 |
|-------|--------|------|
| 0001 | `d2bee03` | feat(vulkan): apple-tv rendering context for iOS/tvOS（Vulkan VO 上下文） |
| 0002 | `c6d05b9` | fix(apple-tv): detect host drawableSize changes → VO_EVENT_RESIZE（旋转/黑屏修复） |
| 0003 | `6bdad7e` | feat(apple-tv): HDR10 passthrough via preferred_csp（HDR10 直通） |
| 0004 | `de5df70` | feat(macvk): support external CAMetalLayer via wid（macOS 嵌入渲染，修复有声音无画面/双窗口） |

## 升级 mpv 时怎么用
```bash
cd deps/mpv
git fetch origin && git checkout <新版本>
git am ../../docs/mpv-patches/000*.patch   # 重新应用定制
# 若冲突，逐个 resolve 后 git am --continue
```

## 更稳妥：fork 已建好

fork `github.com/lonelyice521/mpv` 的 `apple-tv` 分支已含全部 4 个定制 commit（基线 9880c3f）。
升级时从该分支 rebase，而不是 am：
```bash
cd deps/mpv
git remote add fork https://github.com/lonelyice521/mpv   # 本地已加（无 token）
git fetch fork
git checkout -b apple-tv-<新版本> fork/apple-tv
# 或 checkout 新 upstream tag 后：git rebase --onto <新版本> 9880c3f apple-tv
```