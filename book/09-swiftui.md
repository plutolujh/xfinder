# 第 9 章 SwiftUI 入门与心智模型

打开 xfinder，你会看到一个窗口里并排摆着多个目录栏，每栏有顶部的筛索框、中间的文件列表、底部的路径栏，窗口顶部还有一个 AppKit 风格的工具栏。这整个界面是用 SwiftUI 写的，但它不是简单堆砌控件的结果。SwiftUI 的核心心智模型和 xfinder 的实际代码息息相关：一份好的 SwiftUI 代码，从声明式描述出发，把数据流看成单向，把视图看成对状态的“配方”，而不是直接操作屏幕上的像素。

如果你之前写过 UIKit 或 AppKit，可能会习惯“先找到控件，再改它的属性”。在 SwiftUI 里，这行不通。xfinder 的文件列表行在用户切换筛选条件时会自动刷新，不是因为某处调用了 `reloadData()`，而是因为 `body` 被重新求值，返回了一份新的界面配方。理解这一点，才能读懂后面章节里状态管理那些避免不必要刷新的讨论。

## 本章目标

读完本章，你能：

- 用 `body` 的“描述而非创建”心智模型解释为什么 SwiftUI 视图可以频繁重新求值。
- 把 xfinder 的声明式上下文菜单和命令式 AppKit 工具栏对比，说明两种范式的差别。
- 正确选择 `@State`、`@Binding`、`@StateObject`、`@ObservedObject`、`@EnvironmentObject`、`@Environment`、`@FocusState`，并说清各自的所有权规则。
- 解释 `@StateObject` 与 `@ObservedObject` 的关键区别，以及 xfinder 为什么在 `WorkspaceWindow` 里用前者，在 `PaneView` 里用后者。
- 说明 `ViewBuilder`、修饰符顺序、一些 View、Lazy 容器、ForEach 身份、Sheet 与 `item:` 等在 xfinder 中的真实用法。
- 看懂 `directoryPanes` 里 `GeometryReader` + `ScrollViewReader` 的权变写法，并知道它是妥协而非理想方案。

## 前置知识

- 第 1～8 章：Swift 基础语法、结构体与类、闭包、属性包装器、Combine 的基本概念。

## 声明式心智模型：body 是配方，不是视图

SwiftUI 视图遵循 `View` 协议，只需要实现一个 `body` 属性：

```swift
var body: some View { ... }
```

这里最容易误解的一点是：`body` 返回的**不是一个屏幕上的视图对象**，而是一份“界面配方”。SwiftUI 框架会拿着这份配方，决定在屏幕上创建、更新或销毁什么。`body` 会被 SwiftUI 重新求很多次——每次相关状态变化都会触发。所以 `body` 里不应该放副作用，也不应该试图“修改已经画在屏幕上的东西”。

xfinder 的 `WorkspaceView.body` 就是一份配方（macos/Sources/XFinder/WorkspaceView.swift:11-35）：

```swift
var body: some View {
    VStack(spacing: 0) {
        HSplitView {
            if model.showSidebar {
                SidebarView()
                    .frame(minWidth: 140, idealWidth: 174, maxWidth: 400, maxHeight: .infinity)
            }
            directoryPanes
            if model.showInspector {
                InspectorView(pane: model.current)
                    .frame(minWidth: 180, idealWidth: 235, maxWidth: 360, maxHeight: .infinity)
            }
        }
        if let transfer = model.transferLabel {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(transfer).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .font(.caption)
            .padding(8)
            .background(.bar)
        }
        if model.showStatus { StatusBar(pane: model.current) }
    }
    .background(Color(nsColor: .windowBackgroundColor))
    // ...
}
```

注意这里没有任何“找到边栏控件，然后把它隐藏”的代码。`if model.showSidebar` 只是在配方里包含或排除 `SidebarView`，剩下的交给 SwiftUI。当 `showSidebar` 变化，SwiftUI 重新求 `body`，得到新的配方，把差异反映到屏幕上。这是声明式编程：你描述“在什么状态下界面长什么样”，而不是“状态变了之后要一步步改界面”。

