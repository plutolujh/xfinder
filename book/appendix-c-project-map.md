# 附录 C：xfinder 项目结构与文件索引

一份 xfinder 全貌的地图。每个源文件的职责、关键类型、关键函数，以及它们在本书中的对应章节。

---

## 目录结构

```
xfinder/
├── macos/                       # 应用本体
│   ├── Package.swift            # SwiftPM 配置
│   ├── Info.plist               # App Bundle 元数据
│   ├── Resources/
│   │   └── AppIcon.icns         # 应用图标
│   ├── scripts/
│   │   └── make-app.sh          # 打包脚本
│   ├── Sources/XFinder/         # 9 个源文件，4,779 行
│   └── Tests/                   # 7 个测试文件，817 行
├── book/                        # 本书
└── docs/
    └── acceptance-test-plan.md  # 验收测试计划
```

**总规模**：9 个源文件 4,779 行 + 7 个测试文件 817 行 = 5,596 行。

---

## 源文件索引

### `XFinderApp.swift`（205 行）

**职责**：应用入口、菜单栏、About 面板、更新检查。

| 元素 | 行号 | 说明 |
|---|---|---|
| `XFinderApp` | 4-15 | `@main @MainActor struct`，`WindowGroup` + `.commands` |
| `WorkspaceWindow` | 17-29 | `@StateObject` 创建 `WorkspaceModel`，`.environmentObject` + `.focusedSceneObject` |
| `XFinderCommands` | 31-138 | 全部菜单定义，`@FocusedObject` 取当前窗口模型 |
| `showAboutPanel()` | 140-169 | `NSApp.orderFrontStandardAboutPanel` |
| `checkForUpdates()` | 171-196 | `UpdateChecker` + `NSAlert` |

**书中章节**：[12](12-menus-toolbar.md)、[14](14-packaging.md)

---

### `WorkspaceModel.swift`（1,149 行）— 核心文件

**职责**：整个应用的数据中心与编排者。

| 元素 | 行号 | 说明 |
|---|---|---|
| `SavedPane` / `SavedWorkspace` | 5-25 | 持久化的窗口布局模型（`Codable`） |
| `PaneModel` | 28-321 | 单个目录栏的状态（`@MainActor ObservableObject`） |
| `WorkspaceModel` | 324-1120 | 工作区状态（`@MainActor ObservableObject`） |
| `attach(_:)` | 767-773 | 绑定 pane 回调，手动 `objectWillChange.send()` |
| `transfer(...)` | 828-854 | 传输编排，`catch FileError.conflict` |
| `save()` | 1089-1114 | 工作区布局持久化（JSON 编码） |
| `TransferTarget` | 1122-1127 | 拖拽传输的数据载荷 |
| `DirectoryContents` | 1129-1133 | 后台读取结果 |
| `ConflictRequest` | 1135-1141 | 冲突面板的数据载荷 |

**`PaneModel` 的 23 个 `@Published` 属性**（30-64）：`url`、`entries`、`selection`、`filterFocus`、`filter`、`searchHits`、`showHidden`、`sortKey`、`sortAscending`、`view`、`iconSize`、`compactRows`、`dateColumnWidth`、`sizeColumnWidth`、`error`、`loading`、`editingPath`、`editText`、`renaming`、`renameText`、`visible`、`freeSpace`、`breadcrumb`。

**四个并发任务**（69-72）：`readTask`、`searchTask`、`sortTask`、`filterTask`。

**书中章节**：[6](06-concurrency.md)、[8](08-performance.md)、[10](10-observation.md)、[16](16-architecture.md)

---

### `WorkspaceView.swift`（1,951 行）— 最大文件

**职责**：全部 SwiftUI 界面。

