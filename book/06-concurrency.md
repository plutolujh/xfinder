# 第 6 章 并发：Swift 5.9 的核心范式

如果说闭包是 Swift 的快递网络，协议是接口标准，那么**并发**就是 Swift 的交通规则：多条车道、红绿灯、转弯让行。没有规则，多线程编程就是地狱。

xfinder 的每一次目录读取、文件传输、标签更新都在并发里完成。理解 `Task.detached`、`async/await`、取消机制、actor，才能写出不冻结主线程、不泄漏内存、不出错的 xfinder。

## 本章目标

读完这一章，你应该能够：

- 写出 `Task.detached`、`Task { }`、`async let` 等基本并发结构
- 区分逃逸闭包与非逃逸闭包，何时用 `@escaping`，何时不用
- 用 `[weak self]` / `[unowned self]` 打破 retain cycle，防止内存泄漏
- 正确使用 `try await` 让错误跨 Actor 边界传递
- 理解 `nonisolated`、`@MainActor`、`isolated` 三个 actor 关键字的作用与边界
- 使用 `Task.cancel()` / `Task.checkCancellation()` 实现协作式取消
- 阅读 xfinder 的四个排序/筛选任务（`readTask`、`searchTask`、`sortTask`、`filterTask`）及其并发陷阱

## 前置知识

第 1 章：结构体、类、函数；第 3 章：闭包、逃逸闭包、`map`/`filter`/`sorted`；第 4 章：协议、`Identifiable`、`Hashable`、`Sendable`。

---

## 6.1 Swift 的并发模型：三大支柱

Swift 5.5 引入的并发系统基于三个概念：

1. **`async` / `await`**：让异步代码看起来像同步代码，避免回调地狱。
2. **`Task`**：把代码放进任务队列，控制生命周期和取消。
3. **`actor`**：保护可变状态，防止数据竞争。

这是 Java 的 `thread` + `synchronized`、C 的 `pthread` + `mutex` 相比的一次质的飞跃。

### `async` / `await`

```swift
// 同步写法（阻塞）
let data = try Data(contentsOf: url)

// 异步写法（不阻塞）
let data = try await Data(contentsOf: url)
```

`await` 会挂起当前任务，直到 await 的异步操作完成。挂起时，主线程不会阻塞，可以去处理别的事（比如绘制 UI、响应用户输入）。

xfinder 里最常见的 `await` 用法：

```swift
let listing = try await FileService.list(url)
// ...（此时主线程还在响应点击、绘制 UI）
```

`macos/Sources/XFinder/FileService.swift:974`（`transfer`）和 `WorkspaceModel.swift:387`（`reload`）。

### `Task`：结构化并发的容器

```swift
// fire-and-forget
Task {
    let result = someAsyncWork()
    // 结果用在别处
}

// 有返回值，且可以取消
let task = Task { () -> Int in
    return await someWork()
}
// 稍后：task.cancel()，或检查 task.isCancelled
```

xfinder 里最典型的用法是 `WorkspaceModel.readTask`：

```swift
readTask = Task.detached(priority: .userInitiated) {
    // 在后台读取文件列表，不阻塞 UI
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:128`。

Task 的关键属性：
- `task.isCancelled`：检查任务是否被取消
- `task.cancel()`：请求取消任务
- `task.value`：等待任务完成并拿到返回值（非 throwing 任务）
- `await task.value`：等待 throwing 任务完成

### `actor`：线程安全的类

```swift
actor WorkspaceActor {
    var entries: [FileEntry] = []
    func update(entries: [FileEntry]) {
        self.entries = entries  // 自动同步，无数据竞争
    }
}
```

actor 让类的所有属性默认都线程安全。`self` 在 actor 方法里引用时，会自动检查是否在 actor 域内。跨 actor 边界传递需要 `await`。

xfinder 里用得很少——大部分状态用 `@Published` + `Task.detached` + `Task { [weak self] }` 方案，因为 actor 的语义边界有时不符合文件系统 IO 的访问模式。

---

