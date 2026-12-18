# Finder.app 逆向分析笔记（REA 提取）

> 目的：拆解 macOS「访达」在**细节处理**上的做法，提炼可迁移到 xfinder 的机制。
>
> 方法：用 REA（`~/rea`，`rea-agents` v6.4.0）的 `native-macos` provider 对
> `/System/Library/CoreServices/Finder.app` 做静态结构提取。未安装 Ghidra/Hopper/IDA，
> 因此**没有反编译到函数体**，本文所有结论均来自 **Mach-O 元数据 + ObjC 运行时结构**，
> 属于「结构级事实」，不是「实现级事实」。

## 0. 提取到的数据量

| 项目 | 数量 |
|---|---|
| ObjC 类（解码 / 全量类名） | 711 / 1077 |
| ObjC 方法实现 | 5,038 |
| 不同选择器 | 3,373 |
| ObjC 实例变量 | 1,193（覆盖 204 个类） |
| ObjC 协议 | 201 |
| NIB 视图 | 77 |
| Mach-O 架构 | arm64e + arm64e.x1（universal） |

覆盖度限制（REA 自报）：`objc_class_method_ivar_metadata` 与
`binary_relative_pointers` 两项仍是 `partial`（撞到 20,000 记录上限）；
`swift_*` 系列为 `unsupported`（本 reader 不解 Swift 泛型/韧性元数据）。

命令记录：

```bash
cd ~/rea
node scripts/rea.mjs list-architectures /System/Library/CoreServices/Finder.app --format json
node scripts/rea.mjs inspect-macho          /System/Library/CoreServices/Finder.app --format json
node scripts/rea.mjs inspect-plist          /System/Library/CoreServices/Finder.app --format json
node scripts/rea.mjs inspect-signature      /System/Library/CoreServices/Finder.app --format json
node scripts/rea.mjs inspect-native-dispatch-metadata \
    /System/Library/CoreServices/Finder.app --format json --max-records 20000
```

## 1. 整体形态

- **语言**：Objective-C++。`NSPrincipalClass = TApplication`（不是 `NSApplication`），
  大量 `T` 前缀的 C++ 类。
- **架构**：universal binary，arm64e + arm64e.x1 两个 slice（Apple Silicon 指针认证变体）。
- **构建**：`DTSDKName = macosx27.2.internal`，minimum OS 随主版本浮动。
- **依赖**：AppKit / Foundation / CoreServices / CoreGraphics / CloudKit / iCloud 相关框架。
- **私有 API 面极大**：签名 entitlements 里有 `com.apple.private.*` 几十项
  （fileprovider、apfs.get-graft-info、CloudSharing.SPI、AirDrop discovery 等），
  说明它直接下沉到系统私有框架，而不是只走公开 API。

### 1.1 类的组织方式

1,077 个类名按前缀聚类，前 40 组：

| 前缀 | 数量 | 含义 |
|---|---|---|
| `T_Property*` | 123 | **属性/元数据系统**（最大的一块） |
| `T_Air*` | 36 | AirDrop |
| `T_Desktop*` | 29 | 桌面 |
| `T_Info*` | 26 | 检视器（Get Info） |
| `T_List*` | 22 | 列表视图 |
| `T_Icon*` | 18 | 图标视图 |
| `T_Column*` | 18 | 分栏视图 |
| `T_Browser*` | 18 | 浏览器窗口 |
| `T_Tag*`/`T_Tags*`/`T_Tagging*` | 38 | 标签 |
| `T_Privs*` | 17 | 权限/共享 |
| `T_Shrink*` | 11 | 文本收缩适配 |
| `T_Quick*` | 11 | 快速查看 |

**关键观察**：`T_Property*` 独占 123 个类（~11%）。Finder 把「每个文件属性」
抽成独立的 extractor / applicator / controller 三件套，而不是在视图里堆 `if`。
这是它能同时支撑图标/列表/分栏/画廊四种视图的根本原因。

## 2. 值得学的细节机制

### 2.1 布局：网格吸附与占用图分离

`TGridLayoutController`（继承 `NSObject`）只做**纯计算**，不碰视图：

```
- anchorForIndex:
- nextMajorIndexFromIndex:
- snapIndexes:ofAnchorPointsToGrid:unique:
- findAvailableAnchorPoints:occupiedAnchorPoints:
- occupyGridSpots:
- _buildOccupiedGridMap:inIndexesToTryToSnap:outIndexesToSnap:outIndexesToPlace:
```

