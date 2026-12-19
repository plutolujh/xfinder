# xfinder：融合 Finder 与 ForkLift 交互的 Swift/AppKit 源码生成 Prompt

你是一名资深 macOS 文件管理器工程师。请为当前项目生成可构建的 `xfinder` 原生 macOS 应用源码。产品借鉴 Finder 的系统文件管理体验和 ForkLift 的双面板文件工作流，使用自己的名称、bundle identifier、图标、颜色、资源和数据模型。

## 0. 参考包分析结论

本 prompt 的参考来自两个已编译发行包，不是源码反编译。

### Finder 发行包的可观察结构

- Finder 版本 27.2，Universal arm64 和 x86_64 可执行文件。
- `Info.plist` 使用主 Nib、系统 AppleScript 字典、文件 URL 和网络 URL 类型、系统服务、搜索扩展。
- 资源包含 BrowserWindow、FinderView、Toolbar、SidebarView、StatusBar、ListView、ColumnView、GalleryCollectionView、ViewOptionsWindow、Info 窗口、搜索、标签、压缩、连接服务器、进度、AirDrop 和 iCloud 相关视图。
- 菜单和本地化资源表明它支持图标、列表、分栏、画廊、路径栏、预览、检查器、排序、分组、标签、复制路径、创建替身、压缩、刻录、连接服务器、窗口和标签页管理。
- Finder AppleScript 字典暴露窗口、项目、容器、磁盘、文件夹、文件、替身、选择、打开、复制、移动、删除、新建、显示、排序、更新、推出等公开语义。

### ForkLift 4.7.9 发行包的可观察结构

- `CFBundleIdentifier` 是 `com.binarynights.ForkLift`，最低系统版本 14.6。xfinder 的目标仍然是 macOS 13+，不得依赖只在 macOS 14.6+ 可用的 API。
- 主包包含 Sparkle 更新框架、XADMaster 归档组件、UniversalDetector、ForkLiftHelper launchd helper、AskPassTool、Favorites Core Data 模型、主菜单和列表/图标 Storyboard。
- 二进制字符串和 Swift 符号显示了 SwiftUI 与 AppKit 混合界面、`HSplitView`、SwiftUI `Table`、`LazyVStack`、Combine debounce、PaneModel、Favorite、SyncEngine、ActivityLogItem、CopyItem、Checksum、ConflictPolicy、RenameModule、QuickViewItem 等模型或行为。
- 菜单资源显示单面板模式、水平分割面板、交换面板、克隆面板、在另一面板打开、复制到、移动到、同步到、同步浏览、对比、活动、日志、校验和、归档提取、压缩选项、连接、收藏夹、收藏夹分组、标签页、快速打开、源代码控制、显示设备、显示设备信息、文本编码、终端和路径操作。
- ForkLift AppleScript 字典公开 application、window、activeTab、leftTab、rightTab、tab 以及 `reveal(path:)`。每个窗口拥有左侧标签集合、右侧标签集合和活动标签。
- URL scheme 包含 ForkLift 收藏、信息、Dropbox 回调和第三方登录回调。xfinder 只实现自己的命名空间 URL scheme。

这些观察结果只用于提炼产品行为。不要复制 Apple 或 BinaryNights 的源码、私有 Framework、私有类名、四字符码、字符串表、Nib、Storyboard、Asset Catalog、图标、bundle identifier、URL scheme、helper 标识或品牌。

### Path Finder 26.1.10 发行包的可观察结构

