<div align="center">
  <h1>AppDeck</h1>

  <p><b>基于 SwiftUI 与 AppKit 的轻量 macOS 原生启动台。</b><br>
  支持分类标签、仿 iOS 文件夹整理、智能合并、跨标签搜索、内部暂存垃圾桶与触控板手势。</p>

  <p><a href="README.md">English</a> | <b>简体中文</b></p>
  <p><a href="#-界面预览">界面预览</a> · <a href="#-亮点">亮点</a> · <a href="#-快捷键与手势">快捷键与手势</a> · <a href="#-快速开始">快速开始</a> · <a href="#-配置说明">配置说明</a> · <a href="#-目录结构">目录结构</a></p>
</div>

---

## 📸 界面预览

<p align="center">
  <img src="docs/screenshots/main-grid.png" alt="AppDeck 主界面" width="88%">
</p>
<p align="center"><sub>主界面：分类胶囊标签、常用应用与智能合并文件夹</sub></p>

<p align="center">
  <img src="docs/screenshots/internal-trash.png" alt="AppDeck 内部垃圾桶" width="49%">
  <img src="docs/screenshots/search-chips.png" alt="AppDeck 搜索联想胶囊" width="49%">
</p>
<p align="center"><sub>窗口内毛玻璃「AppDeck 垃圾桶」浮层（左）与跨标签搜索联想胶囊（右）</sub></p>

## ✨ 亮点

