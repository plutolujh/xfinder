<div align="center">

# xfinder

**仅 3.1 MB 的 macOS 原生文件工作台 —— 融合 Finder 手感、ForkLift 主题美学与 VS Code 底部终端，完全开源免费。**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](https://github.com/plutolujh/xfinder/releases)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](https://swift.org)
[![安装包 ~3.1 MB](https://img.shields.io/badge/安装包-~3.1%20MB-2EA043)](https://github.com/plutolujh/xfinder/releases/latest)
[![单元测试 98/98](https://img.shields.io/badge/Tests-98%20通过-2EA043)](macos/Tests)
[![最新版本](https://img.shields.io/github/v/release/plutolujh/xfinder?color=0969DA)](https://github.com/plutolujh/xfinder/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) · **简体中文**

[下载最新版](https://github.com/plutolujh/xfinder/releases/latest) · [六大核心亮点](#六大核心亮点) · [对比竞品](#为什么选择-xfinder) · [完整特性](#完整功能一览) · [快捷键](#快捷键速查) · [安装指南](#安装与构建)

</div>

---

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/main_layout.png" alt="xfinder 多目录栏 macOS 工作台（暖纸护眼主题、分栏视图、检查器与底部内置终端）" width="100%" />
</p>

> **xfinder** 基于原生 **SwiftUI + AppKit** 打造（压缩包仅 **3.1 MB**，解压后约 7.3 MB）。它既深度保留了 macOS **Finder** 的原生速度与肌肉记忆，又把 **ForkLift 4** 的多栏分屏与主题配色、**Path Finder & VS Code** 的底部多会话终端、空间分析、查重与一键自动更新全部融为一体，基于 MIT 协议免费开源。

---

## 六大核心亮点

### 1. 无限多栏工作台 + 100% 原生 macOS 手感
- 自由增删目录栏（支持**左右 / 上下分屏**），每栏独立多标签（`⌘T` / `⌘W` / `⇧⌘T` 恢复误关标签）与**命名工作区预设**一键切换。
- 原生 **`NavigationSplitView`**（通顶液态玻璃侧边栏）+ **可自定义单行工具栏** + AppKit 虚拟化 **`NSOutlineView`**，万级文件 60fps 丝滑滚动。
- 深度对齐 Finder 肌肉记忆：`⌘↓`/`⌘O` 进入文件夹、`⌘↑` 返回上一级、`→`/`←` 原地展开、`⌘C` + `⌥⌘V` 移动文件、列表模式选中子目录直接 `⌘V` 粘贴入内、原生废纸篓音效、直接拖文件到微信 / Slack / 邮件。

### 2. VS Code & Path Finder 风格底部抽屉 (`⌃\``)
- 工具栏一键开关（或按 **`⌃\``**），支持上下拖动调节高度、一键最大化并精确记忆原高度；抽屉顶部可在 **内置终端 / 全区域暂存篮 / 活动日志** 间自由切换。
- **完整 PTY 内置终端（`SwiftTerm`）**：直接运行系统真实登录 Shell（`/bin/zsh`），完整支持 `vim` / `htop` / `less` 与真彩色；支持 **多标签页 + 左右分屏双终端**、自动聚焦、敲 `exit` 自动关闭标签或收起抽屉。
- **开箱即用的智能命令补全**（不修改本机 `~/.zshrc`）：不区分大小写 `Tab` 补全与方向键候选菜单、`↑`/`↓` 前缀历史检索、基于 zsh 原生 C 级下标检索的行内灰色历史自动补全（`→` / `Ctrl+E` 一键采纳）。
- **深度目录联动**：一键 `cd` 同步当前激活栏、可选「自动跟随当前栏目录」、**`⌘V` 将复制的文件/文件夹安全转义为路径粘贴进终端**、支持直接拖拽文件到终端，以及一键在外部终端打开。

### 3. 8 套 ForkLift 风格主题 + 颜色深浅实时调节 (`⌘,`)
- 现代化 **设置窗口 (`⌘,`)**，左侧分类导航 + 顶部实时搜索，涵盖 *通用、外观与主题、视图、工具与集成、快捷键、系统与备份* 6 大分组。
- 内置 **原生液态玻璃**、**`Bluerange`**、**`Dracula`**、**`Commander`**、**`Sand`**、**暖纸护眼 (`Warm Paper`)**、**`Polar Night`**、**`Tokyo Night`** 8 套精选主题，并支持 **「主题颜色深浅」滑块实时调节**——顶栏、侧边栏、路径栏、文件列表行（含同色系斑马纹）、检查器、暂存篮、状态栏与内置终端一体同步变色。

### 4. APFS 精准空间分析环形图 (`⇧⌘U`) & 三阶段查重 (`⌥⌘F`)

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/diskusageanalyzer.png" alt="xfinder 目录占用空间分析器环形图" width="88%" />
</p>

- **目录空间分析 (`⇧⌘U`)**：原生 SwiftUI 交互式环形图 + 占比条下钻，支持直接打开与移到废纸篓。专为 macOS APFS 深度校正：自动跳过 `/.nofollow`、`/System/Volumes`、`/Volumes` 等虚拟/重复挂载点，对硬链接全局去重，并采用 `min(allocated, logical)` 杜绝未下载 iCloud 云文件和 Docker/虚拟机稀疏镜像导致的空间虚高。
- **三阶段重复文件查找 (`⌥⌘F`)**：按「大小分桶 → 4 KB 哈希 → 完整 SHA-256」秒级查重，支持「保留最新 / 保留最早」智能勾选与可撤销清理。

### 5. 剪贴板魔法粘贴、实时检查器与开发者集成
- **剪贴板魔法粘贴 (`⌘V`)**：截图直接存为带时间戳的 `.png`，复制的文本自动识别为 `.json` / `.md` / `.txt` 落盘（支持 `⌘Z` 撤销）。
- **检查器实时预览与快速编辑 (`⌘I`)**：文本/代码原地编辑 `⌘S` 保存、图片分辨率、`PDFKit` 翻页、`AVKit` 音视频播放，以及 `MD5` / `SHA-1` / `SHA-256` / `SHA-512` 校验和粘贴比对。
- **编辑器与终端无缝衔接**：右键「用 **VS Code / Cursor / Antigravity / Zed / Sublime / Xcode** 打开」、自定义外部终端（`⌃⌘T`：Terminal / iTerm2 / Warp / Ghostty）、状态栏实时 **Git 胶囊**、**通配符 Spotlight 搜索**（`*.mp3`、`a?c`）。

### 6. 一键应用内自动更新 & JSON 配置备份
- 支持启动静默检查与手动检查更新，点击 **「一键更新并重启」** 自动下载 GitHub Release 包、校验 Bundle ID 与严格 `codesign` 签名、带回滚保护原子替换 `xfinder.app` 并重启。
- 支持配置 JSON 一键导出/导入迁移，以及 **完全磁盘访问权限** 实时状态诊断与一键跳转系统设置。

---

## 为什么选择 xfinder？

| 核心能力 | xfinder | macOS Finder | ForkLift 4 | Path Finder |
|---|:---:|:---:|:---:|:---:|
| 原生 SwiftUI + AppKit 虚拟化 `NSOutlineView` | **支持** | 支持 | 支持 | 支持 |
| 无限多栏（左右/上下分屏）+ 每栏独立标签页 | **支持** | 仅标签页 | 双栏 | 双栏 |
| **VS Code 风格底部抽屉 (`⌃\``)**（多标签/分屏终端 + 全区域暂存篮） | **支持** | 不支持 | 不支持 | 单终端 |
| **8 套 ForkLift 风格主题 + 颜色深浅实时调节** | **支持** | 不支持 | 支持 | 部分 |
| **APFS 精准空间分析环形图 (`⇧⌘U`) & 三阶段查重 (`⌥⌘F`)** | **支持** | 不支持 | 不支持 | 不支持 |
| **剪贴板魔法粘贴 (`⌘V`)**（截图存 `.png`、文本存 `.json`/`.md`/`.txt`） | **支持** | 不支持 | 不支持 | 不支持 |
| **检查器实时预览、原地编辑 (`⌘S`) 与多算法校验和** | **支持** | 基础 | 支持 | 支持 |
| **Finder 标签完整同步 & 内嵌「所有标签」主从管理** | **支持** | 支持 | 部分 | 支持 |
| **归档浏览 & 密码加密压缩 ZIP**（`.zip` / `.tar.*`） | **支持** | 仅无密码 | 支持 | 支持 |
| **代码编辑器 & 外部终端集成** + **实时 Git 胶囊** | **支持** | 不支持 | 部分 | 部分 |
| **应用内一键自动更新** & **JSON 配置备份** | **支持** | 随系统 | 支持 | 支持 |
| 中英双语实时切换 & 开源免费（MIT） | **免费 / MIT** | 系统自带 | 付费 | 订阅制 |

---

## 完整功能一览

### 多栏浏览与四种原生视图
- **四种视图**：**图标 (`⌘1`)**（`24–256 pt` 缩放、`QLThumbnailGenerator`、悬停展开拖放）、**列表 (`⌘2`)**（`NSOutlineView`、`14–48 pt` 实时缩放、自定义列、可选**计算所有文件夹大小** `⌘J`）、**分栏 (`⌘3`)**（Miller 多级横向分栏 + 预览）、**画廊 (`⌘4`)**（高清舞台 + 底部胶片条）。
- **自适应路径栏**：仅在宽度不足时折叠最左侧路径段；点击任意 `>` 打开带搜索框的同级目录浮层；编辑路径支持 `↑`/`↓`/`Tab`/`Return` 键盘导航自动补全。
- **同步浏览 (`⇧⌘S`) 与目录比对同步**：双栏联动进出子目录；按大小、时间或 SHA-256 内容哈希比对差异并一键同步。

### 高频文件效率工具
- **全区域暂存篮（Drop Stack）**：切到底部抽屉的暂存篮时，整个底部区域化为虚线拖放画布与自适应文件卡片网格，跨目录收集后一键复制、移动或打包压缩。
- **多维快捷过滤芯片 & 通配符搜索**：自由组合类型芯片（*文件夹 / 图片 / 文档 PDF / 压缩包 / 代码文本 / 音视频*）与 `> 100 MB`、`近 7 天`，或用 `*` / `?` 通配符全目录检索。
- **模板新建 & 批量重命名**：内置 `.md`、`.json`、`.txt`、可执行 `.sh`（`0755`）、`.swift`、`.py` 模板；两阶段防冲突正则/前后缀/编号批量重命名。
- **完整撤销 / 重做栈 (`⌘Z` / `⇧⌘Z`)**：覆盖重命名、批量重命名、移动、新建、副本、替身与废纸篓（废纸篓内支持「放回原处」与「清倒废纸篓」）。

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
| **视图与工具** | `⌘1` `⌘2` `⌘3` `⌘4` · `⌘I` · `⌘J` | 图标 / 列表 / 分栏 / 画廊 · 右侧面板（检查器 / 剪贴板 / 暂存篮） · 视图选项 |
| | `⌃⌘T` · `⌘,` · `⇧⌘U` · `⌥⌘F` | 外部终端 · 设置 · 空间分析 · 重复文件查找 |
| | `⌥⌘D` · `⌥⌘A` · `⇧⌘.` | 暂存篮 · 活动日志 · 显示/隐藏隐藏文件 |
| **内置终端** | `⌃\`` · `⌥⌘1`–`⌥⌘9` | 显示/隐藏底部终端 · 切换第 1–9 个终端标签页 |
| | `⌘K` · `⌘F` · `⌘+` / `⌘-` / `⌘0` | 终端清屏 · 终端内搜索 · 字体放大 / 缩小 / 重置 |
| | `⇧⌘I` · `→` / `Ctrl+E` · `⌘+点击` | 插入上方选中路径 · 接受历史建议 · 打开链接/定位本地路径 |
| **剪贴板历史** | `⌃⌘V` · `↑` / `↓` · `Return` · `⌘S` | 打开剪贴板并搜索（含截图 OCR） · 上下选择 · 复制 · 保存为文件 |

> 完整快捷键可在应用内通过 **设置 → 快捷键 (`⌘,`)** 或 **帮助 → xfinder 快捷键** 实时搜索查阅。

---

## 架构与工程实践

- **SwiftUI + AppKit 混合架构**：SwiftUI 负责 `NavigationSplitView`、多栏布局、设置中心、浮层与检查器；AppKit `NSOutlineView` 负责虚拟化列表、60fps 滚动缩放与跨应用拖拽。
- **极简依赖与极致瘦身**：核心基于苹果系统原生框架（`SwiftUI`、`AppKit`、`QuickLookThumbnailing`、`QuickLookUI`、`PDFKit`、`AVKit`、`ImageIO`、`CryptoKit`、`UniformTypeIdentifiers`、`SQLite3`），仅引入 MIT 协议的 [`SwiftTerm`](https://github.com/migueldeicaza/SwiftTerm) 驱动完整终端；Release 启用 `-dead_strip` + `strip -x`，整包仅 ~7.3 MB（压缩包 ~3.1 MB）。
- **结构化并发**：目录读取、文件夹大小统计、Spotlight 搜索、Git 状态与三阶段查重全部在后台异步执行，切换目录自动取消任务，零阻塞主线程。
- **完整单元测试覆盖**：**13 个测试套件共 98 个 XCTest 单元测试**，覆盖文件传输、撤销重做、批量重命名、路径栏布局、Finder 对齐、标签同步、APFS 空间分析、配置备份、自动更新解析、终端路径转义与链接跳转、剪贴板历史与隐私过滤、归档防穿越、查重引擎与双语本地化。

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
