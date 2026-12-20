# 第 8 章 性能优化：主线程、500-item 阈值与懒加载

性能不是「锦上添花」，它是文件管理器的核心功能。用户打开一个包含一万个文件的目录，期待的是瞬间出现列表，而不是转圈等待。xfinder 的性能设计围绕一个原则：**主线程只做 UI，后台做所有耗时工作**。

本章讲 xfinder 里的性能关键点：500-item 阈值、异步排序/过滤、懒加载容器、列宽拖拽的 save() 风暴、以及 `objectWillChange` 全树失效。这些不仅是性能问题，也是章 6、章 7 并发知识的实战应用。

## 本章目标

读完这一章，你应该能够：

- 解释 xfinder 为什么在 500 项以下同步处理，500 项以上异步处理
- 理解 `sortTask`、`filterTask`、`readTask`、`searchTask` 四个任务的性能权衡
- 识别 `LazyVGrid` / `List` 懒加载如何避免万级数据卡主线程
- 找出 `save()` 风暴：拖动列宽时每帧 JSON 编码整个布局
- 识别 `objectWillChange.send()` 导致的全树失效
- 给出可测量的性能优化建议，并能在 xfinder 代码里定位具体位置

## 前置知识

第 6 章：并发基础、`Task.detached`、`async/await`、协作式取消；第 7 章：`@MainActor`、`nonisolated`、`Sendable`；第 9 章：`List`、`LazyVGrid`、`ForEach`；第 10 章：`ObservableObject`、`@Published`、`objectWillChange`。

---

## 8.1 500-item 阈值：同步 vs 异步的分水岭

xfinder 有一个核心性能决策：**500 个文件以下同步处理，500 个及以上异步处理**。这个阈值出现在两个地方：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:125
if source.count < 500 {
    (sorted, rowIndices) = Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
    filterEntries()
    return
}

// macos/Sources/XFinder/WorkspaceModel.swift:173
if source.count < 500 {
    visible = Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch)
    return
}
```

### 为什么选 500？

下面 500 个文件，同步排序 + 过滤耗时微小（通常 < 10ms），直接在主线程完成，代码简单，不需要 task 管理。

500 个及以上，同步处理会阻塞主线程，UI 会卡顿。此时工作交给 `Task.detached`，结果回来再回主线程更新 UI。

### 500-item 阈值的问题

这个魔法数字出现了两次，没有命名常量。如果以后要调整阈值，需要改两处，容易漏改。更好的做法是：

```swift
private static let asyncThreshold = 500

if source.count < Self.asyncThreshold { ... }
```

### 性能测试

`PerformanceTests.testLargeDirectoryFilteringResponsiveness` 验证了 10,000 个文件的过滤响应。这是回归测试，确保阈值逻辑没有退化。

---

## 8.2 四个并发任务的性能特征

`WorkspaceModel` 有四个 `Task` 属性，对应四种不同的耗时操作：

| 任务 | 位置 | 触发 | 优先级 | 500-item 阈值 |
|---|---|---|---|---|
| `readTask` | `:69` | `reload()`、`addPane()` | `.userInitiated` | 无（始终异步） |
| `searchTask` | `:70` | `search()` | `.utility` | 无（始终异步） |
| `sortTask` | `:71` | `sortEntries()` | `.userInitiated` | ≥500 |
| `filterTask` | `:72` | `filtered()` | `.userInitiated` | ≥500 |

`macos/Sources/XFinder/WorkspaceModel.swift:69-72`。

### readTask：目录读取

`FileService.list` 读取目录所有条目，每个条目都要 `stat` 获取大小、修改时间、类型等。这是最耗时的操作之一，始终异步执行，不阻塞 UI。

### searchTask：递归搜索

`FileService.search` 递归遍历目录树，最多 4000 个文件或 200 个命中，然后停止。搜索可能持续数秒，必须异步，并且支持取消（用户切换搜索词时取消旧任务）。

### sortTask：排序

排序是 O(n log n)，在 10,000 个文件时明显可感知。≥500 项时异步执行，但已知问题：**`ordered` 内部的 `sorted { }` 不检查 `Task.isCancelled`**，快速切换排序键会队列 N 个 full sort，CPU 浪费（C1 问题）。

### filterTask：过滤

过滤是 O(n)，检查每个文件是否隐藏、是否匹配搜索词。`filtered` 方法每 256 个文件检查一次 `Task.isCancelled`，支持取消。

---

## 8.3 LazyVGrid / List：懒加载避免万级数据卡死

xfinder 同一个窗口里既用 `List`，又用 `LazyVGrid`（WorkspaceView.swift:1035 和 1049）：

```swift
// 列表视图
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

