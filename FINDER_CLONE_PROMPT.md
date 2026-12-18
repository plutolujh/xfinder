# xfinder macOS 原生文件管理器生成 Prompt

你是一名资深 macOS AppKit 工程师。请在当前 Swift Package 中实现一个名为 `xfinder` 的本地文件管理器，目标系统 macOS 13+，使用 Swift 5.9、AppKit、Foundation、UniformTypeIdentifiers、QuickLookUI、NSMetadataQuery、NSWorkspace、NSOperation、Combine。可以用 SwiftUI 承载局部设置或弹窗，但主窗口、工具栏、侧栏、列表、分栏、拖拽、菜单和文件操作优先使用 AppKit。

## 重要边界

参考 macOS Finder 的公开可观察行为和附件中 Finder 发行包体现出来的界面结构。不要复制 Apple 的源代码、私有 Framework、私有类名、Finder.icns、Assets.car、Nib、字符串表、AppleScript 四字符码、bundle identifier、系统图标或系统品牌。产品使用自己的名称、bundle identifier、图标、颜色和资源。不要把产品注册为系统默认文件管理器，不要修改桌面图标，不要替代其他 App 的打开和保存面板。

附件只是已编译的 Finder.app，不是源代码。它的可观察结构包括 Finder 27.2、Universal arm64/x86_64 可执行文件、主 Nib、BrowserWindow、FinderView、Toolbar、SidebarView、StatusBar、ListView、ColumnView、GalleryCollectionView、ViewOptionsWindow、Info 窗口、进度窗口、搜索窗口、标签编辑、压缩、连接服务器和 AirDrop 相关视图。它还包含 Recents、iCloud Drive、Computer、Network、AirDrop 等入口 App，以及 FileSearch 扩展。xfinder 只实现本 prompt 列出的本地文件能力，其余功能显示为禁用或“即将支持”。

## 产品定位

xfinder 是一个路径优先的 macOS 文件管理工作台。它保留 Finder 的系统手感，同时增加确定的 POSIX 路径、多栏并排处理、复制路径、后台传输和清晰的选中状态。

首次打开使用一个目录栏，默认位置使用用户可配置的家目录、下载、文稿、桌面、最近使用或其他路径。不要默认打开两个栏。支持 ⌘N 创建独立窗口。每个窗口的栏数独立保存，从 1 栏开始，用户可以增加到多个栏，至少支持 1 到 4 栏。栏数不写死为 2 或 3。窗口放不下时使用横向滚动和可拖分隔条，不能把文件名压到不可读。

## 窗口层级

从上到下实现以下层级。

1. 系统菜单栏，使用 AppKit `NSMenu` 或 SwiftUI `CommandMenu`，始终保留菜单栏。
2. 可自定义 `NSToolbar`，设置 `allowsUserCustomization = true` 与 `autosavesConfiguration = true`。使用 `NSToolbarDelegate` 提供允许项目、默认项目、固定空白、弹性空白、工具栏显示模式和重置能力。系统工具栏自定面板由 `NSWindow.runToolbarCustomizationPalette(_:)` 打开。
3. 可选标签页栏。第一版可以只实现窗口内单标签，保留第二阶段协议和模型。
4. 一个侧栏和 1 到多个目录栏。目录栏使用 `HSplitView` 或等价 AppKit 分隔结构，分隔条可拖。
5. 可选传输抽屉或窗口底部传输区。
6. 永远可显示的状态栏。

主窗口使用 `NSWindowController` 或 SwiftUI `WindowGroup` 加 per-window `@StateObject`。不要把所有窗口共用一个 WorkspaceModel。每个窗口拥有自己的 `WorkspaceModel`，每个目录栏拥有自己的 `PaneModel`、路径、历史、筛选、排序、视图、滚动状态和选择集。使用 `@SceneStorage` 或窗口恢复 API 保存轻量布局数据，使用 app 自己命名空间的 UserDefaults 保存持久偏好。

## 默认工具栏

默认工具栏包含以下公开动作，使用 SF Symbols 或自有图标，不嵌入 Finder 资产。

