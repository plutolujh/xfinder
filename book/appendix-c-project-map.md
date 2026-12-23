# 附录 C：xfinder 项目结构与文件索引

一份 xfinder 全貌地图（对齐 **`v0.6.2` / commit `79fcd5f`**）。记录每个源文件的职责、行数、核心符号，以及它们在本书中的对应章节。

---

## 目录结构

```
xfinder/
├── macos/                       # 应用本体
│   ├── Package.swift            # SwiftPM 配置（零第三方依赖）
│   ├── Info.plist               # App Bundle 元数据（en / zh-Hans）
│   ├── Resources/
│   │   └── AppIcon.icns         # 应用图标
│   ├── scripts/
│   │   └── make-app.sh          # Release 构建、打包与自签名脚本
│   ├── Sources/XFinder/         # 33 个源文件，14,171 行
│   └── Tests/                   # 14 个测试文件，2,237 行
├── book/                        # 本书
└── docs/                        # 验收测试计划与设计文档
```

**总规模**：33 个源文件 **14,171 行** + 14 个测试文件 **2,237 行** = **16,408 行**。

---

## 一、应用入口与核心状态层

| 文件 | 行数 | 核心职责 | 对应章节 |
|---|---:|---|---|
| `XFinderApp.swift` | 298 | `@main` 入口、`WindowGroup`、菜单命令、Finder 前往快捷键、`About` 与更新检查 | [12](12-menus-toolbar.md)、[14](14-packaging.md) |
| `WorkspaceModel.swift` | 2,139 | `PaneModel` 与 `WorkspaceModel` 状态中心：多栏标签页、排序筛选、传输编排、剪贴板 `⌘V`/`⌥⌘V`、异步文件夹体积 | [6](06-concurrency.md)、[8](08-performance.md)、[10](10-observation.md)、[16](16-architecture.md) |
| `WorkspaceModel+Interactions.swift` | 294 | 文件打开方式、复制副本、制作替身、压缩/解压、终端打开与内部/外部拖放处理 | [11](11-appkit-bridge.md)、[13](13-filesystem.md) |
| `WorkspaceUndo.swift` | 186 | 可撤销/重做操作栈（重命名、批量重命名、移动、新建、复制副本、替身、移到废纸篓） | [5](05-errors.md)、[13](13-filesystem.md) |
| `WorkspacePresets.swift` | 144 | 命名工作区预设的序列化存储与一键恢复 | [4](04-protocols.md)、[16](16-architecture.md) |
| `Localization.swift` | 432 | 中英双语实时切换引擎（`AppLanguage`、`AppLocalization`、`L(...)`） | [4](04-protocols.md)、[10](10-observation.md) |

---

## 二、主界面与四种原生浏览视图

| 文件 | 行数 | 核心职责 | 对应章节 |
|---|---:|---|---|
| `WorkspaceView.swift` | 264 | 根窗口容器、多栏 `HSplitView`/`VSplitView` 切换与全局键盘快捷键分发 | [9](09-swiftui.md)、[11](11-appkit-bridge.md) |
| `PaneView.swift` | 845 | 单个目录栏容器、标签页条、图标网格视图（`24–256 pt`）、快捷过滤条与废纸篓操作栏 | [9](09-swiftui.md)、[10](10-observation.md) |
| `OutlineFileListView.swift` | 1,163 | 基于 AppKit `NSOutlineView` 的虚拟化列表视图：60fps 图标缩放（`14–48 pt`）、`→`/`←` 展开折叠、右键菜单、Finder 对齐拖放与 `FileDragPasteboardWriter`（微信/外部应用拖拽） | [8](08-performance.md)、[11](11-appkit-bridge.md) |
| `ColumnBrowserView.swift` | 421 | Miller 多级横向分栏视图与右侧预览栏 | [9](09-swiftui.md) |
| `GalleryBrowserView.swift` | 172 | 画廊高清大图预览舞台与底部胶片条 | [9](09-swiftui.md) |
| `SidebarView.swift` | 964 | 侧边栏：收藏夹、自定义分组、已挂载卷、最近项目、Finder 彩色标签与拖放重排 | [9](09-swiftui.md)、[10](10-observation.md) |
| `PathBar.swift` | 375 | 顶部面包屑路径栏、路径编辑与自动补全、可搜索同级目录 `>` 浮层（`SiblingMenu`） | [9](09-swiftui.md)、[10](10-observation.md) |
| `WindowToolbar.swift` | 287 | AppKit `NSToolbar` 桥接：后退/前进历史菜单、撤销重做、视图切换、图标大小滑块与分享 | [12](12-menus-toolbar.md) |
| `AppKitBridges.swift` | 424 | Quick Look 面板桥接（`QLPreviewPanel`）、`EditableField` 与自定义键盘事件监听 | [11](11-appkit-bridge.md) |

---

## 三、检查器、效率工具与弹窗面板