```swift
// 图标视图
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

`List` 和 `LazyVGrid` 都是**懒加载**容器：只为屏幕可见部分创建视图。如果文件夹里有一万个文件，非懒容器（如直接用 `VStack` 放一万个 `FileRow`）会在首次渲染时创建一万个视图对象，卡死主线程；懒容器只创建可见区域需要的几十个，滚动时复用。

这就是 xfinder 能在大目录里保持流畅的原因之一。

> **最佳实践**
>
> - 大数据量（>100 项）一定用懒容器：`List`、`LazyVGrid`、`LazyHStack`、`LazyVStack`。
> - 避免在 `body` 里直接用 `ForEach(0..<n)` 创建大量子视图，除非 n 很小。

---

## 8.4 save() 风暴：拖动列宽时每帧 JSON 编码

`WorkspaceModel` 的几个列宽和显示属性都在 `didSet` 里调用 `onLocationChange?()`：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:51-55
@Published var iconSize: Double { didSet { onLocationChange?() } }
@Published var compactRows: Bool { didSet { onLocationChange?() } }
@Published var dateColumnWidth: Double = 85 { didSet { onLocationChange?() } }
@Published var sizeColumnWidth: Double = 52 { didSet { onLocationChange?() } }
```

`onLocationChange` 最终调用 `save()`（WorkspaceModel.swift:768-771），而 `save()` 会把整个工作区布局编码成 JSON（WorkspaceModel.swift:1089-1113）：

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
        // ...
    )
    guard let encoded = try? JSONEncoder.sorted.encode(data), encoded != layoutData else { return }
    layoutData = encoded
}
```

用户拖动列宽分隔线时，`dateColumnWidth` 或 `sizeColumnWidth` 会在**每一帧**都被赋值，每次都触发 `onLocationChange?()` → `save()` → JSON 编码整个 `SavedWorkspace`。

好在 `save()` 里有去重保护：`guard encoded != layoutData else { return }`，如果编码结果没变就不写回 `layoutData`，避免了重复的 `UserDefaults` 持久化。但 JSON 编码本身在每一帧仍然发生了，对于包含多个栏、多个列宽的布局来说，这是不必要的 CPU 浪费。

### 更好的做法

给 `save()` 加**节流（throttle）**：用户停止拖拽一小段时间后再保存一次，而不是每一帧都编码。

```swift
// 伪代码示例
private var saveTask: Task<Void, Never>?