## 声明式 vs 命令式：xfinder 里两种范式并存

xfinder 大部分界面是声明式的，但它的窗口顶部工具栏用的是命令式 AppKit。这是一个很好的对比教材。

在 xfinder 的上下文菜单里，一个“打开”按钮是这样声明的（macos/Sources/XFinder/WorkspaceView.swift:1090）：

```swift
.contextMenu {
    Button("打开") { model.open(entry, in: pane) }
    Button("复制路径") { model.copyPaths([entry.url]) }
    Button("快速查看") { model.preview([entry.url]) }
    // ...
}
```

这里没有代码去“创建菜单项”“添加到菜单”“设置目标动作”。你只声明：菜单里有哪些按钮，点击后调用什么。菜单的展示、布局、高亮，都由 SwiftUI 根据状态自行处理。

与此同时，xfinder 的工具栏是命令式 AppKit（XFinderApp.swift:82-84）：

```swift
Button("自定工具栏…") {
    NSApp.keyWindow?.runToolbarCustomizationPalette(nil)
}
```

这是直接告诉 AppKit：“立刻打开工具栏自定义面板。”这符合 AppKit 的命令式风格：找到窗口，找到工具栏，调用一个方法让它做某事。

两种范式在同一个窗口里共存，这在过渡期项目里很常见。最佳实践是：优先用 SwiftUI 的声明式描述，只有在需要调用没有 SwiftUI 对应物的 AppKit API 时，才退回命令式。不要把命令式思维带进 `body` 里——不要在 `body` 中去“查找视图并修改属性”，那会和 SwiftUI 的重新求值机制打架。

## 属性包装器：谁拥有谁

SwiftUI 的状态系统靠属性包装器来建立所有权。下面是 xfinder 里真实使用的七个包装器，以及每一个的所有权规则。

### @State — 视图拥有值

`@State` 表示值由当前视图拥有，生命周期和视图绑定。xfinder `WorkspaceView` 用它记录“关于”弹窗是否显示（WorkspaceView.swift:9）：

```swift
@State private var about = false
```

规则：`@State` 的值只在当前视图内部使用，不要从外部读写。如果子视图需要改它，把 `@Binding` 传下去。

### @Binding — 树中的引用

`@Binding` 不拥有值，它是对父视图（或其他拥有者）值的引用。xfinder `PaneView` 把筛选框绑定到 `pane.filter` 上（WorkspaceView.swift:926）：

```swift
TextField("筛选此目录", text: $pane.filter)
```

`$pane.filter` 产生一个 `Binding<String>`。子视图通过这个引用读写，但真正的值还在 `PaneModel` 里。`Binding` 的含义是：“我拥有读写权，但不拥有生命周期。”

### @StateObject — 视图拥有对象生命周期

`@StateObject` 表示当前视图创建并拥有一个 `ObservableObject`，该对象在视图整个生命周期内只创建一次，不会在 `body` 重新求值时被重建。这是 `@StateObject` 与 `@ObservedObject` 最关键的区别。

xfinder 的根窗口用 `@StateObject` 创建 `WorkspaceModel`（XFinderApp.swift:19）：

```swift
@StateObject private var model = WorkspaceModel()
```

`WorkspaceModel` 是整个窗口的数据中心，由 `WorkspaceWindow` 创建，必须在窗口存活期间一直存在。如果用 `@ObservedObject`，每次 `WorkspaceWindow.body` 重新求值都可能新建一个 `WorkspaceModel`，状态全丢，所以这里必须用 `@StateObject`。

### @ObservedObject — 观察他人拥有的对象

`@ObservedObject` 表示对象由别人拥有，当前视图只负责观察。xfinder `PaneView` 接收一个已经存在的 `PaneModel`（WorkspaceView.swift:916）：