- `CFBundleIdentifier` 是 `com.cocoatech.PathFinder`，最低系统版本 macOS 13.0，主类为 `NTApplication`，主 Nib 为 `MainMenu`。
- 包内包含 PathFinderFoundation、PathFinderAppKit、PathFinderNetwork、PathFinderMobile、CocoatechFile、CocoatechSecurity、CocoatechPreferences、插件加载器和 XPC FileService。资源清单表明它把大量能力拆成插件或服务。
- 可观察的模块包括 Drop Stack、书签栏、Selection Path、预览、信息、权限/ACL、标签、批量重命名、校验和、大小浏览器、进程查看、十六进制查看、终端、Git、文件夹同步、磁盘镜像、压缩、解压、刻录、屏幕捕获、上传、Dropbox、云盘和移动设备。
- 二进制符号显示 Dual Browser、顶部/底部/左侧/右侧面板动作、在另一面板复制/移动/压缩/解压、路径复制、Unix/URL/Windows 路径、符号链接、别名、预览、权限、扩展名、书签、拖拽和可取消异步请求等行为。
- `PathFinder.sdef` 公开 active target、left target、right target、finder window、fsItem、fsFile、fsFolder、disk、info window 和 POSIX path、URL、owner、group、permissions、physical size 等属性，并支持 reveal、select、delete、eject、move、duplicate、PFOpen、PFInfo、addToolbarItem、removeToolbarItem。
- 该发行包使用全磁盘访问提示、Path Finder 自有服务、Reveal 辅助应用和 XPC 文件服务。xfinder 应使用公开的隐私权限说明和自己的服务标识，不复制 Path Finder 的 helper、插件或 bundle 标识。

## 1. 产品目标

xfinder 是一个路径优先、本地优先、支持多面板的 macOS 文件管理工作台。

它需要同时满足两种工作方式。

- Finder 方式。单窗口、单栏、系统侧栏、完整路径、系统图标、Quick Look、标签、共享菜单和 macOS 菜单。
- ForkLift 方式。单面板/多面板切换、左右面板、每面板多个标签、面板交换、同步浏览、复制到/移动到、收藏夹分组、后台传输、活动日志和目录比较。

首次打开默认只有一个目录栏，默认位置可配置为家目录、下载、文稿、桌面、最近使用或其他位置。不要默认打开两个栏。⌘N 创建独立窗口。一个窗口可以拥有 1 到多个目录栏，第一版至少支持 1 到 4 栏。每个窗口和每个面板的状态互不覆盖。

## 2. 技术边界

- Swift 5.9。
- macOS 13+。
- 主框架使用 AppKit、Foundation、UniformTypeIdentifiers、QuickLookUI、NSWorkspace、NSMetadataQuery、NSOperation、Combine。
- 允许使用 SwiftUI 承载设置、活动日志、比较结果、标签编辑、弹窗和局部面板。目录主界面必须支持 AppKit 的虚拟化列表、拖拽、第一响应者和工具栏行为。
- 使用公开 API。不要导入 Finder 私有 Framework、DesktopServicesUI 私有接口、Apple 内部权限、系统内部四字符码或第三方产品私有协议。
- 主窗口使用 `NSWindowController` 或 `WindowGroup`。每个窗口拥有独立的 `WorkspaceModel`。不要把全部窗口连接到同一个可变工作区。
- 依赖需要写入 Swift Package 或 Xcode 工程。不要假设系统预装第三方库。

## 3. 窗口、面板和标签模型

创建以下模型。

```swift
struct WorkspaceState: Codable {
    var panes: [PaneState]
    var activePaneID: UUID
    var layout: PaneLayout
    var showSidebar: Bool
    var showPathBar: Bool
    var showStatusBar: Bool
    var showPreview: Bool
}

struct PaneState: Codable {
    var id: UUID
    var tabs: [TabState]
    var activeTabID: UUID
}

struct TabState: Codable {
    var id: UUID
    var path: URL
    var history: [URL]
    var historyIndex: Int
    var viewMode: ViewMode
    var sort: SortDescriptor
    var group: GroupDescriptor?
    var showHidden: Bool
    var selectedPaths: [URL]
}
```

支持以下布局。

- 单面板
- 垂直双面板
- 水平双面板
- 3 到 4 个可滚动目录栏
- 每个面板内部拥有标签页

面板功能。