private func saveThrottled() {
    saveTask?.cancel()
    saveTask = Task {
        try? await Task.sleep(nanoseconds: 300_000_000) // 0.3秒
        guard !Task.isCancelled else { return }
        save()
    }
}
```

---

## 8.5 objectWillChange 全树失效

`ObservableObject` + `@Published` 是粗粒度的：一个属性变了，所有观察该对象的视图都会重新求值。

`PaneModel` 有二十多个 `@Published` 属性，但 `FileRow` 只用其中几个（`renaming`、`renameText`、`searchHits`、`dateColumnWidth`、`sizeColumnWidth`、`compactRows`）。因为 `FileRow` 绑定的是整个 `pane` 对象（WorkspaceView.swift:1205），`PaneModel` 中**任一**一个 `@Published` 属性变化，都会导致 `FileRow` 所在的整个列表子树重新求值。

更糟的是，`attach(_:)` 里手动调用 `objectWillChange.send()`（WorkspaceModel.swift:769），这是一键全树失效：

```swift
private func attach(_ pane: PaneModel) {
    pane.onLocationChange = { [weak self] in
        self?.objectWillChange.send()
        self?.save()
    }
    panes.append(pane)
}
```

每当某个栏的 URL、视图模式、图标大小等通过 `onLocationChange` 通知模型时，`WorkspaceModel` 会手动发一次 `objectWillChange.send()`，让**整个工作区**所有观察视图全部重新求值。

### 三跳级联

`entries didSet → sortEntries() → filterEntries()` 是一次三跳 `@Published` 级联（WorkspaceModel.swift:31, 127, 139, 162, 169, 174, 184）：

1. `entries` 赋值 → `didSet` 触发 `sortEntries()` → `objectWillChange` 发送
2. `sortEntries()` 完成 → 调用 `filterEntries()` → 给 `visible` 赋值 → `objectWillChange` 再次发送

每一跳都可能让视图树重新走一遍。对于显示几千行文件的列表，这三次全量失效的开销是可以感觉到的。

---

## 8.6 loading 竞态：空状态闪烁

`reload()` 在异步任务完成前就把 `loading` 设为 `false`（WorkspaceModel.swift:227）：

```swift
Task { [weak self] in
    let result = await task.result
    guard let self, !task.isCancelled else { return }
    self.readTask = nil
    self.loading = false          // ← 第 227 行
    switch result {
    case .success(let contents):
        self.entries = contents.entries  // 数据真正写入
    // ...
    }
}
```

`self.loading = false` 在 `self.entries = contents.entries` 之前。因为 `entries` 的赋值会触发 `sortEntries()` → `filterEntries()` → 设置 `visible`，这整个链条是异步完成的。在 `loading` 已经为 `false` 而 `visible` 还为空的窗口期，界面会按空状态渲染（WorkspaceView.swift:958-966）：

```swift
} else if pane.visible.isEmpty {
    VStack(spacing: 6) {
        Text(pane.filter.isEmpty ? "此文件夹是空的" : "没有符合筛选的项目")
        // ...
    }
}
```

用户切换目录时，可能会一瞬间看到“此文件夹是空的”，紧接着文件才出现。

### 修复方案

只在 `entries` / `visible` 真正赋值后再设置 `loading = false`，或让 `loading` 与数据写入在同一步提交。

---

## 8.7 性能优化清单

针对 xfinder 的性能问题，可按以下思路优化：

| 问题 | 位置 | 优化方向 |
|---|---|---|
| 500-item 阈值魔法数字 | WorkspaceModel.swift:125, 173 | 提取为 `static let asyncThreshold = 500` |
| `sortTask` 不检查取消 | WorkspaceModel.swift:143-160 | 在 `ordered` 里每 N 项检查 `Task.isCancelled` |
| `save()` 风暴 | WorkspaceModel.swift:51-55, 1089-1113 | 加节流，只在用户停止拖拽后保存 |
| `objectWillChange.send()` 全树失效 | WorkspaceModel.swift:769 | 避免手动广播，依赖 `@Published` 自己的信号 |
| 三跳 `@Published` 级联 | WorkspaceModel.swift:31, 127, 139, 162 | 合并 `sortEntries` + `filterEntries` 为一次 `visible` 赋值 |
| `loading` 竞态 | WorkspaceModel.swift:227 | 在 `entries` 赋值后再设 `loading = false` |
| `FileRow` 观察整个 `PaneModel` | WorkspaceView.swift:1205 | 拆成只传需要的值，或用 `@Observable`（macOS 14+） |
| `model.cut.contains` O(n) per row | WorkspaceView.swift:1027 | 改成 `Set<URL>`，O(1) 查找 |

> **最佳实践**
>
> - 性能优化先测量，再猜测。用 Instruments 的 Time Profiler 找出真正的热点。
> - 主线程只做 UI，所有文件系统 IO、排序、过滤都放 `Task.detached`。
> - 大数据量用懒容器（`List`、`LazyVGrid`）。
> - 频繁触发的操作（拖拽列宽、搜索输入）加防抖/节流。
> - 避免粗粒度的 `objectWillChange.send()`，依赖 `@Published` 的细粒度信号。

---

## 小结

- 500-item 阈值：500 项以下同步，500 项以上异步，避免主线程卡顿。
- 四个并发任务（`readTask`、`searchTask`、`sortTask`、`filterTask`）分别对应目录读取、搜索、排序、过滤。
- `List`、`LazyVGrid` 是懒加载容器，避免万级数据创建大量视图对象。
- `save()` 风暴：拖动列宽时每帧 JSON 编码整个布局，应加节流。
- `objectWillChange.send()` 是一键全树失效，代价高昂，应避免。
- 三跳 `@Published` 级联（entries → sortEntries → filterEntries）导致多次全树重渲染。
- `loading` 竞态导致空状态闪烁，应在数据写入后再关闭 loading。
- 性能优化：拆小模型、值传递、节流保存、懒加载、避免粗粒度失效。

## 练习

1. **测量主线程阻塞**：在 `WorkspaceModel.reload()` 里，把 `FileService.list` 调用从 `Task.detached` 移到主线程同步执行，然后打开一个包含几千个文件的目录，观察 UI 是否卡顿。还原后确认异步执行恢复流畅。

2. **提取 500-item 常量**：把 `WorkspaceModel.swift:125` 和 `:173` 里的 `500` 提取为 `private static let asyncThreshold = 500`，两处都用这个常量。验证编译通过。

3. **给 `sortTask` 加取消检查**：在 `WorkspaceModel.ordered` 的 `sorted { }` 闭包里，每处理 1000 个元素检查一次 `Task.isCancelled`，如果被取消则提前返回。验证快速切换排序键时 CPU 占用下降。

4. **给 `save()` 加节流**：用 `Task` 延迟 0.3 秒再执行 `save()`，验证拖动列宽分隔线时不再每帧编码 JSON。

5. **跑性能测试**：执行 `cd macos && swift test --filter PerformanceTests`，确认大目录过滤响应测试通过。这是验证 500-item 阈值逻辑的关键测试。

---

**下一章** → [第 9 章 SwiftUI 入门与心智模型](09-swiftui.md)

性能让 xfinder「快」，SwiftUI 让它「好看且好用」。第 9 章讲 SwiftUI 的声明式心智模型、属性包装器所有权、懒加载容器，以及 xfinder 里声明式与命令式 AppKit 并存的边界。
