# 《Swift 入门与最佳实践 —— 以 xfinder 为例》

> 一本写给「有编程经验、但没写过 Swift」的工程师的实战书。
> 全书以 **xfinder** —— 一个用 SwiftUI + AppKit 编写的 macOS 多栏文件管理器 —— 为贯穿案例，
> 从语法讲到并发、从 UI 讲到工程化，每一条最佳实践都对应真实代码。

## 这本书有什么不一样

市面上讲 Swift 的书不少，但大多是这样的结构：先讲语法，再讲框架，最后附一个「完整项目」。

本书是反过来的：**先给你一个真实的、正在运行的、有血有肉的项目**，然后在阅读它的过程中，把 Swift 的语法、并发模型、UI 架构、性能取舍一点点拆给你看。

具体地说：

- 每一节代码都来自 xfinder 仓库，标注了确切的 `文件:行号`
- 每一个「反例」都是 xfinder 里真实存在的、经过代码审查确认的问题
- 每一处性能数据都来自实际跑出来的测量值，不是估算

如果你写过 Java、Go、TypeScript 或 Rust，这本书会让你少走一些弯路：Swift 的坑大多不在语法，而在**值语义与引用语义的混用**、**并发隔离的边界**、以及**框架与语言边界的划法**。这三件事恰好是本书的重点。

## 贯穿案例：xfinder

xfinder 是一个 macOS 文件管理工作台，产品目标是融合 Finder 的系统体验与 ForkLift 的双面板工作流。

```
xfinder/
├── macos/
│   ├── Package.swift                 # SwiftPM 包定义（零第三方依赖）
│   ├── Info.plist                    # 应用清单（中英双语本地化）
│   ├── scripts/make-app.sh           # 打包与自签名脚本
│   ├── Sources/XFinder/              # 33 个源文件，14,171 行
│   │   ├── XFinderApp.swift          # 应用入口、菜单命令、快捷键
│   │   ├── WorkspaceModel.swift      # 窗口级模型 + 目录栏模型
│   │   ├── WorkspaceModel+Interactions.swift  # 拖放、打开方式、压缩解压
│   │   ├── WorkspaceView.swift       # 主界面容器与全局键盘事件
│   │   ├── PaneView.swift            # 目录栏、图标视图、标签页条
│   │   ├── OutlineFileListView.swift # AppKit 虚拟化列表视图 (NSOutlineView)
│   │   ├── ColumnBrowserView.swift   # Miller 分栏视图
│   │   ├── GalleryBrowserView.swift  # 画廊预览视图
│   │   ├── SidebarView.swift         # 原生侧边栏（收藏/分组/卷/标签）
│   │   ├── PathBar.swift             # 面包屑路径栏与同级目录浮层
│   │   ├── WorkspaceSheets.swift     # 检查器、冲突处理、快捷键指南
│   │   ├── InspectorPreviewView.swift# 实时预览（代码/图片/PDFKit/AVKit）
│   │   ├── DuplicateFinderSheet.swift# 三阶段重复文件扫描与清理
│   │   ├── QuickFilter.swift         # 多维快捷过滤芯片
│   │   ├── DiskUsageSheet.swift      # 目录空间占用分析器
│   │   ├── ArchiveBrowserSheet.swift # 归档内部只读浏览与单文件提取
│   │   ├── BatchRenameSheet.swift    # 批量重命名（正则/前后缀/编号）
│   │   ├── DirectoryComparison.swift # 目录比较与双向同步
│   │   ├── DropStack.swift           # 跨目录暂存篮
│   │   ├── QuickOpenSheet.swift      # 模糊检索快速打开面板
│   │   ├── ActivityLog.swift         # 操作活动日志
│   │   ├── WorkspacePresets.swift    # 命名工作区预设
│   │   ├── WorkspaceUndo.swift       # 撤销 / 重做操作栈
│   │   ├── FileService.swift         # 文件系统操作层与领域模型
│   │   ├── DirectoryWatcher.swift    # 目录变更监听
│   │   ├── GitService.swift          # 实时 Git 仓库状态
│   │   ├── SpotlightTagQuery.swift   # Spotlight 作用域与标签查询
│   │   ├── ThumbnailCache.swift      # QuickLookThumbnailing 缓存
│   │   ├── AppKitBridges.swift       # Quick Look 与 AppKit 桥接
│   │   ├── WindowToolbar.swift       # NSToolbar 桥接
│   │   ├── ViewOptions.swift         # 视图选项与 Finder 标签编辑
│   │   ├── Localization.swift        # 中英双语实时切换
│   │   └── UpdateChecker.swift       # GitHub Release 版本检查
│   └── Tests/                        # 14 个测试文件，2,237 行
├── book/                             # 本书
└── docs/                             # 验收方案与 Finder 逆向笔记
```

