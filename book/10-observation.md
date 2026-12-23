# 第 10 章 状态管理与视图失效

xfinder 的窗口里，切换一个目录栏、拖动列宽分隔线、在筛索框打几个字，界面就会刷新。用户感知不到延迟，但在代码层面，一次微小的状态改动可能让几十个文件列表行全部重新求值。这一章讲 SwiftUI 状态是怎么传播的，xfinder 目前的实现里有哪些浪费，以及该如何避免。

xfinder 的数据中心是 `WorkspaceModel`，它持有所有目录栏（`PaneModel`）和每个栏里的文件列表。模型层使用 `ObservableObject` + `@Published`：任何一个 `@Published` 属性一经赋值，就会发出 `objectWillChange`，SwiftUI 据此重新求值所有观察该对象的视图。机制本身简单，问题在于粒度太粗——一个属性变了，整个观察它的子树都会重渲染，哪怕该子树只用到该属性中的一小部分。

## 本章目标

读完本章，你能：

- 解释 `ObservableObject`、`@Published`、`objectWillChange` 三者如何协作，以及视图失效是如何传播的。
- 指出 xfinder 中“一个 `@Published` 属性变更导致整个子树重渲染”的性能问题，并说明其开销来源。
- 分析 `entries didSet → sortEntries() → filterEntries()` 这三跳 `@Published` 级联，以及 `showHidden` / `filter` 导致的重复筛选。
- 说明 `reload()` 中 `loading = false` 提前于异步排序筛选完成的竞态，及其对空状态界面的影响。
- 对比 `ObservableObject`（macOS 13）与 `@Observable` 宏（macOS 14+），理解 xfinder 为什么目前不能无条件使用 `@Observable`。
- 给出拆分模型、细化粒度的实践建议，并能在 xfinder 代码里定位具体可优化的位置。

## 前置知识

- 第 9 章：SwiftUI `View` 协议、`body` 为配方、`@State`/`@ObservedObject`/`@EnvironmentObject` 的基本用法。
- Swift 基础：类、结构体、属性包装器、Combine 的 `Publisher`/`Subscriber` 基本概念。

## ObservableObject + @Published：机制

`ObservableObject` 是 Combine 框架提供的协议，遵循它的类会自动合成一个 `objectWillChange` 发布者。`@Published` 属性在被 `set` 时，会在赋值前发送 `objectWillChange.send()`。SwiftUI 视图若通过 `@ObservedObject` 或 `@EnvironmentObject` 观察该对象，会在收到 `objectWillChange` 后标记自身需要重新求值。

xfinder `PaneModel` 的声明部分（macos/Sources/XFinder/WorkspaceModel.swift:58-112）大约是这样：

```swift
@MainActor
final class PaneModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var url: URL
    @Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
    @Published var selection: Set<URL> = [] { ... }
    @Published var filterFocus = 0
    @Published var filter = "" { didSet { filterEntries() } }
    @Published var searchHits: [FileEntry]? { didSet { sortEntries() } }
    @Published var showHidden = false { didSet { filterEntries(); onLocationChange?() } }
    @Published var sortKey = "name" { didSet { sortEntries() } }
    @Published var sortAscending = true { didSet { sortEntries() } }
    @Published var view: String { ... }
    @Published var iconSize: Double { didSet { onLocationChange?() } }
    @Published var compactRows: Bool { didSet { onLocationChange?() } }
    @Published var dateColumnWidth: Double = 85 { didSet { onLocationChange?() } }
    @Published var sizeColumnWidth: Double = 52 { didSet { onLocationChange?() } }
    @Published var error: String?
    @Published var loading = false
    @Published var editingPath = false
    @Published var editText = ""
    @Published var renaming: URL?
    @Published var renameText = ""
    @Published private(set) var visible: [FileEntry] = []
    @Published private(set) var freeSpace: Int64?
    @Published private(set) var breadcrumb: [Place] = []
    // ...
}
```

`PaneModel` 这里有二十多个 `@Published` 属性，覆盖 URL、选中集、筛索文本、排序键、列宽、重命名状态等。`FileRow` 观察的是整个 `PaneModel`（macos/Sources/XFinder/ColumnBrowserView.swift:14）：

```swift
struct FileRow: View {
    let entry: FileEntry
    @ObservedObject var pane: PaneModel
    let iconSize: Double
    @EnvironmentObject private var model: WorkspaceModel
    // ...
}
```