「找可用锚点」和「占用格子」是两个独立步骤 —— 拖拽时先算候选位置，
再提交占用。可迁移点：**把布局算法抽成无状态计算器**，视图层只喂数据、收结果。

### 2.2 拖拽：空间数据与属性计算分层

`TIconCollectionViewController`（163 个方法）里，拖拽相关方法被拆成三层：

| 层 | 选择器 | 职责 |
|---|---|---|
| 探测 | `determineSnapToGridStateForDrag` | 当前是否应吸附网格 |
| 空间计算 | `calculateSpatialData:draggingItem:forcePlace:` | 算出落点坐标 |
| 属性计算 | `calculatePropertiesWithDrop:forNode:withPasteboardItem:pbItemIndex:inPropertyList:forcePlace:applyNow:` | 算出目标项的**属性变化** |
| 提交 | `finishSnapToGrid:dropTargetView:` / `performDragOperation:dropTargetView:` | 真正落地 |

注意 `forcePlace:` / `applyNow:` 这类参数：**先算后用，两阶段**。
`applyNow:` 为 NO 时只预演，不写入。这避免了「拖到一半就把文件改了」。

可迁移点：xfinder 当前的 `acceptDrop` 是直接执行，建议拆成
`计算落点 → 展示预览 → 确认后执行`。

### 2.3 标题重叠处理

```
- updateNodesWithOverlappedTitles
```
外加 ivar `_nodesWithOverlappingTitles`（`TFENodeVector`）。
图标视图里标题可能重叠（free-form 布局），Finder 显式追踪**哪些节点标题重叠**，
再决定是否画重叠样式。ivars 里还有 `_isOverlappingTitle`、`_isTornDown`。

可迁移点：图标视图不是「渲染完就算」，而是有显式的**重叠态模型**。

### 2.4 失效与刷新：细粒度 invalidation

全量选择器里有一整套 `invalidate*` / `reload*` / `refresh*` 家族：

```
invalidateLayout / invalidateLayoutForNodes: / invalidateLayoutForIndexPaths:
invalidateInfoTextForKeyNodes:
invalidateThumbnailForKeyNodes:
invalidateEnableStates
reloadIconsInView
refreshContents / refreshToolbars / refreshPanel
deferredRetargetAndReloadForNode:
```

注意粒度层级：
- **按节点失效**（`ForKeyNodes:`）—— 属性文本、缩略图按 key 缓存失效
- **按索引路径失效**（`ForIndexPaths:`）—— 视图层失效
- **全局失效**（`invalidateLayout`）

`deferredRetargetAndReloadForNode:` 说明：**重定向 + 刷新是延迟合并的**，
不是每次改都立刻刷。这正是 SwiftUI 里 `.id()` 抖动、列表闪烁的根源。

可迁移点：xfinder 目前只有 `reload()` 全量刷新（`PaneModel.reload`），
没有按项失效的通道。

### 2.5 异步取数：NSOperation + 节点级合并

```
TPropertyAsyncExtractionOperation : NSOperation
  - initWithNodes:controller:
  - nodes
  - isForSameNodes:
  - description
  - main
```

`isForSameNodes:` 是关键：**判断两个异步操作是否针对同一批节点**，
用于合并/丢弃重复请求。批量提取属性的操作被建模成 `NSOperation`，
而不是散落的 completion handler。

`TRenameUndoRedoOperationDelegate` 里还有：

```
- asyncNodeOperation:subOperationStarted:
- asyncNodeOperation:subOperationCompleted:targetNode:
```

即异步取数有**开始/完成两段回调**，可以挂进度、可以在完成后定位到目标节点。

可迁移点：xfinder 的 `FileService.list` 是同步阻塞调用（`WorkspaceModel.reload` 里直接调），
目录大时会卡 UI；应改成带合并语义的异步取数。

### 2.6 观察者：可失效的绑定胶水

`TKeyValueObserverGlue`：

```
- initWithFunctor:observedObjects:observedKeyPath:
- initWithFunctorWithChange:observedObjects:observedKeyPath:
- invalidate
- observeValueForKeyPath:ofObject:change:context:
```

带 `invalidate` 的观察者 —— 生命周期显式管理，避免野回调。
配合 ivar `_firstResponderObserver`（`TKeyValueObserver`，内含 mutex）、
`_tabbedWindowsObserver`、`_titleBubbleViewHiddenBinder` 等。

Finder 还用 `TKeyValueBinder`（ivar 里可见 `{TKeyValueBinder="fReceiverObj"@"NSObject"...}`）
把「模型值 → 视图属性」做成声明式绑定。