## 6.2 逃逸闭包 vs 非逃逸闭包

函数参数中的闭包默认是**非逃逸**的：它只能在函数执行期间调用，函数返回后就失效了。

```swift
func perform(_ work: () -> Void) {
    work()  // 在函数内部立即调用
    // work 在此之后不能再用
}
```

如果要在函数返回后仍调用闭包，必须标 `@escaping`：

```swift
var callbacks: [() -> Void] = []

func register(_ callback: @escaping () -> Void) {
    callbacks.append(callback)  // 存进数组，以后调用
}
```

如果不加 `@escaping`，编译器会报错，因为 `callbacks.append` 让闭包「逃出了」函数作用域。

### xfinder 里的逃逸闭包

`FileService.transferInBackground` 把同步函数包进 `withCheckedThrowingContinuation`，传给串行队列：

```swift
static func transferInBackground(
    op: TransferOp,
    sources: [URL],
    dest: URL,
    policy: ConflictPolicy
) async throws -> Bool {
    try await withCheckedThrowingContinuation { continuation in
        ioQueue.async {
            do {
                let result = try transfer(op: op, sources: sources, dest: dest, policy: policy)
                continuation.resume(returning: result)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
```

`macos/Sources/XFinder/FileService.swift:815-821`。

闭包 `{ continuation in ... }` 被 `ioQueue.async` 捕获并在后台线程执行，它是逃逸的。

`Task.detached` 里的闭包同样是逃逸的，因为 detached task 会在当前作用域结束后继续运行。

---

## 6.3 retain cycle（循环引用）与 `[weak self]` / `[unowned self]`

当闭包捕获 `self`，而 `self` 又持有闭包（比如存进属性），就形成**循环引用**，两者永远不会释放。

### 典型陷阱：`Task.detached` 捕获 `self`

```swift
func reload() {
    readTask = Task.detached {
        let listing = try FileService.list(self.url)  // 捕获 self
        // ...
    }
}
```

如果 `PaneModel`（`self`）被 `readTask` 闭包捕获，而 `readTask` 又被 `PaneModel` 持有，就形成了循环：`PaneModel → readTask → Task → closure → self → PaneModel`。

### 解法：`[weak self]` + `guard let`

```swift
readTask = Task.detached(priority: .userInitiated) {
    let listing = try FileService.list(url)
    Task { [weak self] in
        guard let self else { return }  // self 被销毁了，直接退出
        self.entries = listing
        self.loading = false
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:387-398`。

### `weak` vs `unowned`

| | `weak` | `unowned` |
|---|---|---|
| 引用类型 | 必须是可选（`Self?`） | 非可选 |
| 对象被销毁后 | 自动变 nil | 访问会立即崩溃 |
| 适用场景 | 闭包可能比 self 短 | 闭包一定不会比 self 长 |

xfinder 里的主线程回调几乎都用 `[weak self]`，因为 detached task 的生命周期不可控。

> **最佳实践**
>
> - 只要闭包可能在 `self` 被释放后仍被调用，就在捕获列表加 `[weak self]`。
> - 用 `guard let self else { return }` 解包，绝对不要用 `self!`。
> - 如果明确知道闭包一定在 self 之前释放（某些 UI 回调），可用 `[unowned self]`，但风险更高。

---

## 6.4 任务取消：协作式取消

Swift 的任务取消是**协作式**的：你需要在代码里主动检查 `Task.isCancelled` 或 `Task.checkCancellation()`，任务不会自动停止。

### `Task.checkCancellation()`

在长循环里每 N 项检查一次：

```swift
FileService.filtered entries检查：
```swift
// macos/Sources/XFinder/WorkspaceModel.swift:469-477
func filtered(_ entries: [FileEntry], predicate: (FileEntry) -> Bool) -> [FileEntry] {
    var visible: [FileEntry] = []
    for entry in entries {
        if Task.isCancelled { return [] }  // 被取消了立即停止
        if predicate(entry) { visible.append(entry) }
    }
    return visible
}
```

`FileService.list` 每 256 条记录检查一次：

```swift
// macos/Sources/XFinder/FileService.swift:625
try Task.checkCancellation()  // 每 256 个文件检查一次
```

### `Task.detached` 的取消问题

`C1`（在原始报告中标记）：`sortTask` 不检查取消。

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:387-397
let task = Task.detached(priority: .userInitiated) {
    Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
    // ...（全量排序，不检查取消）
}
```