- 添加、关闭、克隆、交换、同步面板
- 把当前标签拖到另一面板
- 把标签拖出成独立窗口
- 活动面板有 2px 强调线
- 面板内路径、历史、视图、排序、筛选、滚动位置和选择集独立保存
- 目录栏可以用分隔条调整宽度
- 窗口变窄时保持文件名可读，面板区域可以横向滚动

标签功能。

- 新建标签页、关闭标签页、固定标签页
- 标签标题显示最后一级目录名和必要的上一级消歧
- 悬停显示完整 POSIX 路径
- ⌘1 到 ⌘5 选择标签页，⌘T 新建标签页，⌘W 关闭当前标签页
- 标签栏可显示或隐藏

## 4. 系统菜单

始终提供 AppKit `NSMenu` 或 SwiftUI `CommandMenu`，不能用汉堡菜单替代系统菜单。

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
- 新建窗口，⌘N
- 关闭窗口，⌘W

### 编辑

- 撤销上一次文件操作
- 剪切，⌘X
- 拷贝，⌘C
- 粘贴，⌘V
- 全选，⌘A
- 反选
- Esc 取消待移动或当前输入

### 显示

- 作为图标，⌘1
- 作为列表，⌘2
- 作为分栏，⌘3
- 作为画廊，⌘4
- 单面板模式
- 垂直面板
- 水平面板
- 显示视图选项，⌘J
- 显示或隐藏工具栏，⌥⌘T
- 自定工具栏…
- 显示或隐藏边栏，⌥⌘S
- 显示或隐藏路径栏，⌥⌘P
- 显示或隐藏状态栏
- 显示或隐藏预览，⇧⌘P
- 显示或隐藏标签栏，⇧⌘T
- 显示或隐藏活动日志
- 显示隐藏文件
- 排序方式
- 分组方式
- 清理图标
- 恢复默认视图设置

### 前往

- 电脑
- 个人
- 桌面
- 文稿
- 下载
- 应用程序
- 实用工具
- 最近的文件夹
- 前往文件夹，⌘⇧G
- 连接服务器
- 快速打开

### 命令

- 复制到另一面板
- 移动到另一面板
- 交换面板
- 克隆面板
- 同步浏览
- 同步到…
- 对比…
- 推送
- 拉取
- 提交
- 源代码控制
- 压缩
- 压缩选项
- 提取到
- 计算校验和
- 显示活动
- 显示日志
- 显示设备
- 显示设备信息

### 窗口

- 新建窗口
- 循环显示窗口
- 前置全部窗口
- 进入全屏幕

### 帮助

- xfinder 帮助
- 快捷键
- 反馈

## 5. 工具栏

使用 `NSToolbarDelegate`、`allowsUserCustomization` 和 `autosavesConfiguration`。允许项目包括后退、前进、上一级、视图、图标大小、路径、共享、标签、动作、搜索、复制路径、复制到、移动到、同步、对比、快速查看、收藏、添加面板、关闭面板、检查器、传输和活动。

支持仅图标、图标和文字、仅文字、固定空白、弹性空白、分隔线和系统 overflow。地址栏不能被拖走。工具栏自定面板由 `NSWindow.runToolbarCustomizationPalette(_:)` 打开。

## 6. 侧栏和收藏夹

侧栏使用 `NSOutlineView` 或等价的 AppKit 分组视图。

分组。

- 个人收藏
- 收藏夹组，支持新建、重命名、排序、拖入、拖出
- iCloud 云盘
- 位置，包括电脑、内部磁盘、外置磁盘、网络和已连接服务器
- 标签，颜色标签和自定义标签
- 连接，包括本地连接和远程连接的抽象模型

收藏夹模型使用自己的 Core Data 或 Codable 存储，不复制 ForkLift 的 `Favorites.mom`。收藏夹可记录本地路径、远程连接 URL、显示名、图标、所属组、默认面板和标签。路径不存在时显示错误和修复动作。

卷项目显示卷名、可用空间、容量、只读、可推出。推出使用 `NSWorkspace.unmountAndEjectDevice(at:)`，异步执行并处理失败。按住 Command 单击侧栏位置在另一面板打开。