| 元素 | 行号 | 说明 |
|---|---|---|
| `WorkspaceView` | 7-153 | 根视图，`body` 在 11-35 |
| `directoryPanes` | 80-109 | `GeometryReader` + `ScrollViewReader` 的多栏布局 workaround |
| `PreviewPanelView` | 188-221 | Quick Look 的 AppKit 桥接（`NSView` + `QLPreviewPanelDataSource`） |
| `QuickLookPreviewHost` | 156-186 | 把 `PreviewPanelView` 包成 `NSViewRepresentable` |
| `EventView` | 236-256 | 监听窗口事件的 `NSView` 子类 |
| `SidebarView` | 279-718 | 侧栏，`ForEach(model.sidebarSectionOrder)` |
| `PaneView` | 915-1129 | 单个目录栏 |
| `listBody` / `iconGrid` | 996 / 1047 | `List` 和 `LazyVGrid` 两种视图模式 |
| `FileRow` | 1203-1299 | 列表行，观察整个 `PaneModel` |
| `PathBar` | 1368-1548 | 底部路径栏，含路径补全防抖 |
| `StatusBar` | 1635-1669 | 底部状态栏 |
| `ConflictSheet` | 1761-1792 | 冲突面板，5 个策略按钮 |
| `extension WorkspaceModel` | 1794-1919 | SwiftUI 视图上的模型扩展（`openTerminal` 在 1845） |

**书中章节**：[9](09-swiftui.md)、[11](11-appkit-bridge.md)、[13](13-filesystem.md)

---

### `FileService.swift`（838 行）

**职责**：所有文件系统操作 + 领域模型类型。

**服务函数**：

| 函数 | 行号 | 说明 |
|---|---|---|
| `favorites()` | 287 | 读取收藏夹（返回 `[Place]`） |
| `volumes()` | 298 | 枚举已挂载卷 |
| `recents()` | 327 | 最近项目 |
| `tagGroups()` | 346 | 读取全部 Finder 标签（`async`） |
| `tagGroups(from:)` | 364 | 从 xattr 原始字符串解析标签分组 |
| `fallbackTagResources()` | 379 | Spotlight 不可用时的降级 |
| `tagResourceNames(for:fallback:)` | 400 | 读 xattr 原始字符串 |
| `taggedItems(_:)` | 415 | 按标签找文件（`async`） |
| `list(_:)` | 467 | 读目录（核心） |
| `makeEntry(item:values:)` | 515-541 | 构造 `FileEntry`（与 `list` 重复） |
| `kindLabel(name:isDirectory:isLink:system:)` | 543 | 文件类型标签（`name` 参数未使用） |
| `pathInput(_:)` | 551 | 路径输入解析 |
| `resolveInput(_:base:)` | 564 | 解析用户输入为 `(directory:selected:)` |
| `displayName(for:)` | 584 | 显示名 |
| `breadcrumb(for:)` | 591 | 面包屑 |
| `siblings(of:)` | 601 | 同级条目（返回 `[Place]`） |
| `complete(prefix:base:)` | 614 | 路径补全 |
| `transferInBackground(...)` | 628 | 异步传输包装 |
| `transfer(...)` | 652 | **传输核心（5 种冲突策略）** |
| `createFolder(in:)` | 728 | 新建文件夹 |
| `createFile(in:)` | 735 | 新建文件 |
| `rename(_:to:)` | 742 | 重命名 |
| `trash(_:)` | 755 | 废弃 |
| `search(root:query:)` | 761 | 递归搜索 |
| `freeSpace(at:)` | 791 | 剩余空间 |
| `isReadOnly(_:)` | 797 | **死代码，未被调用** |
| `uniqueName(in:name:)` | 802 | 生成唯一文件名（参数名 `in dir:`） |
| `isInside(_:of:)` | 820 | 路径包含判断（应为 `private`） |

**领域模型类型**（`FileService.swift:18-280`）：

| 类型 | 行号 | 遵循协议 |
|---|---|---|
| `FileEntry` | 18-30 | `Identifiable, Hashable, Sendable` |
| `VolumeInfo` | 32-41 | `Identifiable, Hashable, Sendable` |
| `Place` | 43-47 | `Identifiable, Hashable, Sendable` |
| `SidebarFavorite` | 49-63 | `Codable, Hashable, Identifiable, Sendable` |
| `SidebarSection` | 65-81 | `Codable, Hashable, Identifiable, Sendable` |
| `SidebarLocation` | 83-138 | `String, CaseIterable, Identifiable, Sendable` |
| `SidebarPreferences` | 140-169 | `Codable, Sendable` |
| `TaggedItems` / `TagGroupsResult` | 171-181 | `Sendable` |
| `TagGroup` | 183-188 | `Identifiable, Hashable, Sendable` |
| `TagColor` | 190-216 | `String, Hashable, Sendable, CaseIterable` |
| `FinderTag` | 218-252 | `Hashable, Sendable` |
| `NameConflict` | 254-260 | `Identifiable, Hashable, Sendable` |
| `FileError` | 262-280 | `LocalizedError` |