`FileRow` 实际渲染时只用到 `pane.renaming`、`pane.renameText`、`pane.searchHits`、`pane.dateColumnWidth`、`pane.sizeColumnWidth`、`pane.compactRows` 这几个属性。但因为它绑定的是整个 `pane` 对象，`PaneModel` 中**任一**一个 `@Published` 属性变化（比如改变另一栏的 `showHidden`，或某个无关的 `editText`），都会导致 `FileRow` 所在的整个列表子树重新求值。

这就是本章的核心问题：**`ObservableObject` 是粗粒度的。一个 `@Published` 改动，会让观察该对象的所有视图全部失效，而不管这些视图是否真正读取了改动的属性。** 在 xfinder 这样一个每栏可能有几千个文件、窗口里还有多个栏并列的应用里，这种粗粒度失效是性能瓶颈的主要来源。

## 三跳级联：entries didSet → sortEntries → filterEntries

`PaneModel.entries` 的 `didSet` 会触发 `sortEntries()`（WorkspaceModel.swift:61）：

```swift
@Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
```

`sortEntries()` 排序完成后会调用 `filterEntries()`（WorkspaceModel.swift:374、127、139）：

```swift
private func sortEntries() {
    // ...
    if source.count < 500 {
        (sorted, rowIndices) = Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
        filterEntries()
        return
    }
    // ...异步路径最后也会调用 filterEntries()
}
```

`filterEntries()` 最后会给 `visible` 赋值（WorkspaceModel.swift:420、169、174、184）：

```swift
private func filterEntries() {
    // ...
    if showHidden && (query.isEmpty || isSearch) {
        visible = sorted
        return
    }
    // ...
    visible = Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch)
    // ...异步路径最后也会 self.visible = result
}
```

这意味着，只要外部把新目录的文件列表赋给 `entries`，就会发生一连串：

1. `entries` didSet 发出 `objectWillChange` → 所有观察者重渲染；
2. `sortEntries()` 执行，排序完给 `sorted` 赋值 → 虽然 `sorted` 是 `private` 非 `@Published`，不直接发信号，但...
3. `sortEntries()` 调用 `filterEntries()`，给 `visible` 赋值 → `visible` 是 `@Published`（WorkspaceModel.swift:110），再次发出 `objectWillChange` → 所有观察者**再次**重渲染。

这是一次用户操作导致的三跳 `@Published` 级联，每一跳都可能让视图树重新走一遍。对于显示几千行文件的列表，这三次全量失效的开销是可以感觉到的。

## 双重筛选的浪费

`showHidden` 的 `didSet` 会同时调用 `filterEntries()` 和 `onLocationChange?()`（WorkspaceModel.swift:76）：

```swift
@Published var showHidden = false { didSet { filterEntries(); onLocationChange?() } }
```

而 `filter` 的 `didSet` 只调用 `filterEntries()`（WorkspaceModel.swift:70）：

```swift
@Published var filter = "" { didSet { filterEntries() } }
```

与此同时，`sortEntries()` 内部**也**会调用 `filterEntries()`（WorkspaceModel.swift:384、139）。所以当用户切换“显示隐藏文件”时，`showHidden` 改变触发一次筛选，`sortEntries`（如果因其他原因被触发）又会再筛选一次。同一组数据在一次用户交互里被过滤两遍，第二次的结果会覆盖第一次，第一次的计算完全浪费。

更糟的是，`onLocationChange?()` 会进一步调用 `WorkspaceModel.save()`（WorkspaceModel.swift:1343-1346），把整个工作区布局 JSON 编码一遍。改一个“显示隐藏文件”的开关，不仅筛选两次，还保存一次整个布局。

## loading 的竞态：空状态闪烁

`reload()` 负责从磁盘读取目录内容。它在异步任务完成前就把 `loading` 设为 `false`（WorkspaceModel.swift:499-514）：

```swift
func reload() {
    readTask?.cancel()
    let target = url
    loading = true
    error = nil
    let task = Task.detached(priority: .userInitiated) {
        let entries = try FileService.list(target)
        try Task.checkCancellation()
        return DirectoryContents(entries: entries, freeSpace: FileService.freeSpace(at: target), breadcrumb: FileService.breadcrumb(for: target))
    }
    readTask = task
    Task { [weak self] in
        let result = await task.result
        guard let self, !task.isCancelled else { return }
        self.readTask = nil
        self.loading = false          // ← 这里
        switch result {
        case .success(let contents):
            self.entries = contents.entries
            // ...
        }
    }
}
```