## 7. 路径栏

每个面板和标签顶部都显示。

1. 代理图标。可拖到另一面板、侧栏和终端。
2. 面包屑，显示名优先，支持逐段进入、同级目录菜单和深层省略菜单。
3. 完整 POSIX 路径，等宽字体，空间不够中间省略，点击进入可横向滚动的编辑文本。
4. 选中项路径行，单项显示完整路径和复制按钮，多项显示数量和逐行复制全部路径。
5. 路径右键第一层有复制路径、复制为 URL、在终端中打开和添加到收藏夹。

⌘L、⌘⇧G、点击 POSIX 行或点击地址栏空白进入编辑。支持绝对路径、`~`、`.`、`..`、`file://`、引号、转义空格和 `/Volumes/...`。输入补全必须异步、可取消、最多显示 12 条。双击文件夹进入，双击文件使用默认应用打开。符号链接和替身显示目标完整路径。

## 8. 视图和列表

### 图标

使用 `NSCollectionView` 或 SwiftUI LazyVGrid。支持图标尺寸、网格间距、文字尺寸、标签位置、图标预览、背景、自然排序、分组和清理图标。使用 `QLThumbnailGenerator`，只生成当前可见和邻近项目的缩略图。

### 列表

使用 `NSTableView`、`NSOutlineView` 或虚拟化 `NSCollectionView`。默认列。

- 名称
- 修改时间
- 大小
- 种类
- 路径

可选列。

- 创建时间
- 添加时间
- 上次打开日期
- 标签
- 权限
- 所有者
- 所属组
- 评论
- 评分
- 音乐元数据
- 视频尺寸和编解码器
- 录制年份

支持列头排序、自然排序、相对日期、隐藏文件、文件夹加粗、计算目录大小、交替背景、行内图标预览。名称列永远保证可读，不让其他列覆盖它。

### 分栏

使用 `NSBrowser` 或自定义列浏览器。分栏视图是一个面板内部的视图，不等于多面板工作区。打开深层目录时滚到最右列。

### 画廊和预览

画廊显示缩略图和预览区。Quick Look 使用 `QLPreviewPanel` 或 `quickLookPreview`。预览任务可取消。

## 9. 双面板工作流

支持以下动作。

- 复制到另一面板
- 移动到另一面板
- 拖拽到另一面板默认移动，Option 拖拽复制
- 交换面板
- 克隆面板
- 同步浏览。一个面板导航时，按相对路径让另一个面板跟随
- 把路径保存为工作区
- 目录比较，按相对路径显示仅左侧、仅右侧、修改时间不同、大小不同和相同
- 对比工具抽象。优先内置比较结果，外部 Beyond Compare、Kaleidoscope、Xcode 只通过用户配置的命令行工具调用

三栏以上时“复制到另一面板”和“移动到另一面板”弹出目标面板选择。默认最近使用的另一面板。

## 10. 文件操作和冲突

使用 `FileManager`、`NSFileCoordinator`、`NSOperationQueue`、`Progress` 和 `NSUndoManager`。

- 主线程只更新界面。
- 剪切显示待移动状态并支持 Esc 取消。
- ⌘C 和 ⌘V 使用文件 URL pasteboard。
- 拖拽内部文件和外部文件都支持 `NSItemProvider`。
- 冲突写盘前询问替换、跳过、保留两者、合并文件夹。
- 保留两者使用自然递增名称。
- 合并文件夹只合并内容。
- 新建文件夹和文件后立即就地重命名，扩展名不默认选中。
- Return、F2 重命名。
- 批量重命名支持保留原名、前缀、后缀、序号、查找替换、大小写和日期模块，应用前显示前后对照。
- 压缩、提取和归档预览使用公开 Archive 工具或自有安全抽象。默认不把归档当作目录，用户可以开启“将归档视为文件夹”。
- 计算校验和使用流式读取、后台执行、可取消，并显示 SHA-256、MD5 等用户选择的算法。
- 废纸篓使用 `FileManager.trashItem`。
- 终端使用 `NSAppleScript` 打开 Terminal，失败时复制安全转义的 `cd` 命令。