- 后退，带历史菜单
- 前进，带历史菜单
- 上一级
- 重新载入
- 视图菜单，图标、列表、分栏、画廊
- 图标或缩略图大小滑杆
- 共享，使用 `NSSharingServicePicker`
- 标签
- 动作
- 搜索
- 复制路径
- 新建文件夹
- 新建文件
- 添加目录栏
- 关闭当前目录栏
- 检查器
- 固定空白和弹性空白

工具栏支持仅图标、图标和文字、仅文字。窗口变窄时使用系统 toolbar overflow，不挤压路径栏。地址栏不作为可拖走的工具栏项目。

## 菜单和快捷键

实现以下菜单结构，菜单标题和快捷键可本地化。每个工具栏动作和右键动作都必须有对应菜单项。

### 文件

- 新建文件夹，⌘⇧N
- 新建文件，⌘⌥N
- 打开，⌘O
- 打开方式
- 显示简介
- 移到废纸篓，⌘⌫
- 复制路径，⌘⇧C
- 复制为 URL
- 在终端中打开，⌘⇧T
- 批量重命名
- 关闭窗口，⌘W

### 编辑

- 撤销上一次文件操作，使用 `NSUndoManager`
- 剪切，⌘X
- 拷贝，⌘C
- 粘贴，⌘V
- 全选，⌘A
- 反选
- 取消待移动，Esc

### 显示

- 作为图标，⌘1
- 作为列表，⌘2
- 作为分栏，⌘3
- 作为画廊，⌘4
- 显示视图选项，⌘J
- 自定工具栏…
- 显示或隐藏工具栏，⌥⌘T
- 显示或隐藏边栏，⌥⌘S
- 显示或隐藏路径栏，⌥⌘P
- 显示或隐藏状态栏
- 显示或隐藏预览，⇧⌘P
- 显示或隐藏标签页栏，⇧⌘T
- 排序方式
- 分组方式
- 清理图标

### 前往

- 电脑
- 个人
- 桌面
- 文稿
- 下载
- 应用程序
- 实用工具
- 最近使用的文件夹
- 前往文件夹，⌘⇧G
- 连接服务器

### 窗口

- 新建窗口，⌘N
- 添加目录栏，⌥⌘=
- 关闭当前目录栏，⌥⌘-
- 聚焦左侧目录栏，⌃⌘←
- 聚焦右侧目录栏，⌃⌘→
- 交换相邻目录栏
- 把另一栏同步到此栏路径
- 比较目录
- 循环显示窗口

### 帮助

- xfinder 帮助
- 快捷键
- 反馈

## 侧栏

侧栏使用 AppKit `NSOutlineView` 或 `NSSplitViewItem` 内的分组列表。默认分组如下。

- 个人收藏。家目录、桌面、文稿、下载、应用程序、实用工具、最近使用
- iCloud。iCloud 云盘及用户选择的收藏
- 位置。电脑、启动磁盘、外置磁盘、网络、已连接服务器
- 标签。按颜色或名称显示 Finder 标签

卷项目显示卷名、可用空间、容量、只读状态和推出按钮。推出使用 `NSWorkspace.unmountAndEjectDevice(at:)`，异步执行并处理失败。单击在活动栏打开。按住 Command 单击在另一栏打开。侧栏分组和组内项目可在设置中开关并持久化。

## 路径栏，这是第一优先级

每个目录栏顶部固定显示以下内容。

1. 代理图标。支持拖到另一栏、侧栏或终端。拖动只传递当前目录 URL，不复制文件。
2. 面包屑。使用系统显示名。每一段可点击进入目录。段尾箭头显示同级目录列表。路径很深时中间段收成省略菜单，不创建脱离窗口的对话框。悬停或辅助功能提示显示该段 POSIX 路径。
3. 完整 POSIX 路径。使用等宽字体。显示空间不足时中间省略，点击后进入横向滚动的完整文本。复制永远使用未省略的路径，不带 `file://`。
4. 选中行。单项显示文件图标、名称、完整 POSIX 路径和复制按钮。多项显示数量、查看全部路径和复制全部路径。每行一条路径。
5. 筛选框。只过滤当前目录列表，不改变地址栏路径。搜索按钮用 Spotlight/NSMetadataQuery 或受控的目录搜索实现，搜索结果默认显示路径列。