`self.loading = false` 在第 227 行，紧随其后的 `self.entries = contents.entries` 才是把数据真正写进模型。因为 `entries` 的赋值会触发 `sortEntries()` → `filterEntries()` → 设置 `visible`，这整个链条是异步完成的。在 `loading` 已经为 `false` 而 `visible` 还为空的窗口期，界面会按空状态渲染（PaneView.swift:111-120）：

```swift
} else if pane.visible.isEmpty {
    VStack(spacing: 6) {
        Text(pane.filter.isEmpty ? "此文件夹是空的" : "没有符合筛选的项目")
            .font(.headline)
        Text(pane.filter.isEmpty ? "可以从另一栏复制文件过来。" : "地址栏路径没有改变。")
            .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
}
```

用户切换目录时，可能会一瞬间看到“此文件夹是空的”，紧接着文件才出现。这是 `loading` 标志位与实际数据可用时机不一致造成的竞态。更稳妥的做法是只在 `entries` / `visible` 真正赋值后再关闭 loading，或让 loading 与数据写入在同一步提交。

## 手动 objectWillChange.send()：一键全树失效

xfinder 在 `WorkspaceModel.attach(_:)` 里给每个 `PaneModel` 绑定了位置变更回调（WorkspaceModel.swift:1342-1355）：

```swift
private func attach(_ pane: PaneModel) {
    pane.onLocationChange = { [weak self] in
        self?.objectWillChange.send()
        self?.save()
    }
    panes.append(pane)
}
```

每当某个栏的 URL、视图模式、图标大小等通过 `onLocationChange` 通知模型时，`WorkspaceModel` 会手动发一次 `objectWillChange.send()`，并调用 `save()`。手动发送 `objectWillChange` 的含义是：“这个对象的**所有**观察者，全部重新求值，不管用没用到变化的属性。”这是最粗暴的失效方式，相当于对整个工作区模型按下了一次全树刷新按钮。

xfinder 这么做是因为 `PaneModel` 的很多属性变更都需要通知上层 `WorkspaceModel` 做保存和布局同步，而 `ObservableObject` 没有提供“只通知关心某属性”的机制。代价就是：哪怕只改一个栏的 `iconSize`，所有栏的所有行都会重新求值。

## save() 风暴：拖动列宽时每帧重编码整个布局

`WorkspaceModel` 的几个列宽和显示属性都在 `didSet` 里调用 `onLocationChange?()`（WorkspaceModel.swift:42-46）：

```swift
@Published var iconSize: Double { didSet { onLocationChange?() } }
@Published var compactRows: Bool { didSet { onLocationChange?() } }
/// 列表视图列宽（可拖拽调整）
@Published var dateColumnWidth: Double = 85 { didSet { onLocationChange?() } }
@Published var sizeColumnWidth: Double = 52 { didSet { onLocationChange?() } }
```

`onLocationChange` 最终调用 `save()`（WorkspaceModel.swift:1343-1346），而 `save()` 会把整个工作区布局编码成 JSON（WorkspaceModel.swift:2064-2100）：

```swift
func save() {
    guard initialized else { return }
    let data = SavedWorkspace(
        panes: panes.map {
            SavedPane(
                path: $0.url.path,
                showHidden: $0.showHidden,
                view: $0.view,
                iconSize: $0.iconSize,
                compactRows: $0.compactRows,
                dateColumnWidth: $0.dateColumnWidth,
                sizeColumnWidth: $0.sizeColumnWidth
            )
        },
        paneCount: paneCount,
        active: active,
        iconSize: iconSize,
        showSidebar: showSidebar,
        showPathBar: showPathBar,
        showStatus: showStatus,
        showToolbar: showToolbar,
        showInspector: showInspector
    )
    guard let encoded = try? JSONEncoder.sorted.encode(data), encoded != layoutData else { return }
    layoutData = encoded
}
```

用户拖动列宽分隔线时，`dateColumnWidth` 或 `sizeColumnWidth` 会在每一帧都被赋值，每次都触发 `onLocationChange?()` → `save()` → JSON 编码整个 `SavedWorkspace`。好在 `save()` 里有去重保护：`guard encoded != layoutData else { return }`，如果编码结果没变就不写回 `layoutData`，避免了重复的 `UserDefaults` 持久化。但 JSON 编码本身在每一帧仍然发生了，对于包含多个栏、多个列宽的布局来说，这是不必要的 CPU 浪费。