```swift
@ObservedObject var pane: PaneModel
```

`PaneModel` 是由 `WorkspaceModel` 创建的（见第 10 章），`PaneView` 只是把它接过来显示。`PaneView` 不负责创建 `pane`，也不能决定它何时销毁。

> 关键区别：`@StateObject` 拥有生命周期（创建一次，伴随视图）；`@ObservedObject` 只观察（由外部创建和销毁）。混淆两者是 SwiftUI 初学者最常犯的错误，会导致状态莫名其妙丢失，或对象被反复重建。

### @EnvironmentObject — 从环境树注入

`@EnvironmentObject` 让视图从 SwiftUI 环境中获取一个已经由祖先视图注入的对象。xfinder 在 `WorkspaceWindow.body` 里注入 `model`（XFinderApp.swift:24）：

```swift
WorkspaceView()
    .environmentObject(model)
```

然后 `WorkspaceView`、`PaneView`、`FileRow` 等都通过 `@EnvironmentObject` 拿到同一个 `WorkspaceModel`（WorkspaceView.swift:8, 918, 1207）。这避免了把 `model` 一层层通过初始化器传下来。

### @Environment — 读取系统或自定义环境值

`@Environment` 读取环境值，如 `dismiss`、`colorScheme`、`locale` 等。xfinder `ViewOptions` 用它关闭当前 sheet（ViewOptions.swift:7）：

```swift
@Environment(\.dismiss) private var dismiss
```

这属于“读取上下文”，不拥有值，也不创建对象。

### @FocusState — 追踪焦点

`@FocusState` 把焦点状态绑定到视图。xfinder `PaneView` 用它追踪筛选框是否聚焦（WorkspaceView.swift:920）：

```swift
@FocusState private var filterFocused: Bool
```

当筛选框获得焦点，`PaneView` 会通知模型把当前栏设为活跃（WorkspaceView.swift:930-932）。

## ViewBuilder：让多个子视图能一起出现

SwiftUI 的很多容器（如 `VStack`、`HStack`、`List`）接受一个 `@ViewBuilder` 闭包，允许你在里面写多个子视图，好像它们是一个整体。`@ViewBuilder` 把这些子视图拼成一个单一的 `some View` 返回。

xfinder `SidebarView` 利用 `ViewBuilder` 在 `List` 里渲染多个分区（WorkspaceView.swift:298-310）：

```swift
List {
    ForEach(model.sidebarSectionOrder) { section in
        sidebarSection(section)
    }
    Text("拖到此处放在末尾")
        // ...
}
.listStyle(.sidebar)
```

`List` 的内容是一个 `ViewBuilder` 闭包，里面可以混用 `ForEach`、静态文本等。如果没有 `ViewBuilder`，你就只能返回一个单一视图，无法在容器里列出多项。

## 修饰符顺序很重要

SwiftUI 修饰符是按顺序包裹视图的，顺序不同，结果不同。xfinder 给整个 `WorkspaceView` 加了两层背景（WorkspaceView.swift:36-41）：

```swift
.background(Color(nsColor: .windowBackgroundColor))
.background {
    QuickLookPreviewHost(item: $model.previewItem, items: model.previewURLs)
        .frame(width: 0, height: 0)
}
```

第一个 `.background` 把窗口背景涂成标准窗口色；第二个 `.background` 把一个零尺寸的 QuickLook 预览宿主叠在上面。如果调换顺序，预览宿主可能被第一层背景覆盖或布局出错。

PathBar 也有类似的链式调用（WorkspaceView.swift:1479-1481）：

```swift
.padding(.horizontal, 9)
.padding(.vertical, 6)
.background(model.active == index ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor))
```

先加内边距，再加背景。如果把 `.background` 放在 `.padding` 前面，背景就不会覆盖边距区域，视觉上会有错位。写修饰符时，请按“从内向外、从内容到装饰”的顺序排列。

## List、ForEach、LazyVGrid：懒与非懒