**已知问题**：`FinderTag.init(resourceName:)`（227-247）解析无色标签错误；`rename`（748）误拒 case-only 重命名；`trash`（755-759）非原子。

**书中章节**：[4](04-protocols.md)、[5](05-errors.md)、[13](13-filesystem.md)、[17](17-review.md)

---

### `DirectoryComparison.swift`（130 行）— 最干净的文件

**职责**：两个目录的递归比较。

| 元素 | 行号 | 说明 |
|---|---|---|
| `ComparisonRequest` | 4-9 | 比较请求 |
| `ComparisonRow` | 11-21 | 比较结果行，内嵌 `Difference` 枚举 |
| `extension FileService { compareDirectories }` | 23-73 | **协议/扩展设计的范例** |
| `directorySnapshot(...)` | ~45-75 | 目录快照，`errorHandler` 累积错误 |
| `DirectoryComparison` | 75-130 | 比较结果视图 |
| `.task { ... }` 块 | 116-128 | 正确的 `withTaskCancellationHandler` 用法 |

**正面教材**：小、职责清晰、正确处理取消、`Task.checkCancellation()` 在热循环里。

**书中章节**：[4](04-protocols.md)、[5](05-errors.md)

---

### `ViewOptions.swift`（133 行）

**职责**：视图选项面板 + 标签编辑。

| 元素 | 行号 | 说明 |
|---|---|---|
| `ViewOptions` | 5-44 | 视图选项面板（图标大小、列宽等） |
| `TagEdit` | 46-51 | 标签编辑模型（**应该挪到 Models 文件**） |
| `TagsSheet` | 53-133 | 标签批量设置面板 |
| `TagsSheet.apply()` | 92-132 | `Result { }` 包装的异步标签写入 |

**已知问题**：`apply()`（100-102）透传原始 xattr 字符串，导致标签往返损坏。

**书中章节**：[5](05-errors.md)、[17](17-review.md)

---

### `WindowToolbar.swift`（210 行）

**职责**：窗口顶部工具栏（SwiftUI 视图 + 命令式 AppKit 调用）。

**书中章节**：[11](11-appkit-bridge.md)、[12](12-menus-toolbar.md)

---

### `SpotlightTagQuery.swift`（100 行）

**职责**：用 `mdfind` 子进程查询 Spotlight 标签。

| 元素 | 说明 |
|---|---|
| `SpotlightTagQueryError` | 干净的错误枚举 |
| `queryURLs(...)` | 构造 `mdfind` 查询并解析输出 |
| `runMdfind(...)` | 子进程执行 + 15 秒超时 + 轮询 |
| `allTagResources()` | `kMDItemUserTags == "*"` 全量查询 |

**已知问题**：`Thread.sleep` 轮询会占住协作线程；`Data(contentsOf:)` 无上限加载。

**书中章节**：[6](06-concurrency.md)、[7](07-actors.md)

---

### `UpdateChecker.swift`（63 行）

**职责**：GitHub Releases API 更新检查。

| 元素 | 行号 | 说明 |
|---|---|---|
| `GitHubRelease` | 3-11 | `Decodable` 结构体，含 `CodingKeys` 映射 snake_case |
| `UpdateChecker` | 13-49 | 主逻辑（一个 `enum` 当命名空间用） |
| `latestReleaseURL` | 14-16 | **强制解包 `!`** |
| `latestRelease()` | 18-34 | 网络请求 + host/scheme 校验 |
| `isNewerVersion(_:than:)` | 36-41 | 版本比较（预-release 误判风险） |
| `normalizedVersion(_:)` | 43-48 | 剥掉 `v` 前缀 |
| `UpdateCheckerError` | 51-63 | `LocalizedError` 枚举（`private`） |

**正面教材**：错误枚举干净、响应 host/scheme 校验到位、有单元测试。

**书中章节**：[5](05-errors.md)、[14](14-packaging.md)

---

## 测试文件索引

| 文件 | 行数 | 覆盖内容 | 状态 |
|---|---|---|---|
| `FileTransferTests.swift` | 51 | 传输、冲突策略、移入自身守卫 | ✅ 通过 |
| `UpdateCheckerTests.swift` | 21 | 版本比较逻辑 | ✅ 通过 |
| `PerformanceTests.swift` | 98 | 10,000 文件过滤响应 | ✅ 通过 |
| `SidebarTests.swift` | 436 | 侧栏收藏、卷、最近项目 | ✅ 通过 |
| `ClickTimingTests.swift` | 35 | 点击时序 | ✅ 通过 |
| `RealHierarchyClickTests.swift` | 80 | UI 点击交互 | ❌ **signal 11 崩溃，需 `--skip`** |

