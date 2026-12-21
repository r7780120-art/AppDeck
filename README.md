# AppDeck

macOS 原生启动台（SwiftUI + AppKit），支持分类标签、文件夹整理、智能合并、聚焦搜索与触控板手势。

## 目录结构

- `src/` — Swift 源码与 `Info.plist`
- `build.sh` — 编译、签名与可选安装脚本
- `build/` — 本地编译产物目录（已加入 `.gitignore`）

## 编译与安装

要求：macOS 13.0+（Apple Silicon）及 Xcode Command Line Tools（`swiftc`）。

```bash
# 仅编译并签名到 build/AppDeck.app
./build.sh

# 编译、覆盖安装到 /Applications/AppDeck.app 并启动
./build.sh --install
```

## 配置文件

用户分类、文件夹、置顶与新安装应用记录保存在：

```text
~/Library/Application Support/AppDeck/config.json
```