可迁移点：xfinder 用 SwiftUI 的 `ObservableObject` + `@Published`，
等价能力已有；但 Finder 额外做了 **binder 可失效** 与 **first-responser 观察**，
SwiftUI 需自己补（如 `.onChange` 的清理、`@FocusState` 管理）。

### 2.7 重命名：格式化 + 唯一性检查 + 撤销栈

`TBulkRenameController`（`NSWindowController`）：

```
- showWithSelection:browserViewController:
- setSelection:
- addStackViewWithFormatter:
- setCurrentFormatter:
- formatterChangedFrom:to:
- formatPathnameForNode:formatter:row:namesToUniqueCheck:
- formattedNamesFromSelection:
- updateFormattedNamesFromSelection
- bulkRenameComplete
- rename:
- cancel:
```

细节在 `formatPathnameForNode:formatter:row:namesToUniqueCheck:`：
**格式化与唯一性检查是同一步**，参数里直接带着「要检查的名字集合」。
重命名过程中输入变化会实时重算并预览（`updateFormattedNamesFromSelection`）。

撤销侧 `TRenameUndoRedoOperationDelegate`：

```
- setIsUndo:
- setNeedToReselectNode:
- configureNewName:forNode:isDisplayName:allowInteraction:
```

撤销后要**重新选中该节点**（`setNeedToReselectNode:`），
且区分「是不是撤销操作」（`setIsUndo:`）—— 撤销时不该再弹冲突对话框。

可迁移点：xfinder 的 `commitRename()`（`WorkspaceModel.swift:522`）是单条 rename，
没有批量格式化、没有撤销、没有撤销后的重新选中。

### 2.8 状态位：大量单字节 flag 存在 ivar 里

`TIconView`（46 个 ivar，170 个方法）里有一整段连续的 `B`（BOOL）：

```
_isTitleOnBottom / _showItemInfo / _isKeepArranged / _isSnapToGrid
_isUpdateLayoutControllerSuspended / _isUpdateLayoutControllerDirty
_isSnappingToGrid / _isDropTarget / _isDragItem / _isTitleEnabled
_isSubtitleEnabled / _isEditing / _isSpringBlinkingOff
_useActiveAppearance / _isOverlappingTitle / _isSelectionBordered
_titleDimmed / _isTornDown / _selected
```

这些**按内存连续排列**（offset 672–482 密集分布），说明是刻意打包的。
几个值得注意的模式：

- `Suspended` + `Dirty` **成对出现**（`_isUpdateLayoutControllerSuspended` /
  `_isUpdateLayoutControllerDirty`）—— 挂起期间的变更记为 dirty，解除挂起后统一重算。
- `_isTornDown` —— 显式的析构态，配合 `TNSWeakPtr` 弱引用避免复活。
- `_selected` 与 `_isSelectionBordered` 分开 —— 「逻辑选中」与「画选中边框」是两件事。

可迁移点：xfinder 是 SwiftUI，`@Published` 粒度较粗；
「suspended/dirty」这对模式在 SwiftUI 里对应 `.task` 取消 + 合并刷新。

### 2.9 弹簧动画与全屏：保存现场再恢复

`TBrowserWindowController`（32 个 ivar，226 个方法）：

```
_springAnchorScreenLocation   {CGPoint}
_springTrackingHandler        ^{OpaqueCoreDragHandler=}
_springRememberedFrame        {CGRect}
_springRememberedWindowWeWereBehind  q
_springCloseWhenDragLeavesWindow     B
_nonFullScreenWindowFrame     {CGRect}
_fullScreenWindowFrame        {CGRect}
_coverWindow                  @"NSWindow"
_fullScreenAnimationInfo      shared_ptr<TFullScreenAnimationInfo>
```

注意 `_springRememberedWindowWeWereBehind` —— 记的是 **window ID**（`q`），
恢复时用 ID 找回窗口。`_coverWindow` 是全屏时盖在上面的一个独立 `NSWindow`。

可迁移点：xfinder 用 SwiftUI 的 `.fullScreenCover`，
但 Finder 这种「记住自己在谁后面、恢复时精确回到原位」的细节，SwiftUI 抽象层给不了，
需要下沉到 `NSWindow` 手工控制。

### 2.10 进度状态：聚合器而非单一值

`TIconView` 里：

```
_progressStateAggregator  {TProgressStateAggregator="fCloudBadgePrevious"i"fCloudBadgeCurrent"i...}
```

