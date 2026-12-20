# xfinder for macOS

[English](README.md) · [简体中文]

xfinder 是使用 SwiftUI 和 AppKit 构建的 macOS 原生文件工作台。可以并排浏览多个目录、比较文件夹内容、管理文件，并通过 Quick Look 快速预览文档。

## 功能截图

![xfinder 多目录栏工作台](https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png)

## 📖 书籍

**《Swift 入门与最佳实践 —— 以 xfinder 为例》** — 一本以本仓库代码为贯穿案例的 Swift 实战书。

18 章覆盖 Swift 语言本身、并发模型、SwiftUI/AppKit 混合编程，以及工程实践。每一段代码都摘自本仓库并标注准确的 `文件:行号`，每一个「反例」都是本代码库里真实存在、经过核实的问题。

在线阅读：**[book/README.md](book/README.md)**

## 系统要求

- macOS 13 或更高版本
- 使用 Xcode 15 或包含 Swift 5.9 及更高版本的 Command Line Tools 构建

## 构建

```bash
cd macos
bash scripts/make-app.sh
```

脚本会生成 `macos/xfinder.app`，并在每次打包时递增应用 build number。首次打开时，如果 macOS 提示确认，请按住 Control 并点按应用，然后选择“打开”。

更多用法和快捷键见 [macos/README.md](macos/README.md)。

## 测试

```bash
cd macos
swift test --filter PerformanceTests
swift test --filter ClickTimingTests
```

## 许可证

xfinder 使用 [MIT 许可证](LICENSE)。