运行：`swift test --skip RealHierarchyClickTests` → 24 个测试通过。

**书中章节**：[15](15-testing.md)

---

## 关键 UserDefaults 键

| 键 | 用途 | 位置 |
|---|---|---|
| `xfinder.sidebar.preferences` | 侧栏布局与收藏（JSON） | `SidebarPreferences` |
| `xfinder.workspace` | 工作区布局（JSON） | `WorkspaceModel.save()` |
| `xfinder.defaultView` | 默认视图模式（"list"/"icon"） | WorkspaceModel.swift:83 |
| `xfinder.defaultIconSize` | 默认图标大小 | WorkspaceModel.swift |

**书中章节**：[14](14-packaging.md)

---

## 核心类型关系图

```
XFinderApp (@main, @MainActor)
└── WorkspaceWindow
    ├── @StateObject WorkspaceModel ──── @EnvironmentObject 注入
    │   ├── panes: [PaneModel]
    │   ├── sidebarFavorites / sidebarSections / places / volumes
    │   ├── transferLabel / conflict / cut / clipboardChange
    │   └── save() / load() → UserDefaults
    │
    └── WorkspaceView
        ├── SidebarView
        ├── directoryPanes (GeometryReader + ScrollViewReader)
        │   └── PaneView (@ObservedObject PaneModel)
        │       ├── listBody (List + ForEach + FileRow)
        │       └── iconGrid (LazyVGrid)
        ├── InspectorView
        ├── StatusBar
        ├── PathBar
        └── sheets: ConflictSheet / TagsSheet / DirectoryComparison / ...
```

**依赖方向**：视图 → 模型 → 服务。**没有反向依赖**（服务层不引用任何 SwiftUI 类型）。

---

## 本书引用行号速查

书中频繁引用的位置，按出现频率排序：

| 位置 | 内容 | 出现在 |
|---|---|---|
| `WorkspaceModel.swift:217-242` | `reload()` 异步读取 | 6, 8, 10, 17 |
| `WorkspaceModel.swift:245-257` | `search()` 搜索编排 | 3, 6, 7 |
| `WorkspaceModel.swift:117-141` | `sortEntries()` 500-item 阈值 | 3, 8, 17 |
| `WorkspaceModel.swift:162-186` | `filterEntries()` | 3, 8, 10 |
| `WorkspaceModel.swift:828-854` | `transfer()` 冲突捕获 | 5, 13, 17 |
| `WorkspaceModel.swift:1089-1114` | `save()` JSON 编码 | 8, 10 |
| `WorkspaceModel.swift:767-773` | `attach()` 手动失效 | 10, 16 |
| `FileService.swift:652-726` | `transfer()` 5 种策略 | 5, 13, 16 |
| `FileService.swift:227-247` | `FinderTag` 解析 | 17 |
| `FileService.swift:262-280` | `FileError` 定义 | 1, 4, 5 |
| `WorkspaceView.swift:11-35` | `WorkspaceView.body` | 9, 11 |
| `WorkspaceView.swift:80-109` | `directoryPanes` workaround | 9, 16 |
| `WorkspaceView.swift:1203-1270` | `FileRow` | 9, 10, 16 |
| `XFinderApp.swift:31-138` | `XFinderCommands` 菜单 | 12 |

---

## 从哪里开始读代码

如果你是第一次看 xfinder 的源码，建议这个顺序：

1. **`XFinderApp.swift`**（205 行）— 入口、菜单、生命周期。
2. **`WorkspaceModel.swift` 的 `PaneModel`**（28-320 行）— 核心状态模型。
3. **`WorkspaceView.swift` 的 `WorkspaceView.body`**（11-35 行）— 界面骨架。
4. **`FileService.swift` 的 `list` 和 `transfer`**（467-541、652-726 行）— 核心功能。
5. **`WorkspaceModel.reload()`**（212-242 行）— 看数据怎么从磁盘流到界面。
6. **`FileService.transfer` → `WorkspaceModel.transfer` → `ConflictSheet`** — 看一个完整功能的端到端链路。

读完这 6 处，你就掌握了 xfinder 的 80%。