容器决定了渲染开销。xfinder 同一个窗口里既用 `List`，又用 `LazyVGrid`（WorkspaceView.swift:1035 和 1049）：

```swift
List(selection: $pane.selection) {
    ForEach(pane.visible) { entry in
        FileRow(entry: entry, pane: pane, iconSize: pane.iconSize)
            .tag(entry.url)
            .opacity(model.cut.contains(entry.url) ? 0.4 : 1)
            .onDrag { model.fileProvider(for: entry, in: pane) }
    }
}
.listStyle(.inset(alternatesRowBackgrounds: true))
```

列表视图用 `List`，适合纵向滚动的单列内容。

图标视图用 `LazyVGrid`（WorkspaceView.swift:1047-1103）：

```swift
LazyVGrid(columns: [GridItem(.adaptive(minimum: max(80, pane.iconSize + 34)))], spacing: 12) {
    ForEach(pane.visible) { entry in
        VStack(spacing: 6) {
            Image(nsImage: fileIcon(for: entry))
                .resizable()
                .frame(width: pane.iconSize, height: pane.iconSize)
            // ...
        }
    }
}
```

`List` 和 `LazyVGrid` 都是懒加载的：只为屏幕可见部分创建视图。如果文件夹里有一万个文件，非懒容器（如直接用 `VStack` 放一万个 `FileRow`）会在首次渲染时创建一万个视图对象，卡死主线程；懒容器只创建可见区域需要的几十个，滚动时复用。这就是 xfinder 能在大目录里保持流畅的原因之一。

## ForEach 和身份：为什么用 `\.element.id` 而不是偏移量

`ForEach` 需要知道每项的身份，以便在数据变化时只更新受影响的行。xfinder 在 `directoryPanes` 里这样写（WorkspaceView.swift:86）：

```swift
ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
    PaneView(pane: pane, index: index)
        .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
}
```

这里用 `id: \.element.id`，也就是每个 `PaneModel` 的 `id` 属性，而不是数组下标 `index`。原因是：如果中间某个栏被删除了，下标会发生位移，SwiftUI 就会误以为后面所有栏都变了，导致错误的动画或状态丢失。用稳定的 `id`，SwiftUI 能准确对应“哪个栏哪里去了”。

## some View：视图层的类型擦除

`var body: some View` 表示 `body` 返回某个符合 `View` 协议的具体类型，但编译器和调用者不需要知道具体是什么。这是“类型擦除”：SwiftUI 只关心它符合 `View`，不关心它内部是 `VStack` 还是 `if` 分支。

这使得 `body` 可以返回不同分支的视图（如 `if model.showSidebar { SidebarView() }`），只要所有分支都符合 `View`。第 4 章会更深入地讲 `some` 和泛型，这里先知道：`some View` 是 SwiftUI 视图声明的标准写法，不必在每个 `body` 里指明具体返回类型。

## Binding 的创建：$ 从哪里来

`$pane.filter`、`$model.showViewOptions` 里的 `$` 是 Swift 自动合成的 `Binding`。当你对一个 `@State`、`@Published` 或 `@ObservedObject` 的属性加前缀 `$`，SwiftUI 就会合成一个读写该属性的 `Binding`。

xfinder 把 `ViewOptions` sheet 绑定到 `model.showViewOptions`（WorkspaceView.swift:55）：

```swift
.sheet(isPresented: $model.showViewOptions) { ViewOptions(pane: model.current) }
```

`$model.showViewOptions` 是对 `WorkspaceModel.showViewOptions`（一个 `@Published` Bool）的读写引用。当用户点“完成”，`ViewOptions` 通过 `dismiss()` 关闭 sheet，同时 `showViewOptions` 被设为 `false`，SwiftUI 根据新值隐藏 sheet。

## Sheet、Alert、Overlay：用 item: 传递可识别载荷

SwiftUI 有两种展示 sheet 的方式：`isPresented:` 用于没有载荷的简单开关；`item:` 用于传递一个 `Identifiable` 对象作为载荷。

