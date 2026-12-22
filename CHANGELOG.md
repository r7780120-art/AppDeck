# Changelog

## [1.1.0] - 2026-12-21

### Added
- **Internal AppDeck Trash**: Click the top-left `×` badge in jiggle mode to move apps into AppDeck's internal staging Trash without any password prompt or immediate system deletion (no context menu entry).
- **Fly-to-Trash animation & overlay**: Apps smoothly animate into the top-right Trash icon with a bounce pulse; the Trash panel opens as an in-window blurred overlay and closes by clicking outside or pressing `Esc` (no close button).
- **Single-prompt batch permanent delete**: Emptying AppDeck Trash runs a single `/bin/rm -rf --` command via `/usr/bin/osascript` with administrator privileges, asking for your password once for the entire batch while skipping protected system directories and `AppDeck.app` itself.
- **System-following localization (`en` / `zh-Hans`)**: Added `Localization.swift`, `en.lproj/Localizable.strings`, and `zh-Hans.lproj/Localizable.strings` with English (`en`) as the default fallback; `build.sh` automatically bundles all `src/*.lproj` directories.

### Changed
- Clicking blank space in jiggle mode exits organizing mode; removed the top-bar Done button.
- Built-in default category names saved in `config.json` dynamically translate when switching between English and Simplified Chinese without overriding custom renamed categories.
- Updated bilingual `README.md` and `README_CN.md` with three UI screenshots (`docs/screenshots/`) and v1.1.0 feature documentation.

### Fixed
- Replaced background-thread `NSAppleScript` calls with thread-safe `/usr/bin/osascript` subprocess execution.

---

## [1.0.0] - 2026-12-21

- Initial public release of AppDeck (Apple Silicon `arm64`, macOS 13.0+).

---

# 更新日志

## [1.1.0] - 2026-12-21

### 新增
- **AppDeck 内部垃圾桶**：抖动整理模式下点击应用左上角 `×` 角标可直接暂存进 AppDeck 内部垃圾桶，零弹窗、零密码、不立即修改系统文件（无右键菜单项）。
- **飞入垃圾桶动画与浮层交互**：删除时应用图标缩放微旋飞入右上角垃圾桶并触发轻弹动画；垃圾桶面板改为窗口内居中毛玻璃浮层，移除「关闭」按钮，点击外部区域或按 `Esc` 即可关闭。
- **单次授权批量永久删除**：点击「清空垃圾桶」后通过后台 `/usr/bin/osascript` 合并为一条管理员权限 `/bin/rm -rf --` 命令执行，整批仅需输入一次密码即可永久删除（跳过系统受保护目录与 `AppDeck.app` 自身）。
- **跟随系统多语言（英文默认 / 简体中文）**：新增 `Localization.swift`、`en.lproj/Localizable.strings`、`zh-Hans.lproj/Localizable.strings`，不支持的语言自动回退英文；`build.sh` 自动打包所有 `src/*.lproj` 资源。

### 变更
- 抖动模式下支持点击任意空白处退出整理，移除顶部「完成整理」按钮。
- `config.json` 中已保存的 6 个内置默认分类名支持随系统语言动态切换，且保留用户自定义重命名。
- 更新中英双语 `README.md` 与 `README_CN.md`，新增 3 张界面预览截图（`docs/screenshots/`）并同步 v1.1.0 功能说明。

### 修复
- 将后台线程调用的 `NSAppleScript` 替换为线程安全的 `/usr/bin/osascript` 子进程调用。

---

## [1.0.0] - 2026-12-21

- AppDeck 首个公开版本（Apple Silicon `arm64`，macOS 13.0+）。