- **纯 Swift，零第三方依赖**：仅依赖 SwiftUI、AppKit、UniformTypeIdentifiers、CryptoKit 与 CoreServices，一条 `./build.sh` 即可编译出独立 `.app` 包。
- **分类标签与常用/最近视图**：在 **常用**、**全部**、自定义分类、**未分类** 和 **隐藏** 之间流畅切换；自动记录新安装应用并在 **全部** 标签中置顶展示 7 天。
- **跨标签搜索、行内联想与胶囊组合**：输入关键词时会搜索所有非隐藏标签页，提供行内灰色联想补全与候选胶囊；第一次按回车生成筛选胶囊，第二次按回车直接启动首个匹配应用。
- **仿 iOS 拖拽、抖动与文件夹管理**：长按应用进入抖动整理模式，拖动时图标跟随指针且原位不留残影；悬停至其他应用或文件夹可预览收纳效果，点击空白处或按 `Esc` 即可退出整理。
- **AppDeck 内部垃圾桶（单次授权批量永久删除）**：抖动模式下点击左上角 `×` 角标，应用图标会缩放微旋飞入右上角垃圾桶，全程零弹窗、零密码。打开垃圾桶点击「清空垃圾桶」后仅需输入一次管理员密码，即可通过单条 `/bin/rm -rf --` 命令一次性永久删除（自动跳过系统受保护目录与 `AppDeck.app` 自身）。
- **跟随系统多语言（英文默认 / 简体中文）**：自动跟随 macOS 系统语言，未提供语种默认回退英文；`config.json` 中保存的 6 个内置默认分类名也可随系统语言动态切换。
- **智能自动合并**：支持基于 `CGContext` 裁剪内容边界后的 **图标智能合并**，以及支持驼峰词边界的 **名称智能合并**（在右上角菜单中按住 `⌘` 切换显示）。
- **触控板与 TrackballPad 手势**：支持双指/三指左右滑动切换标签页、三指轻点固定/取消固定光标下的应用或文件夹，并内置对 [TrackballPad](https://github.com/r7780120-art/TrackballPad) 分布式通知手势的桥接支持。
- **长按 `⌘Q` 退出**：按住 `Command + Q` 约 0.85 秒才会退出，避免整理时误触关闭。

## ⌨️ 快捷键与手势

| 操作 | 按键 / 手势 | 效果 |
|---|---|---|
| **生成搜索胶囊 / 启动应用** | `Return`（回车） | 第一次将输入或首个联想结果转为胶囊；第二次直接打开首个匹配应用 |
| **切换分类标签页** | 双指 / 三指左右滑动 | 切换到上一个或下一个标签（常用、全部、分类、未分类） |
| **固定 / 取消固定** | 三指轻点 | 固定或取消固定指针下的应用或文件夹（兼容 TrackballPad 桥接） |
| **显示名称智能合并** | 更多菜单中按住 `⌘` | 滑入切换层显示「名称智能合并」开关 |
| **抖动整理模式** | 长按应用图标 | 拖动合并/归类，或点 `×` 飞入 AppDeck 垃圾桶；点空白处或按 `Esc` 退出 |
| **关闭垃圾桶浮层** | 点击外部区域或按 `Esc` | 关闭窗口内「AppDeck 垃圾桶」毛玻璃浮层 |
| **退出 AppDeck** | 长按 `⌘Q`（0.85 秒） | 安全退出应用 |

## 🚀 快速开始

### 下载预编译版本

在本仓库的 **Releases** 页面下载最新的 `AppDeck-vX.Y.Z-macOS-arm64.zip`，解压后将 `AppDeck.app` 移到「应用程序」（`/Applications`）。预编译版本适用于 **Apple Silicon（`arm64`）** Mac（**macOS 13.0+**），采用本地签名（ad-hoc），未经过 Apple 公证。

如果 macOS Gatekeeper 提示「无法验证开发者」或「已损坏」，可在终端执行：

```bash
xattr -cr /Applications/AppDeck.app
```

或者在 **系统设置 › 隐私与安全性** 中允许打开。

### 从源码编译

需要 **macOS 13.0 或更高版本**（Apple Silicon）以及 Xcode Command Line Tools（`xcode-select --install`）。

```bash
git clone https://github.com/r7780120-art/AppDeck.git
cd AppDeck

# 仅编译并本地签名到 build/AppDeck.app
./build.sh

# 编译、覆盖安装到 /Applications/AppDeck.app 并启动
./build.sh --install
```

脚本会自动编译 `src/` 下全部 Swift 源码，复制 `src/Info.plist` 与 `src/*.lproj` 多语言资源，并进行本地签名（ad-hoc）与 `codesign --verify --deep --strict` 校验。

## ⚙️ 配置说明

用户配置文件路径：

```text
~/Library/Application Support/AppDeck/config.json
```

| 字段 | 默认值 | 说明 |
|---|---|---|
| `categories` | `[]` | 自定义分类标签（`id`、`name`、`symbolName`、`appIDs`） |
| `folders` | `[]` | 手动与自动合并文件夹（`coverAppID`、`defaultAppID`、`isAutoMerged`、`autoMergeKind`、`isPinned`） |
| `pinnedAppIDs` | `[]` | 固定到「常用」标签的应用 ID |
| `hiddenAppIDs` | `[]` | 隐藏列表中的应用 ID |
| `stagedDeleteAppIDs` | `[]` | 暂存在 AppDeck 内部垃圾桶、等待批量删除的应用 ID |
| `isFullScreen` | `false` | 是否全屏展示 |
| `gridDensity` | `"standard"` | 网格密度：`"compact"`、`"standard"` 或 `"large"` |
| `autoMergeSameIcon` | `true` | 自动合并视觉相同的图标 |
| `autoMergeByName` | `false` | 自动合并同名/驼峰前缀系列应用 |
| `customAppPaths` | `[]` | 手动拖入添加的额外应用路径 |
| `recentAppIDs` | `[]` | 最近打开的应用 ID |
| `knownAppIDs` / `newlyInstalledAt` | `[]` / `{}` | 记录新安装应用，使其在 **全部** 标签中排在最前 |

## 📁 目录结构

```text
AppDeck/
├── src/
│   ├── AppDeckApp.swift            # 窗口生命周期、长按 ⌘Q、滑动与全局事件监听
│   ├── AppScanner.swift            # 应用扫描（兼容 Apple Silicon 封装的 iOS/iPadOS 应用）
│   ├── AppStore.swift              # 状态管理、筛选、文件夹、内部垃圾桶与持久化
│   ├── ContentView.swift           # SwiftUI 界面、搜索栏、标签栏、拖拽抖动与浮层
│   ├── IconCache.swift             # 异步图标缓存与 CGContext 裁剪相似度比对
│   ├── Info.plist                  # 应用包元信息与语言声明（com.local.AppDeck）
│   ├── Localization.swift          # L() 本地化辅助函数
│   ├── Models.swift                # Codable 数据模型与配置结构
│   ├── ThreeFingerTapManager.swift # 原生触控板三指轻点监听
│   ├── TrackballPadBridge.swift    # TrackballPad 分布式通知手势桥接
│   ├── en.lproj/                   # 英文本地化资源（默认回退）
│   └── zh-Hans.lproj/              # 简体中文本地化资源
├── docs/screenshots/               # README 预览截图
├── build.sh                        # 编译、打包多语言、本地签名与可选 --install 安装脚本
├── CHANGELOG.md                    # 中英双语更新日志
├── README.md                       # 英文文档（默认首页）
└── README_CN.md                    # 简体中文文档
```

## 🔧 说明

- **TrackballPad 联动**：`TrackballPadBridge.swift` 监听 `com.trackballpad.gesture` 分布式通知，将三指轻点映射为固定/取消固定、双指/三指左右滑映射为切换标签页，同时完整保留原生触控板逻辑。
- **隐私说明**：所有配置和数据仅保存在本地 `~/Library/Application Support/AppDeck/config.json`，不包含任何统计上报或外部网络请求。