路径编辑支持绝对路径、`~`、`.`、`..`、`file://`、带引号路径、反斜杠转义空格和 `/Volumes/<卷名>/...`。按 ⌘L、点击 POSIX 行、点击地址栏空白或按 ⌘⇧G 进入编辑。进入编辑时全选。回车导航，Esc 取消，Tab 接受第一条补全。路径输入在后台解析，旧请求取消，不能让快速输入造成并发扫描。

符号链接和 Finder 替身显示 `→ 目标完整路径`。双击目录型链接时进入目标目录，双击文件使用 `NSWorkspace.open`。⌘→ 在当前栏打开目标所在目录并选中目标。

同一窗口中最后一级同名时，栏头补充上一级目录名。标签或栏标题悬停显示完整路径。

## 视图

### 图标视图

使用 AppKit `NSCollectionView`。支持图标连续大小、网格间距、文字大小、标签位置、项目数据信息、图标预览、背景、排序和分组。图标视图不一次创建全部视图，使用复用和预取。文件缩略图使用 `QLThumbnailGenerator`，设置尺寸上限和取消任务。

### 列表视图

使用 `NSOutlineView`、`NSTableView` 或现代可复用的 `NSCollectionView` 列表布局。默认列包含名称、修改日期、大小、种类。可以增加创建日期、添加日期、上次打开日期、标签、iCloud 状态、版本、注释、共享者。搜索结果默认增加路径列。名称列必须优先保证完整文件名可见，其他列可伸缩。

文件夹默认排在文件前。名称排序使用自然排序，让 `file2` 排在 `file10` 前。日期使用相对日期，今天和昨天显示本地化短格式。目录大小按需计算，默认不递归计算。行高和行内图标尺寸独立设置。

### 分栏视图

使用 AppKit `NSBrowser` 或自定义列浏览器。它是栏内视图，不能替代窗口的多目录栏。打开深层目录时自动滚到最右列。列宽至少容纳当前可见文件名，滚动条和列宽手柄不能覆盖文本。

### 画廊视图

使用 `NSCollectionView` 缩略图带右侧预览区。预览区使用 Quick Look。只为当前可见和邻近项目生成缩略图，不把整个目录图片全部加载到内存。

### 紧凑列

提供一栏多列的紧凑目录扫描视图。只显示图标和文件名，适合很大的目录。它不占用 ⌘1 到 ⌘4。

## 选中、检查器和预览

支持单击选择、Command 加减选、Shift 范围选、键盘上下移动、复选框选择模式和反选。选择集归属于每个 PaneModel。

检查器是可开关的右侧区域，显示名称、完整位置、大小、种类、创建日期、修改日期、权限、所有者、标签、符号链接目标和锁定状态。路径字段支持文本选择与复制。不要为每个项目创建独立简介窗口。

空格打开系统 Quick Look。使用 `QLPreviewPanel` 或 SwiftUI `quickLookPreview`，传入当前选择集。Quick Look 由当前窗口的 responder chain 控制。预览任务可取消。

## 文件操作

使用 `FileManager`、`NSFileCoordinator`、`NSOperationQueue` 和 `NSProgress`。文件操作不能阻塞主线程。

- 剪切只在应用自己的剪贴板模型中记录待移动源路径，同时写入文件 URL pasteboard。图标淡化，状态栏显示待移动数量。Esc 清除。
- ⌘C 写入文件 URL pasteboard，⌘V 执行复制。⌘X 后在另一目录 ⌘V 执行移动。
- 拖拽到另一栏默认移动。按住 Option 复制。拖拽徽标显示“移动到第 N 栏”或“复制到第 N 栏”。
- 复制到另一栏和移动到另一栏是后台任务。多于两栏时弹出目标栏选择，默认最近使用的另一栏。
- 冲突写盘前询问替换、跳过、保留两者、合并文件夹，并支持对后续冲突使用同一选择。默认不静默替换。
- 保留两者使用自然递增名称，例如 `报告 2.md`。
- 合并文件夹只递归合并内容。遇到文件和目录类型冲突时单独提示。
- 新建文件夹和新建文本文件后立即就地重命名。扩展名不默认选中。
- Return 和 F2 进入重命名，批量重命名支持前缀、后缀、序号和查找替换，并显示前后对照。
- ⌘⌫ 使用 `FileManager.trashItem` 移到废纸篓。所有写入操作使用 `NSUndoManager`。
- 在终端中打开使用 `NSAppleScript` 调用 Terminal。失败时复制安全转义后的 `cd` 命令。