## 11. 传输、活动和日志

ForkLift 的资源和二进制符号显示了 `CopyItem`、`ActivityLogItem`、`ConflictPolicy` 和进度历史等概念。用自己的模型实现。

传输抽屉显示。

- 当前文件名
- 已完成/总数
- 进度
- 速度
- 剩余时间
- 来源和目标
- 暂停、继续、取消
- 自动重试失败任务
- 冲突策略
- 上传/下载带宽限制

活动窗口显示复制、移动、重命名、删除、压缩、提取、同步、校验和、Git 操作和连接状态。日志支持复制、清除、按任务过滤和错误详情。窗口关闭后后台任务继续，状态放入应用级 ActivityModel。

## 12. 远程连接抽象

第一阶段实现本地文件和连接模型，不把未实现的远程协议伪装成可用。

设计 `FileProvider` 协议。

```swift
protocol FileProvider: Sendable {
    var id: UUID { get }
    var displayName: String { get }
    var rootURL: URL? { get }
    func list(_ location: ProviderLocation) async throws -> [RemoteEntry]
    func copy(_ sources: [ProviderLocation], to destination: ProviderLocation, options: TransferOptions) async throws -> TransferResult
    func move(_ sources: [ProviderLocation], to destination: ProviderLocation, options: TransferOptions) async throws -> TransferResult
    func delete(_ locations: [ProviderLocation]) async throws
    func makeDirectory(at location: ProviderLocation) async throws
}
```

预留协议类型。

- 本地文件 URL
- SFTP/SSH
- FTP/FTPS
- WebDAV
- SMB/NFS
- Amazon S3
- Backblaze B2
- Google Drive
- OneDrive
- Dropbox

第一版可以只实现 LocalFileProvider。连接服务器入口必须显示“远程连接模块待支持”，或打开用户配置的公开连接面板。密码、Token 和私钥只能存 Keychain，不写 UserDefaults、源码或日志。AskPass 使用自己的辅助进程和标识。

## 13. 标签、共享、搜索和 Git

- 标签使用 `URLResourceValues.tagNames` 读写。
- 共享使用 `NSSharingServicePicker`。
- 搜索当前目录用筛选。全局搜索用 `NSMetadataQuery`，范围可选当前目录、当前卷和这台 Mac。
- 搜索结果默认显示路径列。路径点击后定位所在目录并选中文件。
- 快速打开面板支持收藏夹、连接、命令、打开方式和已保存批量重命名。
- 源代码控制只提供自有抽象和可选命令行集成，不硬编码 Git UI。第一版可以提供当前目录运行 git status、diff、commit 的入口，并把输出放进活动日志。

## 14. AppleScript 和 URL scheme

使用自己的 SDEF 和命名空间。

- application
- window
- pane
- tab
- activeTab
- leftTab
- rightTab
- reveal(path:)
- open
- close
- count
- delete
- exists

实现公开语义，不复制 ForkLift 的类名、四字符码和内部 Cocoa 映射。URL scheme 使用 `xfinder://` 自有命名空间，例如 `xfinder://open?path=...`、`xfinder://favorite/<id>`。不要注册 ForkLift 或 Finder 的 scheme。

## 15. 性能和资源占用