xfinder 里多个 sheet 都用 `item:`（WorkspaceView.swift:56-59）：

```swift
.sheet(item: $model.tagEdit) { TagsSheet(request: $0) }
.sheet(item: $model.comparison) { DirectoryComparison(request: $0) }
.sheet(item: $model.conflict) { ConflictSheet(request: $0) }
.sheet(item: $model.transferTarget) { TransferTargetSheet(request: $0) }
```

`model.conflict` 是 `ConflictRequest?`，它符合 `Identifiable`。当 `conflict` 从 `nil` 变成一个具体请求时，SwiftUI 自动弹出 `ConflictSheet`，并把请求当作参数传进去。用 `isPresented:` 就无法把这个“哪个冲突”的信息带进 sheet，所以 xfinder 选 `item:`。

这是一个值得记住的规则：弹窗需要携带具体数据时，用 `item:` 配合 `Identifiable`；只需要显示/隐藏时，用 `isPresented:`。

## 菜单：commands 与 CommandMenu（简述）

xfinder 的菜单栏由 `XFinderCommands` 定义，通过 `.commands { XFinderCommands() }` 注册（XFinderApp.swift:12）。`CommandMenu` 用来创建“显示”“前往”这样的自定义菜单（XFinderApp.swift:76、102）。菜单项里用 `Button` 声明动作，和 SwiftUI 其他地方一致。本章不展开，第 12 章会专门讲菜单和快捷键。

## 生命周期修饰符：task、onChange、onReceive、onDrag、onDrop

SwiftUI 提供一组修饰符把视图生命周期与业务逻辑连起来。

`WorkspaceView` 用 `.task`、`onChange`、`onReceive` 处理各种事件（WorkspaceView.swift:66-77）：

```swift
.onReceive(NotificationCenter.default.publisher(for: .xfinderAbout)) { note in
    if note.object as? WorkspaceModel === model { about = true }
}
.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
    model.refreshPlaces()
}
.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
    model.reloadAll()
}
.onReceive(NotificationCenter.default.publisher(for: .xfinderFilesChanged)) { note in
    if let folders = note.userInfo?["folders"] as? [URL] { model.reloadAffected(folders) }
}
```

- `.onReceive`：订阅 Combine 发布者，适合响应系统通知（如磁盘挂载、文件变化）。
- `.onChange(of:)`：监听某个值的变化（XFinderApp.swift:27 用于把布局数据写回 `SceneStorage`）。
- `.task(id:)`：在视图出现时启动异步任务，视图消失时自动取消。PathBar 用它做路径补全防抖（WorkspaceView.swift:1486-1495）。
- `.onDrag` / `.onDrop`：拖放。`PaneView` 使用 `.onDrop` 接收文件拖入（WorkspaceView.swift:990-993），`FileRow` 使用 `.onDrag` 提供拖出源（WorkspaceView.swift:1040）。

这些修饰符让你在声明式视图里安全地插入命令式的副作用，但要注意：副作用越多，`body` 越难以推理。尽量把业务逻辑留在模型里，视图只负责触发。

## 一个权变写法：directoryPanes 的 GeometryReader + ScrollViewReader

xfinder 的多栏布局用了一个比较 hacky 的组合（WorkspaceView.swift:80-109）：

```swift
private var directoryPanes: some View {
    GeometryReader { geometry in
        let minimum = CGFloat(model.paneCount * 265 + max(0, model.paneCount - 1))
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HSplitView {
                    ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                        PaneView(pane: pane, index: index)
                            .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: max(minimum, geometry.size.width), height: geometry.size.height)
                .overlay {
                    if minimum > geometry.size.width {
                        HStack(spacing: 1) {
                            ForEach(model.panes) { pane in
                                Color.clear.frame(width: 265).id(pane.id)
                            }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
            .onChange(of: model.current.id) { id in
                if minimum > geometry.size.width { scroll.scrollTo(id) }
            }
        }
    }
}
```