## 传输抽屉

默认收起，有文件操作时显示。每项显示文件名、已完成和总数、进度、速度、剩余时间、暂停、继续和取消。使用 `Progress`/`NSProgress`，任务放入可取消的 OperationQueue。窗口关闭时任务继续运行，使用进度窗口或应用级 ActivityModel 展示。

## 搜索、智能文件夹和标签

普通筛选只过滤当前目录名称。全局搜索用 `NSMetadataQuery`，限制搜索范围为当前目录、当前卷或这台 Mac。搜索结果显示名称、种类、修改日期、大小、标签和可点击路径。保存搜索使用安全的自有 Codable 模型，不复制 Finder 的私有 plist 格式。

标签使用 `URLResourceValues.tagNames` 读写。标签列表按系统标签颜色显示。标签操作异步执行，失败时逐项报告。

## 系统能力

使用公开 API 实现这些能力。

- `NSWorkspace` 打开文件、获取系统图标、读取卷、推出磁盘
- `NSSharingServicePicker` 系统共享菜单
- `QLPreviewPanel` 或 `quickLookPreview` 系统预览
- `QLThumbnailGenerator` 缩略图
- `NSMetadataQuery` Spotlight 搜索
- `NSFileCoordinator` 协调文件访问
- `NSOpenPanel` 仅用于用户主动选择路径
- `NSAppleScript` 只用于打开终端，不调用 Finder 私有命令
- `NSUserActivity` 可选地恢复最近工作
- `NSUserNotificationCenter` 或 UserNotifications 报告长任务完成

第一版不实现 FTP/SFTP、SMB 客户端、压缩包作为文件夹、AirDrop 私有流程、iCloud 同步引擎、隔空投送协议、桌面管理、插件系统和系统默认文件管理器。连接服务器可以打开系统面板或显示待支持。

## AppleScript 和自动化边界

如果实现自动化，只暴露 xfinder 自己的 `XFWindow`、`XFPane`、`XFItem` 和 `XFOperation` 字典，使用自己的四字符码或 SDEF 标识。支持 open、select、reveal、count、duplicate、move、delete、make、exists、update、eject 等公开语义。不要声称自己是 Finder，不要覆盖 `com.apple.finder`，不要复制 Finder.sdef 的代码或私有访问组。

## 性能和资源占用

- 主线程只做 UI 状态更新，不做目录扫描、递归大小统计、缩略图生成、搜索、复制、移动、标签写入或卷容量读取。
- `contentsOfDirectory` 必须请求必要的 resource keys，避免每行多次 stat。
- 目录读取、排序、搜索、缩略图和传输都可以取消。新路径请求开始时取消旧任务。
- 列表至少支持 10000 项，使用复用视图和批量更新，不为每个项目创建长期对象。
- 目录显示设置 dirty refresh。优先使用 `DispatchSourceFileSystemObject` 或受控的 FSEvents/NSWorkspace 文件变化通知，避免固定频率全盘刷新。
- 搜索和比较有访问数量、深度和时间预算。超过预算显示“结果仍在准备中”或继续按钮。
- 目录大小不默认递归计算。预览和缩略图设置内存上限，窗口关闭时释放缓存。
- `NSCache` 缓存图标和缩略图，URL、文件大小、修改时间和资源标识变化时失效。
- 多个窗口之间不共享可变选择集和活动栏。只共享只读的图标和缩略图缓存。
- 大文件复制使用流式复制或 FileManager 后台操作，实时更新 NSProgress，不把整个文件加载到内存。
- 在 Debug 构建中提供 Instruments 标记，至少覆盖 directoryRead、search、thumbnail、transfer、render。
- 启动时只加载首屏目录。侧栏卷容量、收藏和标签延迟加载。