- 目录扫描、递归大小、全局搜索、缩略图、远程请求、复制、移动、压缩、校验和和同步全部后台执行。
- 任何新路径或新搜索任务开始时取消旧任务。
- 目录读取请求必要的 URL resource keys，避免每一行重复 stat。
- 列表至少支持 10000 项，使用复用视图和增量更新。
- 默认不递归计算文件夹大小。
- 缩略图使用 NSCache，按 URL、修改时间、大小和资源标识失效。
- 搜索、比较和同步有目录数量、深度和时间预算，超过预算允许继续按钮。
- 只刷新受影响的目录，不定时全盘刷新。优先使用 FSEvents、DispatchSource 或 NSWorkspace 文件变化通知。
- 多窗口只共享只读缩略图/图标缓存，不共享选择集、活动面板、历史或任务取消状态。
- 大文件使用流式复制，不把整个文件读入内存。
- 使用 os.Logger 和 signpost 标记 directoryRead、render、search、thumbnail、transfer、sync、compare。
- 通过 Instruments 检查主线程、内存峰值、文件描述符、后台任务取消、缩略图缓存和远程连接泄漏。

## 16. 持久化

使用 `xfinder.*` 命名空间，不复制 Finder 或 ForkLift 的私有偏好键和 Core Data 模型。

保存。

- 每个窗口的栏数、布局方向、每个面板的标签和当前路径
- Drop Stack、书签栏、模块开关、模块排序和检查器布局
- 每个标签的历史、视图、排序、分组、图标大小、隐藏文件和选择集
- 侧栏收藏夹和收藏夹分组
- 工具栏配置由 NSToolbar autosave 管理
- 默认窗口位置和默认新窗口路径
- 传输队列、活动日志可选择保存摘要
- 主题、行高、列配置、预览和检查器开关

路径失效时不丢失整个工作区。显示返回上一级、重新输入路径、在其他面板打开和从收藏中移除。

## 17. Path Finder 能力的选择性吸收

把 Path Finder 的模块化思想用于 xfinder 的扩展边界，但不要复制它的插件二进制或私有加载协议。

### P2 模块

- Drop Stack。一个可停靠的暂存区，拖入文件后可以从不同目录继续收集，最后批量复制、移动、压缩或共享。暂存区只保存安全的文件 URL 和书签数据，窗口重开可恢复。
- 书签栏。显示自定义路径、应用、文件和收藏夹组。支持拖入、拖出、排序和 Command 拖动重排。
- Selection Path。状态栏和检查器显示当前选择集的完整 POSIX 路径，可复制、逐行显示和跳转。
- 模块面板。检查器、预览、标签、活动、大小、进程、权限、Git 和 Drop Stack 使用统一的 `Module` 协议，模块可显示、隐藏、排序和保存。
- 权限和 ACL。使用公开 Foundation/AppKit 能力显示 POSIX 权限、所有者、组、ACL 摘要和锁定状态。修改前确认，后台执行并可撤销。
- 目录大小浏览器。后台计算递归大小、文件数和占用排名，必须有取消、深度限制和结果缓存。
- 文件夹同步。比较两个目录后提供单向、双向、仅新增、仅更新和按内容校验的同步计划。写入前显示预览和冲突列表。
- 批量重命名、校验和、压缩、提取和十六进制查看使用独立模块。十六进制查看器第一版可以只读。

### P3 模块

- 远程网络连接，包括 SMB、FTP、SFTP、WebDAV、NFS 和云存储适配器。
- 移动设备浏览，必须使用公开的用户授权 API，不捆绑 Path Finder 的 libimobiledevice 或私有协议。
- RAM Disk、磁盘镜像、刻录、屏幕捕获和系统进程管理。
- Dropbox/云盘专用分享链接和服务扩展。
- 自有插件协议。只定义 xfinder 的 Swift 协议和安全生命周期，不加载任意未知代码。

模块协议示例。

```swift
@MainActor
protocol XFinderModule: AnyObject, Identifiable {
    var id: String { get }
    var title: String { get }
    var isEnabled: Bool { get set }
    var preferredSize: CGFloat { get }
    func makeView(context: ModuleContext) -> AnyView
}
```

模块加载失败只影响该模块，不影响主文件浏览。模块操作必须使用文件 URL、取消句柄和活动日志报告状态。

## 17. 工程结构

建议使用以下文件。