另有一批选择器：

```
updateInlineProgressForIconView:node:
updateInlineProgressStatus:cancelHandler:
updateInlineProgressViewCancelHandler:
showOrHideResumeButtonToMatchProgress
```

**进度要能取消**（`cancelHandler`）、**下载完要能恢复**（resume button）、
且有 `Previous` / `Current` 两态做过渡（避免图标闪烁）。

可迁移点：xfinder 的 `transferInBackground` 是 async 函数，
但没有「可取消 + 可恢复」的状态模型。

## 3. 类层次速查（已解码部分）

```
TApplication                                       (NSPrincipalClass)
TBrowserWindowController : NSWindowController      226 methods
TIconCollectionViewController                      163 methods
TIconView                                         170 methods / 46 ivars
TBrowserContentViewController
TSidebarSplitViewController
TIconSelectionView
  ├─ TDesktopIconSelectionView
  └─ TGalleryIconSelectionView
TListNameCellView
  └─ TColumnCellView
TShrinkToFitTextView : TTextView
TShrinkToFitController
  └─ TTableViewShrinkToFitController
TPropertyColumnPreviewSmallIconController
  └─ TPropertyImageViewController
    └─ IPropertyValueController
TGridLayoutController : NSObject
  ├─ TViewGridLayoutController
  └─ TDesktopGridLayoutController
```

## 4. xfinder 差距清单

按影响排序（结合 `macos/Sources/XFinder/` 现状）：

| # | 机制 | Finder 做法 | xfinder 现状 | 建议 |
|---|---|---|---|---|
| 1 | **细粒度失效** | `invalidateXForKeyNodes:` / `ForIndexPaths:` / 全局三级 | `PaneModel.reload()` 全量刷新（`WorkspaceModel.swift:151`） | 引入按条目 key 的失效通道，避免大目录全量重建 |
| 2 | **异步取数合并** | `TPropertyAsyncExtractionOperation` + `isForSameNodes:` | `FileService.list` 同步阻塞（`FileService.swift:120`） | 改 async + 节点集合比对去重，避免连点导航时重复读盘 |
| 3 | **拖拽两阶段** | 空间计算 / 属性计算 / 提交三层，`applyNow:` | `acceptDrop` 直接执行（`WorkspaceView.swift:1035`） | 拆分「算落点 → 预览 → 执行」 |
| 4 | **批量重命名 + 撤销** | 格式化器链 + 唯一性检查 + 撤销栈 + 撤销后重选 | 单条 `commitRename()`（`WorkspaceModel.swift:522`） | 至少补：重命名可撤销、撤销后恢复选中 |
| 5 | **布局计算外置** | `TGridLayoutController` 纯计算 | 布局散在 SwiftUI 布局里 | 抽出可单测的网格计算器（图标视图 + 网格吸附） |
| 6 | **可取消进度** | `cancelHandler` + resume button + 前后两态 | `transferInBackground` 不可取消 | 传输可取消、可恢复，图标位显示进度 |
| 7 | **窗口现场保存** | 记住 window ID / 前后顺序 | SwiftUI `.fullScreenCover` 托管 | 需要时下沉到 `NSWindow` |
| 8 | **观察者生命周期** | `TKeyValueObserverGlue.invalidate` | SwiftUI `@Published` 自动管理 | 显式补齐清理，避免失效回调 |

## 5. 尚未取到的细节（如需继续）

| 目标 | 阻塞原因 | 解法 |
|---|---|---|
| 方法体伪代码 | 未装 Ghidra/Hopper/IDA | 设 `GHIDRA_INSTALL_DIR` 后用 `rea analyze`；或装 Hopper |
| 运行中 Finder 的 AX 树 | REA 要求进程 launch time，系统进程不暴露；且本机未授权辅助功能 | 授权「辅助功能」后用 `observe-native-ui --pid <pid> --window-id <id>` |
| NIB 视图层级 | `BrowserWindow.nib` 等 77 个未解 | `ibtool --objects` 或 REA 的 artifact-graph provider |
| Swift 元数据 | REA reader 不支持泛型/韧性表 | 需要 Ghidra |
| 类表完整性 | 20,000 记录上限 | 分段扫描；`otool __objc_classname` 已给全量 1,077 类名 |

> 注：Finder 在本机的显示名是「访达」（`CGWindowOwnerName` 返回本地化名），
> 用 `pgrep -x Finder` / `CGWindowListCopyWindowInfo` 取 pid 与 window id 时需注意。