## 持久化

使用自有命名空间 `xfinder.*`，不写 Finder 的 `.DS_Store`。保存以下内容。

- 最近窗口和每个窗口的栏数
- 每栏路径、历史、活动栏、排序、分组、视图、图标大小、隐藏文件设置
- 边栏分组开关和收藏顺序
- 工具栏配置交给 NSToolbar autosave
- 视图选项的“此文件夹”和“作为默认”两套
- 默认新窗口位置
- 最近搜索和已保存搜索

持久化数据要版本化。路径不存在时显示人话错误，给出返回上一级、重新输入路径和在另一栏打开三个动作。

## 错误和空态

为以下状态提供清晰的中文文案和下一步动作。

- 空目录
- 无权限
- 路径不存在
- 卷已弹出
- 只读卷
- 文件操作冲突
- 文件操作被取消
- 搜索无结果
- 搜索超时或结果过多
- 网络或远程位置暂未支持

## 工程结构

建议文件划分如下。

- `XFinderApp.swift`，App、WindowGroup、菜单和窗口恢复
- `WorkspaceModel.swift`，窗口级状态
- `PaneModel.swift`，目录栏状态和历史
- `FileEntry.swift`，文件项和资源值
- `FileService.swift`，异步目录读取、路径解析、文件操作
- `SearchService.swift`，NSMetadataQuery 和普通筛选
- `TransferCoordinator.swift`，NSOperation、NSProgress、冲突策略和 undo
- `ThumbnailService.swift`，QLThumbnailGenerator 和 NSCache
- `WorkspaceView.swift`，窗口布局
- `SidebarView.swift`，侧栏分组和卷
- `PathBarView.swift`，面包屑、POSIX 路径、选中路径
- `PaneListView.swift`、`PaneColumnView.swift`、`PaneIconView.swift`、`PaneGalleryView.swift`
- `InspectorView.swift`、`ViewOptionsView.swift`、`TransferView.swift`
- `ToolbarDelegate.swift`，NSToolbarDelegate 和工具栏自定
- `QuickLookController.swift`，Quick Look responder chain
- `XFinder.sdef`，可选的自有自动化字典

## 验收清单

1. ⌘N 打开新独立窗口，两个窗口的栏数、路径和选择互不干扰。
2. 新窗口默认只有一个目录栏。
3. ⌥⌘= 连续增加目录栏到至少四栏，⌥⌘- 逐栏关闭直到剩一个。
4. 栏之间可以拖分隔条，窗口变窄时支持横向滚动。
5. 每个栏都显示面包屑、完整 POSIX 路径、选中项完整路径和复制按钮。
6. 粘贴深层路径回车进入，Tab 补全，Esc 取消，支持 `~`、`..`、`file://` 和转义空格。
7. 两个栏停在同名目录时，栏头显示上一级区分。
8. 搜索结果带路径列，点击路径可以定位并选中文件。
9. ⌘X、Esc、⌘C、⌘V、拖拽移动和 Option 拖拽复制均可完成。
10. 同名冲突在写盘前询问，取消后目标没有半成品。
11. 空格打开 Quick Look，检查器显示可复制的完整位置。
12. ⌘J、工具栏自定、工具栏显示模式、边栏和状态栏开关可用。
13. 10000 项目录滚动时 UI 不冻结。目录读取、搜索、缩略图和传输可取消。
14. 退出后重新打开恢复窗口、栏数、路径、视图和工具栏配置。
15. macOS 13+ 可用公开 API 构建，不能依赖 Finder 私有 Framework 或 Finder 发行包资源。

先实现单栏、路径、列表、复制路径、检查器、Quick Look、后台传输和多窗口。然后实现多栏、图标、分栏、画廊、搜索、标签、比较、批量重命名和工具栏自定。每完成一个阶段运行单元测试、UI 测试和 Instruments 基准。