`SortEntries` 里确实有取消检查：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:393
guard sortTask?.isCancelled ?? true else { return }
```

但 `ordered` 内部的 `sorted { }` 是纯计算，不检查 `Task.isCancelled`。快速切换排序键会队列 N 个 full sort，只用最后一个结果，但 CPU 仍会被burn。

### xfinder 的取消实践

`search()` 会先取消旧任务，再启动新任务：

```swift
func search() {
    searchTask?.cancel()  // 请求取消旧任务
    let root = url
    let query = filter
    let task = Task.detached(priority: .utility) { FileService.search(root: root, query: query) }
    searchTask = task
    Task { [weak self] in
        let hits = await task.value
        guard let self, !task.isCancelled, self.filter == query else { return }
        self.searchHits = hits
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:673-688`。

 guard `self.filter == query` 是防止旧搜索结果覆盖新搜索的弱链，`searchTask?.cancel()` 才是真正的取消请求。更健壮的做法是用 monotonic `tagSearchID UUID`（`openTag` 的模式），见第 7 章。

---

## 6.5 actor 与 @MainActor：隔离与跨界

### `@MainActor`

```swift
@MainActor
func updateEntry(_ entry: FileEntry) {
    // 在这个方法里，self 就在主 Actor 域内
    // 可以安全地访问 @Published 属性，触发 SwiftUI 重绘
}
```

xfinder 的所有 `@Published` 属性（`entries`、`searchHits`、`error`、`freeSpace` 等）都在 `@MainActor` 上。UI 更新、用户交互，都在主线程完成。

`WorkspaceModel` 是 `@MainActor, ObservableObject`。它的所有 `@Published` 属性变化，都会自动通知 SwiftUI 视图重绘。

### 跨 Actor 边界的 `try await`

当从后台任务抛错到主 Actor 时，用 `try await`：

```swift
// 在后台 Task.detached 里：
let error = FileError.failed("网络超时")

// 在主Actor的 do/catch 里（如 WorkspaceModel.transfer）：
do {
    let didTransfer = try await FileService.transferInBackground(...)
} catch {
    show(error.localizedDescription)  // 在主线程 toast
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:1549-1563`。

### `nonisolated`（xfinder 的设计选择）

```swift
// macos/Sources/XFinder/FileService.swift:42
// FileService 是一个纯静态函数的 namespace，故意非 actor 孤立
// 这样它可以在 Task.detached 中被任何 actor 调用，无需跨 actor 边界的 await
```

`FileService` 故意非 actor 孤立（`nonisolated`），以便在 `Task.detached`、`DispatchQueue.async` 等任何并发上下文中调用。它自己的模型类型（`FileEntry`、`VolumeInfo` 等）是 `Sendable`，所以跨任务边界传递安全。

> **最佳实践**
>
> - UI 相关的代码（访问 `@Published`、`SwiftUI` 视图）都在 `@MainActor`。
> - 纯计算、文件系统 IO 放在 `Task.detached`（非 actor 孤立）执行。
> - 跨 actor 边界用 `try await`，捕获并处理错误。
> - `nonisolated` 静态函数（如 `FileService.list`、`FileService.transfer`）可以在任何并发上下文安全调用，前提是它们的参数/返回值都是 `Sendable`。

---

## 6.6 xfinder 的四大并发任务

`WorkspaceModel` 有四个主要的 `Task` 属性，对应四个不同的并发场景：

| 任务 | 位置 | 触发条件 | 500-item 阈值 |
|---|---|---|---|
| `readTask` | `:69` | `reload()`、`addPane()` | 同步（<500） |
| `searchTask` | `:70` | `search()` | 同步（<500） |
| `sortTask` | `:71` | `sortEntries()` | detached（≥500） |
| `filterTask` | `:72` | `filtered()` | detached（≥500） |

`macos/Sources/XFinder/WorkspaceModel.swift:128-131`。

### `readTask`：目录列表 + 免费空间

```swift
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
    self.loading = false
    switch result {
    case .success(let contents):
        self.entries = contents.entries
        self.freeSpace = contents.freeSpace
        self.breadcrumb = contents.breadcrumb
        if self.searchHits == nil, !self.selection.isEmpty {
            self.selection.formIntersection(contents.entries.map(\.url))
        }
    case .failure(let error):
        self.entries = []
        self.freeSpace = nil
        self.selection = []
        self.error = error.localizedDescription
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:499-530`。

- 外层 `Task.detached`：在后台读取文件系统（耗时操作）。
- 内层 `Task { [weak self] }`：切回主 Actor，更新 `@Published` 属性。

### `searchTask`：递归名称搜索

```swift
func search() {
    searchTask?.cancel()
    let root = url
    let query = filter
    let task = Task.detached(priority: .utility) { FileService.search(root: root, query: query) }
    searchTask = task
    Task { [weak self] in
        let hits = await task.value
        guard let self, !task.isCancelled, self.filter == query else { return }
        self.searchHits = hits
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:673-688`。

- `searchTask?.cancel()`：先取消旧搜索任务。
- `FileService.search`：在后台递归搜索，最多 4000 个文件或 200 个命中。
- `guard !task.isCancelled`：检查任务是否被取消。
- `self.filter == query`：防止旧搜索结果覆盖新搜索。

### `sortTask`：排序（有陷阱）

```swift
private func sortEntries() {
    sortTask?.cancel()
    sortTask = nil
    let source = searchHits ?? entries
    let foldersFirst = searchHits == nil
    let key = sortKey
    let ascending = sortAscending
    // 降到 500 项就异步排序，避免主线程卡顿
    if source.count < 500 {
        (sorted, rowIndices) = Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
        filterEntries()
        return
    }
    let task = Task.detached(priority: .userInitiated) {
        Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
    }
    sortTask = task
    Task { [weak self] in
        let result = await task.value
        guard let self, !task.isCancelled else { return }
        (self.sorted, self.rowIndices) = result
        self.sortTask = nil
        self.filterEntries()
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:374-398`。

**已知问题（C1）**：`ordered` 内部的 `sorted { }` 不检查 `Task.isCancelled`。快速切换排序键会队列 N 个 full sort，CPU 浪费。对比 `filtered`（:189-205）会在每 256 条记录检查一次 `Task.isCancelled`。

### `filterTask`：过滤（有陷阱）

```swift
nonisolated private static func filtered(
    _ source: [FileEntry],
    query: String,
    showHidden: Bool,
    isSearch: Bool
) -> [FileEntry] {
    var result: [FileEntry] = []
    result.reserveCapacity(source.count)
    for (index, entry) in source.enumerated() {
        if index.isMultiple(of: 256), Task.isCancelled { return [] }
        if (showHidden || !entry.hidden) &&
            (query.isEmpty || isSearch || entry.name.localizedCaseInsensitiveContains(query)) {
            result.append(entry)
        }
    }
    return result
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:458-477`。

`filtered` 方法会在每 256 条记录检查 `Task.isCancelled`。但 `sortEntries` 读取 `searchHits ?? entries` 时，如果 `searchHits` 在 detached task 完成前变化，closure 可能持有旧数据——不过 `sortEntries` 里有 `sortTask?.cancel()` 处理，所以算是 OK。

---

## 6.7 `nonisolated` 的正确使用

xfinder 里的 `FileService` 是典型的 `nonisolated` 用法：

```swift
// macos/Sources/XFinder/FileService.swift:387
enum FileService {
    static let fm = FileManager.default
    
    // 所有函数都是静态的，不依赖实例状态
    // 故意不标 @MainActor，以便在任何并发上下文调用
    
    static func list(_ url: URL) throws -> [FileEntry] { ... }
    static func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) throws -> Bool { ... }
    // ...
}
```

这 250 多行模型类型定义和服务函数，完全不涉及 actor 隔离，可以在 `Task.detached`、`DispatchQueue.global()`、UI 回调里任意调用。

> **最佳实践**
>
> - `nonisolated` 静态函数：纯计算、文件系统 IO、不依赖实例状态。保证所有属性/返回值都是 `Sendable`。
> - `@MainActor` 类：UI 相关的状态、用户交互。所有 `@Published` 属性都应该在 `@MainActor` 上。
> - 跨 actor 切换：`try await` + `MainActor.assumeIsolated`（如果你确定已经在主 actor 上）或直接 `await MainActor.run { ... }`。

---

## 6.8 小结

- `async` / `await`：让异步代码像同步代码，不阻塞主线程。
- `Task`：结构化并发的容器，支持 `cancel()`、`isCancelled`、`value`。
- `actor`：保护可变状态，防止数据竞争。xfinder 里用得少，多用 `Task.detached` + `{[weak self]}`。
- `[weak self]` / `[unowned self]`：打破 retain cycle，`weak` 更安全、更常用。
- `Task.checkCancellation()` / `Task.isCancelled`：协作式取消，在长循环里定期检查。
- `@MainActor`：UI 相关代码的归宿。`nonisolated` 静态函数：纯计算/IO，可在任何并发上下文调用。

> **最佳实践速查**
>
> - UI 更新 → `@MainActor` + `@Published`。
> - 后台文件系统 IO → `Task.detached`（非 actor）+ `FileService`（`nonisolated` 静态函数）。
> - 长循环里检查 `Task.isCancelled` 或 `Task.checkCancellation()` 以支持取消。
> - 闭包捕获 `self` → `[weak self]` + `guard let self`，防止循环引用。
> - 跨 actor 错误 → `try await`，在调用方的 `do/catch` 里处理。

## 练习

1. **识别并发模型**：在 `macos/Sources/XFinder/WorkspaceModel.swift` 里列出 `readTask`、`searchTask`、`sortTask`、`filterTask`、`placesTask`、`tagSearchTask` 六个 Task 属性，说明每一个的优先级、触发条件、是同步还是 detached，以及是否有 `500-item` 阈值。

2. **改写 `sortEntries` 取消检查**：给 `WorkspaceModel.sortEntries` 的 `Task.detached` 闭包加上每 1000 项检查一次 `Task.isCancelled`，如果被取消则提前返回空数组。对比改前改后，如果用户在排序完成前切换了排序键，行为会怎样？

3. **验证 `weak self`**：在 `WorkspaceModel.reload()` 的内层 `Task { [weak self] in ... }` 中，如果把 `guard let self else { return }` 改成 `if let self = self`，当 pane 被关闭而 task 仍在后台运行时，会怎样？写出改完后的代码片段。

4. **跨 Actor 错误传递**：`FileService.transferInBackground` 把同步 `throw` 转成 `async throws`，再由 `WorkspaceModel.transfer` 用 `try await` 接收。试写一段代码把 `FileError.conflict` 从后台任务抛到主 actor，并在主 actor 的 `do/catch` 里用 `show(error.localizedDescription)` 弹出 toast。

5. **跑现有测试**：执行 `cd macos && swift test --filter PerformanceTests`，确认大目录过滤响应测试通过。这是验证 `sortTask`/`filterTask` 500-item 阈值的关键测试。

---

**下一章** → [第 7 章 Actor 与并发模型深入](07-actors.md)

并发解决「多线程如何不崩」的问题；第 7 章 进一步深入 actor、isolated、Sendable 三个概念，以及 xfinder 里具体的并发设计决策。把 Chapter 6 的基础扎实掌握后，再深入理解为什么 xfinder 把 `FileService` 设计成 `nonisolated` 静态函数的 namespace。