代码规模：生产代码 **14,171 行 / 33 个文件**，测试 **2,237 行 / 14 个文件**（对应 `v0.6.2`）。

## 目录

### 第一部分 语言基础

| 章 | 标题 | 核心问题 |
|---|---|---|
| [第 1 章](01-hello-swift.md) | 从零到 `swift build` | Swift 的类型系统为什么这么设计？值类型和引用类型怎么选？ |
| [第 2 章](02-optionals.md) | 可选值：Swift 的核心张力 | `nil` 到底意味着什么？为什么不用异常？ |
| [第 3 章](03-closures.md) | 闭包、函数与高阶抽象 | Swift 的函数是一等公民到什么程度？ |
| [第 4 章](04-protocols.md) | 协议：Swift 的抽象基石 | 没有继承树，怎么做多态？ |
| [第 5 章](05-errors.md) | 错误处理与 `Result` | 什么时候该抛错，什么时候该返回 `Result`？ |

### 第二部分 并发与性能

| 章 | 标题 | 核心问题 |
|---|---|---|
| [第 6 章](06-concurrency.md) | 结构化并发 | `async`/`await` 之后，代码该放在哪根线程上？ |
| [第 7 章](07-actors.md) | 隔离与 Sendable | `@MainActor` 到底解决了什么并发问题？ |
| [第 8 章](08-performance.md) | 性能：让 10,000 项不冻结界面 | 什么该放后台？什么时候该复制数据？ |

### 第三部分 macOS 应用开发

| 章 | 标题 | 核心问题 |
|---|---|---|
| [第 9 章](09-swiftui.md) | SwiftUI 入门与心智模型 | `View` 不是视图，是什么？ |
| [第 10 章](10-observation.md) | 状态管理与视图失效 | 一次 `@Published` 变更，到底让多少 UI 重算了？ |
| [第 11 章](11-appkit-bridge.md) | 与 AppKit 混合 | SwiftUI 做不到的事，该怎么补？ |
| [第 12 章](12-menus-toolbar.md) | 菜单、工具栏与系统集成 | 为什么菜单应该交给系统？ |
| [第 13 章](13-filesystem.md) | 文件系统编程 | 安全地移动、删除、避免数据丢失 |
| [第 14 章](14-packaging.md) | 打包、签名与分发 | 一个 `.app` 是怎么来的？ |

### 第四部分 工程实践

| 章 | 标题 | 核心问题 |
|---|---|---|
| [第 15 章](15-testing.md) | 测试：可测性与可测的代码 | 为什么有些代码就是很难测？ |
| [第 16 章](16-architecture.md) | 架构：分层与边界 | 4,779 行代码该怎么组织？ |
| [第 17 章](17-review.md) | 代码审查实战 | 怎么在 review 里发现真问题？ |
| [第 18 章](18-roadmap.md) | 持续演进 | 一个小项目怎么活下去？ |

### 附录

- [附录 A](appendix-a-syntax.md) —— Swift 语法速查表（一页纸）
- [附录 B](appendix-b-troubleshooting.md) —— 常见错误与解决方案
- [附录 C](appendix-c-project-map.md) —— xfinder 项目结构与文件索引

## 阅读方式

**如果你完全没写过 Swift**：从第 1 章顺序读到第 8 章，然后按需跳读第三部分。

**如果你会 Swift，想学 macOS 开发**：直接从第 9 章开始，但第 6、7 章（并发与隔离）建议读，这正是 Swift 与其他语言差别最大的地方。

**如果你在做代码审查或重构**：第 15–18 章是为你写的。

## 环境

本书所有代码和测量都基于：

- macOS 13+（开发机为 macOS 27.2）
- Swift 5.9 语言模式（工具链为 Swift 6.4.4 / Xcode 27.3）
- SwiftUI + AppKit + QuickLookUI + QuickLookThumbnailing + PDFKit + AVKit + CryptoKit，无第三方依赖

## 关于代码引用

所有 xfinder 代码引用都标注了 `文件路径:行号`。行号已同步对齐到最新 commit `79fcd5f`（**v0.6.2**），并经脚本逐行核验。如果你在后续提交中发现轻微漂移，以文件内容与符号名为准。

## 许可

本书正文采用 CC BY-NC-SA 4.0，代码片段沿用 xfinder 项目的 MIT 许可证。
