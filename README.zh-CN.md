<div align="center">

# xfinder

**轻量、极致流畅的 macOS 原生文件工作台 —— 融合 Finder 手感、ForkLift 主题效率与 VS Code / Path Finder 底部终端。**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](https://github.com/plutolujh/xfinder/releases)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](https://swift.org)
[![轻量原生包](https://img.shields.io/badge/安装包-~3.1%20MB-2EA043)](https://github.com/plutolujh/xfinder/releases/latest)
[![最新版本](https://img.shields.io/github/v/release/plutolujh/xfinder?color=0969DA)](https://github.com/plutolujh/xfinder/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) · **简体中文**

[下载最新版](https://github.com/plutolujh/xfinder/releases/latest) · [为什么选 xfinder](#为什么选择-xfinder) · [核心特性](#核心特性) · [快捷键速查](#快捷键速查) · [架构设计](#架构与工程实践) · [从源码构建](#安装与构建)

</div>

---

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png" alt="xfinder 多目录栏 macOS 工作台" width="100%" />
</p>

> **xfinder** 基于原生 **SwiftUI + AppKit** 构建（仅引入轻量 MIT 协议的 `SwiftTerm` 驱动内置终端，安装包仅约 **3.1 MB**，解压后约 7.2 MB）。它既深度对齐 macOS **Finder** 的日常肌肉记忆，又融合了 **ForkLift 4** 的多栏分屏与主题美学，以及 **Path Finder / VS Code** 级别的底部多会话终端、实时内容预览、重复文件清理、空间分析与一键自动更新。

---

## 为什么选择 xfinder？

| 核心能力 | xfinder | macOS Finder | ForkLift 4 |
|---|:---:|:---:|:---:|
| 原生 `NavigationSplitView` + AppKit 虚拟化 `NSOutlineView` | **支持** | 支持 | 支持 |
| 无限多栏（左右/上下分屏）+ 每栏独立标签页 | **支持** | 仅标签页 | 双栏 |
| **VS Code / Path Finder 风格底部抽屉 (`⌃\``)**（多标签/分屏内置终端、暂存篮、活动日志） | **支持** | 不支持 | 不支持 |
| **8 套 ForkLift 风格主题 + 颜色深浅实时调节**（`Bluerange`、`Dracula`、`Commander`、`Sand`、暖纸护眼、`Polar Night`、`Tokyo Night`、原生液态玻璃） | **支持** | 不支持 | 支持 |
| **设置窗口 (`⌘,`)、JSON 配置备份与一键应用内自动更新** | **支持** | 基础 | 支持 |
| **Finder 标签完整同步 & 内嵌「所有标签」管理视图**（主从联动 + Spotlight） | **支持** | 支持 | 部分 |
| **检查器实时预览与快速编辑**（代码直编 `⌘S`、图片分辨率、`PDFKit`、`AVKit`） | **支持** | 仅缩略图 | 支持 |
| **剪贴板魔法粘贴 (`⌘V`)**（截图存 `.png`、文本存 `.json`/`.md`/`.txt`；终端粘贴文件路径） | **支持** | 不支持 | 不支持 |
| **三阶段重复文件扫描与一键清理**（大小分桶 → 4 KB 哈希 → 完整 SHA-256） | **支持** | 不支持 | 不支持 |
| **多维快捷过滤芯片** & **通配符搜索 (`*`、`?`)** | **支持** | 部分 | 仅文本 |
| **目录占用空间分析器**（`⇧⌘U` 交互环形图下钻 + 一键移到废纸篓） | **支持** | 不支持 | 不支持 |
| **归档内部浏览 & 密码加密压缩 ZIP**（`.zip` / `.tar.*`，可选排除 `.DS_Store`） | **支持** | 仅无密码压缩 | 支持 |
| **代码编辑器与外部终端集成**（VS Code / Cursor / Antigravity / Zed / Ghostty / Warp / iTerm2） | **支持** | 不支持 | 部分 |
| **目录比较与双向同步**（大小 / 修改时间 / SHA-256）& **批量重命名** | **支持** | 基础 | 支持 |
| **深度对齐 Finder 交互**（`⌥⌘V`、列表子目录 `⌘V`、`→`/`←`、`⌘W`、`⌘⌫`、拖文件到微信） | **支持** | 原生 | 部分 |
| 中英双语实时切换 & 开源免费（MIT 协议） | **支持** | 系统自带 | 付费 |

---

## 核心特性

### 1. 多栏工作台、原生工具栏与四种视图
- **灵活分屏与标签页**：自由增删目录栏、左右/上下分屏一键切换、每栏独立标签页（`⌘T` / `⌘W` / `⌃Tab`）与**恢复误关标签页（`⇧⌘T`）**、右键「在新标签页中打开」，以及**命名工作区预设**一键切换。
- **原生 `NavigationSplitView` 与可自定义工具栏**：通顶液态玻璃侧边栏、单行一体化工具栏（支持「自定义工具栏…」、图标与文本 / 仅图标）、全局共享 `< >` 后退前进，以及双击顶栏空白处原生缩放/最小化窗口。
- **四种原生浏览视图**：
  - **图标视图 (`⌘1`)** — `QLThumbnailGenerator` 高清缩略图、`24–256 pt` 无级缩放与悬停自动展开拖放。
  - **列表视图 (`⌘2`)** — AppKit 虚拟化 `NSOutlineView`，支持 `14–48 pt` 实时缩放、`→`/`←` 展开折叠、选中子目录直接 `⌘V` / `⌥⌘V` 粘贴入内、自定义显示列、`.app` 异步体积与**计算所有文件夹大小**（`⌘J`）。
  - **分栏视图 (`⌘3`)** — Miller 多级横向分栏与右侧预览栏。
  - **画廊视图 (`⌘4`)** — 高清大图预览舞台与底部胶片条联动。
- **动态自适应路径栏 (`>`)**：仅在空间不足时自动折叠最左侧路径段；点击任意 `>` 打开带搜索框的同级目录浮层；编辑路径时支持 `↑` / `↓` / `Tab` / `Return` 键盘导航自动补全。

### 2. VS Code & Path Finder 风格底部抽屉 (`⌃\``)
- **内置完整 PTY 终端（`SwiftTerm`）**：直接运行你系统的真实登录 Shell（`/bin/zsh`），完整支持 VT100/xterm-256 真彩色以及 `vim` / `htop` / `less` 等全屏交互程序。
- **多标签与并排拆分**：支持 `+` 新建多个终端标签页、一键左右拆分双终端、打开/新建自动聚焦光标，输入 `exit` 自动关闭当前标签（最后一个会话退出时自动收起抽屉）。
- **智能命令补全与历史提示**：无需修改本机 `~/.zshrc`，开箱支持不区分大小写 `Tab` 补全与方向键候选菜单、`↑`/`↓` 前缀历史检索、行内灰色历史自动补全（`→` 或 `Ctrl+E` 一键采纳）。
- **多栏目录联动与文件路径粘贴**：一键 `cd` 同步到当前激活栏、可选「自动跟随当前栏目录」、`⌘V` 直接将复制的文件/文件夹以安全转义路径粘贴进终端、支持拖拽文件到终端，以及一键「在外部终端打开」。
- **可切换模块**：抽屉顶部可自由切换 **终端 / 暂存篮 / 活动日志**，并可在 **设置 → 工具与集成** 中自定义默认打开模块。

### 3. 设置中心 (`⌘,`)、8 套主题与一键自动更新
- **现代化设置窗口 (`⌘,`)**：左侧分类导航 + 顶部实时搜索，覆盖 **通用、外观与主题、视图、工具与集成、快捷键、系统与备份** 6 大分组。
- **8 套 ForkLift 风格主题 + 颜色深浅实时滑块**：内置 **原生液态玻璃**、**`Bluerange`**、**`Dracula`**、**`Commander`**、**`Sand`**、**暖纸护眼 (`Warm Paper`)**、**`Polar Night`**、**`Tokyo Night`**，滑块实时调节顶栏、侧边栏、路径栏、列表行（含同色系斑马纹）、分栏/画廊、检查器、暂存篮、状态栏与内置终端底色。
- **应用内一键自动更新**：支持启动静默检查与手动检查，带下载进度条、`ditto` 解压、Bundle ID 与 `codesign --strict` 校验、`.bak` 回滚保护原子替换并自动重启。
- **配置备份与权限诊断**：支持 JSON 一键导出/导入配置、**完全磁盘访问权限**实时状态徽章与一键跳转系统设置、恢复默认设置。

### 4. 开箱即用的效率工具与 Finder 手感
- **Finder 标签完整同步 & 内嵌「所有标签」管理**：读取 macOS Finder 标签库（配合完全磁盘访问权限与 Spotlight），菜单与列表行使用 2x Retina 彩色圆点，内置主从联动「所有标签」管理视图（支持列宽调整与排序）。
- **剪贴板魔法粘贴 (`⌘V`)**：截图直接存为 `.png`，文本自动识别为 `.json` / `.md` / `.txt` 落盘，全流程支持 `⌘Z` 撤销。
- **检查器实时预览、快速编辑与校验和验证 (`⌘I`)**：文本/代码原地编辑 `⌘S` 保存（支持默认自动换行配置）、图片分辨率、`PDFKit`、`AVKit` 播放，以及 `MD5` / `SHA-1` / `SHA-256` / `SHA-512` 粘贴比对。
- **三阶段重复文件查找 (`⌥⌘F`)** & **目录空间分析环形图 (`⇧⌘U`)**：极速查重（大小 → 4 KB → SHA-256）与交互式环形图下钻清理。
- **归档浏览与加密压缩 ZIP**：支持 `.zip` / `.tar.*` 防穿越单文件提取、右键密码加密压缩，并支持打包 ZIP 时自动排除 `.DS_Store` / `__MACOSX`。
- **开发者集成**：右键「用 `<编辑器>` 打开」（VS Code / Cursor / Antigravity / Zed / Sublime Text / Xcode / TextEdit）、自定义外部终端（`⌃⌘T`：Terminal / iTerm2 / Warp / Ghostty）、状态栏实时 **Git 胶囊**、**通配符 Spotlight 搜索**（`*.mp3`、`a?c`）、**同步浏览 (`⇧⌘S`)**、**目录比对同步**、**批量重命名**与**完整撤销/重做栈 (`⌘Z` / `⇧⌘Z`)**。

---

## 快捷键速查

| 分类 | 快捷键 | 功能说明 |
|---|---|---|
| **导航与前往** | `⌘K` / `⇧⌘O` · `⌘L` / `⇧⌘G` | 快速打开 · 编辑路径 / 前往文件夹 |
| | `⌘↓` / `⌘O` · `⌘↑` · `⌘[` / `⌘]` · `→` / `←` | 进入文件夹/打开 · 上一级 · 后退/前进 · 列表展开/折叠 |
| | `⇧⌘H` · `⇧⌘D` · `⇧⌘A` · `⌥⌘L` | 前往 个人目录 · 桌面 · 应用程序 · 下载 |
| **文件操作** | `Space` · `Return` / `F2` | Quick Look 快速查看 · 重命名（多选触发批量重命名） |
| | `⌘C` / `⌘V` / `⌥⌘V` · `⌘D` | 拷贝 / 粘贴 / 将项目移动到此处 · 复制副本 |
| | `⌘Z` / `⇧⌘Z` · `⌘⌫` | 撤销 / 重做 · 移到废纸篓 |
| **分栏与标签** | `⌘T` / `⌘W` / `⇧⌘T` · `⌃Tab` | 新建 / 关闭 / 恢复误关标签页 · 下一标签 |
| | `⌥⌘=` / `⌥⌘−` · `⌃⌘←` / `⌃⌘→` | 添加 / 关闭目录栏 · 聚焦左 / 右目录栏 |
| | `⇧⌘→` / `⌥⇧⌘→` · `⇧⌘S` | 复制 / 移动到另一栏 · 同步浏览开关 |
| **视图与工具** | `⌘1` `⌘2` `⌘3` `⌘4` · `⌘I` · `⌘J` | 图标 / 列表 / 分栏 / 画廊 · 检查器 · 视图选项 |
| | `⌃\`` · `⌃⌘T` · `⌘,` | 显示/隐藏底部抽屉（终端） · 外部终端 · 设置 |
| | `⇧⌘U` · `⌥⌘F` · `⌥⌘D` · `⌥⌘A` | 空间分析 · 重复文件查找 · 暂存篮 · 活动日志 |

> 完整快捷键可在应用内通过 **设置 → 快捷键 (`⌘,`)** 或 **帮助 → xfinder 快捷键** 实时搜索查阅。

---

## 架构与工程实践

- **SwiftUI + AppKit 混合架构**：SwiftUI 负责 `NavigationSplitView`、多栏布局、设置中心、浮层与检查器；AppKit `NSOutlineView` 负责虚拟化列表、60fps 滚动缩放与跨应用拖拽。
- **极简依赖与极致瘦身**：核心完全基于苹果系统原生框架（`SwiftUI`、`AppKit`、`QuickLookThumbnailing`、`QuickLookUI`、`PDFKit`、`AVKit`、`ImageIO`、`CryptoKit`、`UniformTypeIdentifiers`、`SQLite3`），仅引入 MIT 协议的 [`SwiftTerm`](https://github.com/migueldeicaza/SwiftTerm) 提供完整终端仿真；Release 构建启用 `-dead_strip` + `strip -x`，整包仅 ~7.2 MB（压缩包 ~3.1 MB）。
- **结构化并发**：目录读取、文件夹大小统计、Spotlight 搜索、Git 状态与三阶段查重全部在后台异步执行，切换目录自动取消任务，零阻塞主线程。
- **完整单元测试覆盖**：**12 个测试套件共 88 个 XCTest 单元测试**，覆盖文件传输、撤销重做、批量重命名、路径栏布局、Finder 对齐、标签同步、配置备份、自动更新解析、终端路径转义、归档防穿越、查重引擎与双语本地化。

---

## 配套开源书籍

**《Swift 入门与最佳实践 —— 以 xfinder 为例》** — 一本以本仓库真实源码为贯穿案例的 18 章 Swift 实战书。每一段代码都标注准确的 `文件:行号`，每一个「反例」都来自本项目真实排查并修复过的工程问题。

在线阅读：**[book/README.md](book/README.md)**

---

## 安装与构建

### 直接下载预编译版本
1. 前往 **[GitHub Releases](https://github.com/plutolujh/xfinder/releases/latest)** 下载最新的 `xfinder-*-macos-arm64.zip`（适用于 Apple Silicon M1–M5 芯片，macOS 13+）。
2. 双击解压，并将 `xfinder.app` 拖入 **「应用程序」（`/Applications`）** 文件夹。
3. 后续新版本可直接在 **设置 (`⌘,`) → 通用 → 一键更新并重启** 中自动完成升级。

#### 首次打开与安装常见问题

- **提示「“xfinder”已损坏，无法打开」或「无法验证开发者」**
  由于开源预编译包目前采用**本地自签名**（未经付费 Apple Developer ID 公证），从浏览器或微信等工具下载后，macOS Gatekeeper 会自动附加 `com.apple.quarantine` 隔离属性。任选以下一种方式解除一次即可：
  - **终端命令（最稳推荐，兼容所有 macOS 版本）**：
    ```bash
    xattr -cr /Applications/xfinder.app
    ```
    执行完成后正常双击打开即可。
  - **系统设置图形界面**：先双击一次 `xfinder.app`（关闭拦截提示），然后打开 **系统设置 → 隐私与安全性**，滑到页面最底部，找到 `xfinder` 点击 **「仍要打开」**。
- **无法显示 Finder 全部标签（All Tags）或无法访问受保护目录**
  打开 **设置 (`⌘,`) → 系统与备份 → 完全磁盘访问权限 → 前往系统设置…**，勾选启用 `xfinder`。*（提示：自签名版本每次在线升级后签名哈希会变化，升级后将「完全磁盘访问权限」里的 `xfinder` 开关**关闭再重新打开一次**即可恢复。）*
- **Intel 芯片 Mac（`x86_64`）用户**
  目前 Release 预编译包为 Apple Silicon（`arm64`）版本，Intel Mac 可按下方「从源码构建」步骤本地编译使用。

### 从源码构建

环境要求：**macOS 13+**、**Xcode 15+ / Swift 5.9+**。

```bash
cd macos
bash scripts/make-app.sh
```

如需递增 `CFBundleVersion`，可附加 `--bump-version` 参数。

### 运行测试

```bash
cd macos
swift test
```

---

## 许可证

本项目基于 [MIT 许可证](LICENSE) 开源。