更好的做法是给 `save()` 加节流（throttle）：用户停止拖拽一小段时间后再保存一次，而不是每一帧都编码。

## ObservableObject vs @Observable：粒度的根本差异

Swift 在 macOS 14 引入了新的 Observation 框架，使用 `@Observable` 宏：

```swift
// macOS 14+
@Observable
final class PaneModel {
    var url: URL
    var entries: [FileEntry] = []
    // 无需 @Published，SwiftUI 会自动追踪每个属性的读取
}
```

`@Observable` 的核心优势是**细粒度依赖追踪**：SwiftUI 会记录视图在 `body` 里到底读取了哪个属性，只有真正读取过的属性变化时，才会让该视图重新求值。这直接解决了本章开头说的问题——`FileRow` 只会在它实际用到的 `pane.renaming`、`pane.dateColumnWidth` 等属性变化时刷新，不会因为 `pane.editText` 或无关栏的 `showHidden` 而重渲染。

但是，xfinder 的部署目标是 macOS 13（XFinderApp.swift 的 about 面板里写着“需要 macOS 13 或更高版本”）。`@Observable` 和 Observation 框架需要 macOS 14+，xfinder 目前**不能无条件使用它**。如果要用，需要做可用性守护：

```swift
if #available(macOS 14.0, *) {
    // 使用 @Observable 路径
} else {
    // 回退到 ObservableObject + @Published
}
```

这会让代码维护两套状态机制，复杂度显著增加。所以 xfinder 目前保留 `ObservableObject`，并通过手动优化（比如把常一起变化的属性拆成更小的对象）来缓解粗粒度失效的问题。第 11 章会讲 AppKit 桥接，届时会再提到可用性守护的模式。

## SwiftUI 自己的依赖追踪 vs Combine 的 objectWillChange

需要区分两层机制：

1. SwiftUI 自身的 `@State`、`@Binding`、`@StateObject` 等，是细粒度的。`@State` 的值变化，只会让直接读取它的那个视图重新求值，不会波及兄弟视图。
2. `ObservableObject` + `@Published` 是 Combine 风格的粗粒度机制。对象的 `objectWillChange` 一发，所有通过 `@ObservedObject` / `@EnvironmentObject` 观察它的视图都会失效。

xfinder 里 `@State` 用得比较少（如 `WorkspaceView` 的 `about` 开关、WorkspaceView.swift:7），大部分共享状态都走 `ObservableObject`。所以粗粒度失效在 xfinder 里是常态，而非例外。

## Equatable 与短路重渲染（简述）

如果想在不换 Observation 框架的前提下减少重渲染，可以让模型类或其属性遵循 `Equatable`，并让 SwiftUI 在值未变时跳过更新。SwiftUI 早期有 `EquatableView`，新版通过 `Self` 约束和 `equatable` 修饰符支持。这在 xfinder 里尚未大规模应用，但在 `FileRow` 这种高频重渲染的场景，如果 `entry` 本身没变而只有无关属性变了，通过 `Equatable` 短路可以省掉不少工作。它不是根本解，但比全盘重渲染要好。

## 实践建议：拆分模型与细化粒度

针对 xfinder 的问题，可按以下思路优化：

1. **拆分小型 ObservableObject**。`PaneModel` 里的 `renaming`、`renameText`、`searchHits` 等只与某一行或某个编辑状态相关，可以拆成独立的小对象，让 `FileRow` 只观察它真正需要的那一小块，而不是整个 `PaneModel`。
2. **值传递优于对象传递**。`FileRow` 不需要整个 `PaneModel`，只需要几个属性的当前值。可以把这些值作为普通参数传入，变化时由父视图重新传递新值，而不是让 `FileRow` 持有 `@ObservedObject`。
3. **节流保存操作**。`save()` 不应在每一帧列宽拖拽时都执行 JSON 编码，可以用 `Task` + `sleep` 或 `DispatchQueue` 做防抖，只在用户停止操作后保存。
4. **修正 loading 竞态**。只在 `entries` / `visible` 真正赋值后再设置 `loading = false`，避免空状态闪烁。
5. **避免手动 objectWillChange.send()**。尽量让 `@Published` 属性自己发信号，不要在 `onLocationChange` 里手动广播全对象变更，除非确实需要整个工作区重渲染。
6. **有条件地迁移到 @Observable**。如果未来把最低支持版本提到 macOS 14，可以逐步把 `PaneModel` 改为 `@Observable`，获细粒度追踪带来的性能提升，而不必重写整个应用。