| 文件 | 行数 | 核心职责 | 对应章节 |
|---|---:|---|---|
| `WorkspaceSheets.swift` | 697 | 右侧检查器（`InspectorView`）、传输冲突面板（`ConflictSheet`）、可搜索双栏快捷键指南（`ShortcutsSheet`） | [5](05-errors.md)、[9](09-swiftui.md) |
| `InspectorPreviewView.swift` | 255 | 检查器实时内联预览：代码/日志滚动阅读、图片像素分辨率、`PDFKit` 翻页、`AVKit` 音视频播放 | [6](06-concurrency.md)、[11](11-appkit-bridge.md) |
| `DuplicateFinderSheet.swift` | 355 | 三阶段重复文件扫描器（大小分桶 → 4 KB 哈希 → 完整 SHA-256）与智能勾选清理 | [6](06-concurrency.md)、[8](08-performance.md) |
| `QuickFilter.swift` | 145 | 多维快捷过滤芯片（类型 OR + 体积/时间 AND 纯内存瞬时过滤） | [3](03-closures.md)、[9](09-swiftui.md) |
| `DiskUsageSheet.swift` | 279 | 目录占用空间分析器（占比进度条、逐层下钻、直接移到废纸篓） | [6](06-concurrency.md)、[13](13-filesystem.md) |
| `ArchiveBrowserSheet.swift` | 300 | `.zip` / `.tar.*` 只读归档浏览与防 Zip-Slip 安全单文件提取 | [5](05-errors.md)、[13](13-filesystem.md) |
| `BatchRenameSheet.swift` | 243 | 批量重命名（文本/正则替换、添加前后缀、编号格式、实时冲突预览） | [5](05-errors.md)、[13](13-filesystem.md) |
| `DirectoryComparison.swift` | 351 | 双栏目录比对（大小 / 时间 / SHA-256）与单/双向同步引擎 | [6](06-concurrency.md)、[13](13-filesystem.md) |
| `DropStack.swift` | 235 | 跨目录暂存篮（收集、批量复制/移动/压缩、自动清理失效项） | [9](09-swiftui.md)、[10](10-observation.md) |
| `QuickOpenSheet.swift` | 358 | 模糊检索快速打开面板（收藏、最近、标签页、工作区预设、命令） | [3](03-closures.md)、[9](09-swiftui.md) |
| `ActivityLog.swift` | 238 | 传输、同步、重命名、归档与删除活动日志 | [10](10-observation.md) |
| `ViewOptions.swift` | 185 | 视图选项（`⌘J`，含文件夹大小计算开关）与 Finder 标签编辑器 | [9](09-swiftui.md)、[13](13-filesystem.md) |

---

## 四、文件系统与系统服务层

| 文件 | 行数 | 核心职责 | 对应章节 |
|---|---:|---|---|
| `FileService.swift` | 1,453 | 领域模型（`FileEntry`、`Place`、`FileError`、`FinderTag`）与全部文件系统操作（枚举、传输、冲突策略、重命名、废纸篓、压缩解压、SHA-256） | [1](01-hello-swift.md)、[4](04-protocols.md)、[5](05-errors.md)、[13](13-filesystem.md) |
| `DirectoryWatcher.swift` | 83 | 基于 `DispatchSourceFileSystemObject` 的目录变更实时监听 | [6](06-concurrency.md)、[13](13-filesystem.md) |
| `GitService.swift` | 151 | 异步 `git status --porcelain=v2 --branch` 解析与可取消子进程 | [6](06-concurrency.md)、[7](07-actors.md) |
| `SpotlightTagQuery.swift` | 293 | 基于 `mdfind -onlyin` 的作用域搜索与 Finder 标签查询 | [6](06-concurrency.md)、[13](13-filesystem.md) |
| `ThumbnailCache.swift` | 79 | 基于 `QLThumbnailGenerator` + `NSCache` 的真实内容缩略图缓存 | [8](08-performance.md)、[11](11-appkit-bridge.md) |
| `UpdateChecker.swift` | 63 | GitHub Releases API 版本检查与语义化版本比较 | [5](05-errors.md)、[14](14-packaging.md) |

---

## 五、测试套件（14 个文件，2,237 行）

| 测试文件 | 行数 | 验证内容 |
|---|---:|---|
| `FileTransferTests.swift` | 226 | 同目录静默忽略、同目录拷贝自动副本、5 种冲突策略、目录合并、取消与进度回调 |
| `FinderParityTests.swift` | 70 | `⌥⌘V` 粘贴移动与撤销、剪贴板文件检测、列表展开折叠请求、多标签 `⌘W` 关闭 |
| `Wave2SurpassTests.swift` | 378 | 归档安全提取、空间分析、Git 解析、工作区预设、本地化、检查器预览分类、三阶段查重、快捷过滤芯片、异步文件夹大小 |
| `SidebarTests.swift` | 468 | 侧边栏收藏/分组持久化、拖放重排与边界条件 |
| `Tier1WorkflowTests.swift` | 173 | 暂存篮、活动日志、快速打开与同步浏览工作流 |
| `DirectoryWatcherAndSelectionTests.swift` | 149 | 目录监听回调与多选范围逻辑 |
| `P1FeaturesTests.swift` | 147 | 撤销重做栈、批量重命名两阶段防碰撞、即打即选与 Spotlight 查询 |
| `P2FeaturesTests.swift` | 142 | 分栏/画廊交互与高阶工作流 |
| `PerformanceTests.swift` | 141 | 布局持久化与大目录性能基准 |
| `RealHierarchyClickTests.swift` | 112 | 真实视图层级点击测试 |
| `PathBarLayoutTests.swift` | 96 | 路径栏选中/编辑态高度零抖动不变量验证 |
| `P0FeaturesTests.swift` | 79 | 缩略图缓存、复制副本、替身与标签切换 |
| `ClickTimingTests.swift` | 35 | 单击/双击计时与防误触 |
| `UpdateCheckerTests.swift` | 21 | 语义化版本字符串比较 |