- `XFinderApp.swift`
- `WindowController.swift`
- `WorkspaceModel.swift`
- `PaneModel.swift`
- `TabModel.swift`
- `FileEntry.swift`
- `FileProvider.swift`
- `LocalFileProvider.swift`
- `RemoteProvider.swift`
- `FileService.swift`
- `SearchService.swift`
- `TransferCoordinator.swift`
- `ActivityModel.swift`
- `SyncEngine.swift`
- `CompareEngine.swift`
- `RenameEngine.swift`
- `ChecksumService.swift`
- `ArchiveService.swift`
- `ThumbnailService.swift`
- `ToolbarDelegate.swift`
- `SidebarView.swift`
- `PathBarView.swift`
- `PaneView.swift`
- `TabBarView.swift`
- `ListView.swift`
- `IconView.swift`
- `ColumnView.swift`
- `GalleryView.swift`
- `InspectorView.swift`
- `QuickLookController.swift`
- `ViewOptionsView.swift`
- `ConnectionView.swift`
- `ActivityView.swift`
- `XFinder.sdef`

## 18. 实现顺序

### P0

- 单窗口单面板起步
- 独立窗口
- 完整路径栏和选中项路径
- 列表视图
- Finder 侧栏
- 复制路径、剪切、拷贝、粘贴、移动、复制
- Quick Look
- 检查器
- 基础工具栏和菜单
- 真实文件系统异步读取

### P1

- 双面板和多面板
- 面板交换、克隆、同步浏览
- 每面板标签
- 后台传输和冲突处理
- 收藏夹分组
- 图标大小和视图选项
- 搜索路径列
- 标签读写
- 批量重命名
- 活动日志

### P2

- 分栏、画廊、紧凑列
- Drop Stack、书签栏、Selection Path 和模块面板
- 权限/ACL、目录大小浏览器、批量重命名和校验和
- 文件夹同步和比较计划
- 目录比较
- 校验和
- 压缩和提取
- 归档浏览
- 源代码控制抽象
- LocalFileProvider 以外的连接适配器
- 主题和工作区管理

### P3

- SMB、FTP、SFTP、WebDAV、NFS 和云存储适配器
- 移动设备浏览、磁盘镜像、RAM Disk、刻录和屏幕捕获
- 只读十六进制查看器和高级媒体元数据
- 可插拔模块协议和第三方工具扩展

## 19. 验收标准

1. 启动默认只有一个目录栏，⌘N 创建独立窗口。
2. 添加到至少四个目录栏，关闭后至少保留一个。
3. 目录栏和标签有独立路径、历史、视图和选择集。
4. 面包屑、完整 POSIX 路径、选中项完整路径和复制按钮始终可用。
5. ⌘L 粘贴深层路径后进入，支持补全和 Esc 取消。
6. 搜索结果路径列可点击并定位原文件。
7. Finder 风格的剪切、拷贝、粘贴和废纸篓可用。
8. 另一面板复制、移动、Option 拖拽复制和同步浏览可用。
9. 同名冲突在写盘前询问，支持替换、跳过、保留两者和合并文件夹。
10. 收藏夹可分组、排序和拖拽。
11. 标签、Quick Look、共享、检查器和卷推出可用。
12. 活动日志显示文件操作、错误、速度和剩余时间。
13. 目录比较能按相对路径标出差异。
14. 工具栏可以自定并恢复默认，路径栏不会被移除。
15. 10000 项目录滚动和筛选不冻结主线程。
16. 复制、移动、压缩、搜索、缩略图、校验和和同步可以取消。
17. 退出重开后恢复窗口、面板、标签、路径、视图、工具栏和收藏夹。
18. Drop Stack 可以跨目录收集并批量执行操作。
19. 模块面板可以独立开关，模块失败不会拖垮主浏览区。
20. macOS 13+ 使用公开 API 构建，不依赖 Finder、ForkLift 或 Path Finder 发行包资源和私有 Framework。

先交付 P0 的可运行版本，再逐阶段实现 P1 和 P2。每个阶段运行 Swift 单元测试、AppKit UI 测试、文件操作临时目录测试和 Instruments 基准测试。