这里要解决的问题是：`HSplitView` 放在横向 `ScrollView` 里时，SwiftUI 不会正确把分割视图的总宽度作为滚动内容宽度，导致栏数增多时右边的栏滚不到。xfinder 的 workaround 是：当内容宽度超过屏幕时，叠加一排 `Color.clear` 的不可见 spacer，每个 spacer 宽 265 且带上 pane id，作为滚动锚点；再用 `ScrollViewReader.scrollTo(_:)` 把活跃栏滚进可视区。

诚实地说，这不是理想的 SwiftUI 写法。`GeometryReader` 读取容器尺寸、`HSplitView` 在滚动容器内的尺寸行为不确定、不可见 spacer 当锚点——这些都是对框架局限的补丁。如果你在新项目里写多栏布局，优先考虑 `NavigationSplitView` 或自定义 `Layout` 协议（macOS 14+），不要盲目复制这种 spacer 锚点。xfinder 保留它是因为需要支持 macOS 13 且要尽快上线，权衡的结果是可维护性稍低，但功能可用。

## 小结

- `body` 返回的是界面配方，不是屏幕上的视图对象，会被 SwiftUI 反复求值。
- 声明式描述“什么”，命令式 AppKit 描述“做什么”；xfinder 上下文菜单声明式，工具栏命令式，两者并存但不要混在 `body` 里。
- `@State`：视图拥有值。`@Binding`：引用他人值。`@StateObject`：视图拥有对象生命周期。`@ObservedObject`：观察他人对象。`@EnvironmentObject`：从环境树注入。`@Environment`：读取环境值。`@FocusState`：追踪焦点。
- `@StateObject` 创建一次并伴随视图；`@ObservedObject` 不创建对象。xfinder `WorkspaceWindow` 用 `@StateObject` 创建 `WorkspaceModel`，`PaneView` 用 `@ObservedObject` 接收 `PaneModel`。
- `@ViewBuilder` 让容器里能写多个子视图。
- 修饰符顺序影响结果，按“从内向外、内容到装饰”排列。
- `List`、`LazyVGrid` 都是懒容器，适合大数据量；非懒容器在一万项时会卡主线程。
- `ForEach` 用稳定 `id`（如 `\.element.id`），不要用数组下标。
- 弹窗携带数据用 `item:`（需 `Identifiable`），只开关用 `isPresented:`。
- `directoryPanes` 的 spacer 锚点是针对 macOS 13 `HSplitView` + 滚动容器尺寸问题的 workaround，不是模板。

## 练习

1. 在 `macos/Sources/XFinder/WorkspaceView.swift` 中找到 `directoryPanes`（约第 80 行），把 `Color.clear.frame(width: 265).id(pane.id)` 的 spacer 改成 `Text(pane.url.lastPathComponent).font(.caption2).id(pane.id)`，观察滚动锚点是否仍可用，并说明为什么原代码用不可见颜色。
2. 打开 `macos/Sources/XFinder/XFinderApp.swift`（第 19 行），把 `@StateObject private var model = WorkspaceModel()` 改成 `@ObservedObject`，运行后切换目录栏或刷新，观察状态是否丢失，并还原。
3. 在 `macos/Sources/XFinder/WorkspaceView.swift` 的 `FileRow`（约第 1203 行），把 `.opacity(model.cut.contains(entry.url) ? 0.4 : 1)` 改成一个固定值 `1`，再改回去，体会 `@ObservedObject` 观察整个 `PaneModel` 时，无关属性变化也会导致行重新求值。
4. 给 `SidebarView` 新增一个声明式的 `Button`，点击后把 `model.showSidebar` 取反，验证边栏显示/隐藏无需命令式控制（约第 279 行）。

## 下一章 →

下一章是 `10-observation.md`：第 10 章 状态管理与视图失效，讲 xfinder 如何用 `ObservableObject` 和 `@Published` 传播状态，以及由此带来的性能问题。