下面是一个 ❌/❌ 反例与 ✅ 正例的对照：

```swift
// ❌ 反例：FileRow 观察整个 PaneModel，无关属性变化也会重渲染
struct FileRow: View {
    let entry: FileEntry
    @ObservedObject var pane: PaneModel   // pane 的任意 @Published 变化都会触发
    // ...
}
```

```swift
// ✅ 正例：只把 FileRow 真正需要的值作为参数传入，或拆成更小的 ObservableObject
struct FileRow: View {
    let entry: FileEntry
    let isRenaming: Bool
    let renameText: String
    let dateColumnWidth: Double
    let sizeColumnWidth: Double
    let compactRows: Bool
    // 只有这些值变了，本行才会重新求值
    // ...
}
```

## 小结

- `ObservableObject` + `@Published` 靠 `objectWillChange` 通知 SwiftUI，被观察对象的任一属性变更都会让所有观察视图重新求值。
- `@Published` 是粗粒度的：`PaneModel` 有二十多个属性，`FileRow` 只用其中几个，却会因任一属性变动重渲染。
- `entries didSet → sortEntries() → filterEntries()` 是一次三跳级联，每跳都可能触发全树失效。
- `showHidden` 和 `filter` 的 `didSet` 会重复调用 `filterEntries()`，造成两次筛选；再加上 `onLocationChange` → `save()`，一次开关操作就可能筛选两次并保存一次整个布局。
- `reload()` 在第 227 行把 `loading = false` 放在异步数据写入之前，会导致空状态闪烁。
- `attach(_:)` 里手动调用 `objectWillChange.send()`，是一键全树失效，代价高昂。
- 拖动列宽时 `save()` 每帧都编码整个 JSON 布局，虽有 `encoded != layoutData` 去重，但编码开销仍在。
- `@Observable`（macOS 14+）支持细粒度依赖追踪，能直接解决上述粗粒度问题，但 xfinder 面向 macOS 13，目前不能无条件使用。
- SwiftUI 的 `@State`/`@Binding` 是细粒度的，`ObservableObject` 是粗粒度的，两者不要混淆。
- 优化方向：拆小模型、值传递代替对象观察、节流保存、修正 loading 竞态、避免手动发信号、有条件迁移 `@Observable`。

## 练习

1. 打开 `macos/Sources/XFinder/WorkspaceModel.swift`（约第 30-64 行），数一数 `PaneModel` 里的 `@Published` 属性有多少个，并列出哪些属性是 `FileRow`（`macos/Sources/XFinder/WorkspaceView.swift` 约第 1203 行）实际渲染时真正读取的。
2. 在 `macos/Sources/XFinder/WorkspaceModel.swift` 的 `reload()` 中（约第 227 行），把 `self.loading = false` 移到 `self.entries = contents.entries` 之后，观察切换目录时空状态闪烁是否减少。
3. 给 `macos/Sources/XFinder/WorkspaceModel.swift` 的 `save()` 加一个简单的防抖节流（例如用 `Task` 延迟 0.3 秒再执行编码），并验证拖动列宽分隔线时不再每帧编码 JSON。
4. 在 `macos/Sources/XFinder/WorkspaceView.swift` 的 `FileRow`（约第 1203 行），把 `@ObservedObject var pane: PaneModel` 改成只传入该行需要的几个值（如 `isRenaming`、`renameText`、`dateColumnWidth` 等），观察无关属性变化时该行是否不再重渲染。
5. 在 `macos/Sources/XFinder/WorkspaceModel.swift` 的 `attach(_:)` 中（约第 767 行），暂时注释掉 `self?.objectWillChange.send()`，观察哪些界面刷新停止了，从而理解手动信号对哪些视图产生了影响。

## 下一章 →

下一章是 `11-appkit-bridge.md`：第 11 章 AppKit 桥接，讲 xfinder 如何在 SwiftUI 窗口里嵌入命令式的 AppKit 工具栏、全局事件监听和剪贴板操作，以及两种范式的边界在哪里。
