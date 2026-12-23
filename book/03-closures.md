# 第 3 章 闭包、函数与高阶抽象

如果可选值是 Swift 的基础设施，那么**闭包**就是它的快递网络：把一段行为打包，交给别人在未来的某个时刻执行。

xfinder 里，闭包无处不在：

```swift
readTask = Task.detached(priority: .userInitiated) {
    let listing = try FileService.list(url)
    // ...
    Task { [weak self] in
        self?.didLoad(listing)
    }
}
sorted(by: { (lhs: FileEntry, rhs: FileEntry) -> Bool in
    lhs.name.localizedCompare(rhs.name) == .orderedAscending
})
visible = entries.filter { !$0.hidden }
```

`macos/Sources/XFinder/WorkspaceModel.swift:387`、`:120-140`、`:189`

理解闭包的逃逸（escaping）、捕获（capture）和所有权，才能看懂 xfinder 的后台读取、排序、搜索是如何不冻结主线程的。本章从闭包语法讲起，讲到高阶函数，最后聊闭包循环引用如何导致内存泄漏。

## 本章目标

读完这一章，你应该能够：

- 写出标准的闭包表达式，并理解尾随闭包语法
- 区分 `@escaping` 和非逃逸闭包，知道 `Task.detached` 里的闭包为什么必须是逃逸的
- 用捕获列表 `[weak self]` / `[unowned self]` 打破 retain cycle
- 熟练使用 `map` / `filter` / `reduce` / `sorted(by:)` / `compactMap`
- 理解 `@autoclosure` 何时有用，何时滥用
- 读懂 xfinder 里 `sortEntries` / `filterEntries` / `sorted` 的闭包逻辑

## 前置知识

第 1 章：函数定义、参数标签、返回类型；第 2 章：可选值与 `guard let`。

---

## 3.1 闭包是什么

Swift 里，函数是一等公民：可以把函数赋给变量、传给另一个函数、作为返回值。闭包（Closure）是「可以捕获周围变量的函数片段」。

### 基本语法

```swift
let greet = { (name: String) -> String in
    "Hello, \(name)"
}
greet("Swift")  // "Hello, Swift"
```

闭包表达式的完整形式：

```swift
{ (参数) -> 返回类型 in
    语句
}
```

如果编译器能推断出参数和返回类型，可以省略：

```swift
let names = ["Alice", "Bob", "Charlie"]
let sorted = names.sorted { s1, s2 in
    s1 < s2
}
// 甚至可以省略参数名，用 $0, $1：
let sorted2 = names.sorted { $0 < $1 }
```

### 尾随闭包

如果闭包是函数的最后一个参数，可以把它写在括号外面：

```swift
// 等价
DispatchQueue.main.async {
    print("主线程")
}

DispatchQueue.main.async(execute: {
    print("主线程")
})
```

xfinder 里大量使用尾随闭包配合 `Task.detached`：

```swift
readTask = Task.detached(priority: .userInitiated) {
    let listing = try FileService.list(url)
    // ...
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:387`

---

## 3.2 捕获：闭包如何「记住」外部变量

闭包不仅能执行代码，还能**捕获**定义它时周围的变量和常量，在稍后的执行时仍能使用。

```swift
func makeCounter() -> () -> Int {
    var count = 0
    return {
        count += 1
        return count
    }
}
let c = makeCounter()
c()  // 1
c()  // 2
```

这里返回的闭包捕获了 `count`，每次调用都递增它。

### 捕获的语义

Swift 闭包捕获的是**引用**，不是值的拷贝。如果捕获的是一个 class 实例，闭包会持有它（retain），直到闭包本身被释放。

这就是内存泄漏的根源，见 3.4 节。

---

## 3.3 逃逸与非逃逸：`@escaping`

函数参数中的闭包默认是**非逃逸（non-escaping）**的：它只能在函数执行期间被调用，函数返回后就不能再用了。

```swift
func perform(_ work: () -> Void) {
    work()  // 在函数内部立即调用
    // work 在这里之后不能再被调用
}
```

如果要把闭包存起来，以后再调用（比如存进数组、交给 `Task.detached`、作为回调），必须标 `@escaping`：

```swift
var callbacks: [() -> Void] = []

func register(_ callback: @escaping () -> Void) {
    callbacks.append(callback)  // 存起来，以后调用
}
```

不加 `@escaping` 编译器会报错，因为 `callbacks.append` 让闭包「逃出了」函数作用域。

### xfinder 里的逃逸闭包

`FileService.transferInBackground` 把同步的 throwing 函数包进 `withCheckedThrowingContinuation`，传给串行队列异步执行：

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

`macos/Sources/XFinder/FileService.swift:815-827`

这里的 `{ continuation in ... }` 是一个逃逸闭包，它被 `ioQueue.async` 捕获并在稍后的线程上执行。

`Task.detached` 里的闭包同样是逃逸的，因为 detached task 会在当前作用域结束后继续运行。

---

## 3.4 循环引用：`[weak self]` 与 `[unowned self]`

当闭包捕获了 `self`，而 `self` 又持有闭包时，就会形成**循环引用（retain cycle）**，两者永远不会被释放。

### 典型陷阱

```swift
class PaneModel {
    var readTask: Task<..., Never>?
    
    func reload() {
        readTask = Task.detached {
            let listing = try FileService.list(self.url)  // 捕获 self
            Task {
                self.entries = listing  // 再次捕获 self
            }
        }
    }
}
```

如果 `readTask` 被 `PaneModel` 持有，而 detached task 里的闭包又捕获了 `self`（`PaneModel`），就形成了循环：`PaneModel → readTask → Task → closure → self → PaneModel`。

### 解法：弱引用捕获

```swift
readTask = Task.detached(priority: .userInitiated) {
    let listing = try FileService.list(url)
    Task { [weak self] in
        guard let self else { return }
        self.entries = listing
        self.loading = false
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:387-398`

`[weak self]` 表示：闭包里的 `self` 是可选的弱引用，不会增加 `PaneModel` 的引用计数。如果 `PaneModel` 被销毁了，`self` 变成 nil，`guard let self else { return }` 让闭包安全退出，不会崩溃。

### `weak` vs `unowned`

| | `weak` | `unowned` |
|---|---|---|
| 类型 | 必须是可选（`Self?`） | 非可选 |
| 对象销毁后 | 自动变 nil | 访问会崩溃 |
| 适用 | 闭包可能比 self 短生命 | 闭包一定不会比 self 长 |

xfinder 里的主线程回调几乎都用 `[weak self]`，因为 detached task 的生命周期不可控，`self` 可能先被销毁。

> **最佳实践**
>
> - 只要闭包可能在 `self` 被释放后仍被调用（`Task.detached`、`DispatchQueue.async`、回调、Completion handler），就在捕获列表加 `[weak self]`。
> - 用 `guard let self else { return }` 解包，不要用 `self!`。
> - 如果明确知道闭包一定在 self 之前释放（比如某些 UI 回调），可用 `[unowned self]` 避免可选解包，但风险更高。

---

## 3.5 高阶函数：map / filter / reduce / sorted / compactMap

Swift 的数组和可选值都提供高阶函数，让你用「声明式」方式处理集合，而不是写 `for` 循环。

### `map` —— 逐元素变换

```swift
let paths = entries.map { $0.url.path }
```

### `filter` —— 逐元素筛选

xfinder 用 `filter` 隐藏文件：

```swift
visible = entries.filter { !$0.hidden }
```

`macos/Sources/XFinder/WorkspaceModel.swift:470`（`filtered` 方法内部）

### `compactMap` —— 变换并过滤 nil

这是 `map` + 过滤 nil 的组合，xfinder 里用它读取卷信息：

```swift
return urls.compactMap { url in
    let values = try? url.resourceValues(forKeys: Set(keys))
    return VolumeInfo(...)
}
```

`macos/Sources/XFinder/FileService.swift:410-419`

如果 `try?` 失败，返回 nil，被 `compactMap` 过滤掉。最终得到一个不含 nil 的 `[VolumeInfo]`。

### `sorted(by:)` —— 自定义排序

xfinder 的 `ordered` 方法（排序核心）：

```swift
nonisolated private static func ordered(_ source: [FileEntry], foldersFirst: Bool, key: String, ascending: Bool) -> ([FileEntry], [URL: Int]) {
    let rows = source.sorted { a, b in
        if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
        let order: ComparisonResult
        switch key {
        case "size":
            order = a.size == b.size ? .orderedSame : (a.size < b.size ? .orderedAscending : .orderedDescending)
        case "mtime": order = a.modified.compare(b.modified)
        case "kind": order = a.kind.localizedStandardCompare(b.kind)
        default: order = a.name.localizedStandardCompare(b.name)
        }
        return ascending ? order == .orderedAscending : order == .orderedDescending
    }
    var index: [URL: Int] = [:]
    index.reserveCapacity(rows.count)
    for (offset, row) in rows.enumerated() { index[row.url] = offset }
    return (rows, index)
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:459-476`

这个闭包比看起来复杂，因为它要处理三件事：**文件夹优先**（`foldersFirst`）、**按 key 选择比较方式**（`switch key`）、**升降序**（`ascending`）。闭包把这段逻辑限制在一个作用域里，不会污染外层的 `sortKey`、`sortAscending` 属性。

注意 `key` 是 `String` 而不是枚举 —— 这正是第 1 章末尾批评的「魔法字符串」问题。这里 `default` 分支兜住所有非预期值，落到按名称排序，所以拼错 `"size"` 成 `"szie"` 不会崩溃，只会静默地按名称排。

### `reduce` —— 累积计算

```swift
let totalSize = entries.reduce(0) { $0 + $1.size }
```

xfinder 里没大量用 `reduce`，但计算目录总大小、选中文件总大小时很合适。

---

## 3.6 `@autoclosure`：自动包裹表达式

`@autoclosure` 让调用方可以直接传表达式，而不需要写 `{}` 包成闭包：

```swift
func logIfTrue(_ condition: @autoclosure () -> Bool, message: String) {
    if condition() {
        print(message)
    }
}

// 调用时直接传表达式，不用写 { ... }
logIfTrue(x > 0, message: "x 是正数")
```

Swift 标准库里 `assert(_:_:file:line:)` 和 `||` / `&&` 都用了 `@autoclosure`。

xfinder 里没有大量使用 `@autoclosure`，但 `show(_:)` toast 的调用方式类似——直接传字符串，不需要包成闭包。

> **最佳实践**
>
> `@autoclosure` 看起来很方便，但滥用会让代码难以阅读：调用方看不出表达式被延迟求值了。只在「表达式可能不需要求值」且「调用方直观地期望直接传值」时才用，比如断言、日志条件、短路求值。

---

## 3.7 xfinder 里闭包的真实模式

把前面的知识串起来，看 xfinder 里最典型的闭包使用模式。

### 模式 1：后台加载 + 主线程回写

```swift
readTask = Task.detached(priority: .userInitiated) {
    let listing = try FileService.list(url)
    let freeSpace = try FileService.freeSpace(at: url)
    Task { [weak self] in
        guard let self else { return }
        self.entries = listing
        self.freeSpace = freeSpace
        self.loading = false
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:387-412`

闭包 1（外层）：在后台线程执行文件系统读取，不阻塞 UI。
闭包 2（内层 `Task`）：切回主线程，更新 `@Published` 属性，触发 SwiftUI 重绘。

### 模式 2：搜索 + 可选链 + 守卫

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

`macos/Sources/XFinder/WorkspaceModel.swift:673-688`

- `searchTask?.cancel()`：可选链，如果 `searchTask` 为 nil 就什么都不做。
- `FileService.search(root:query:)`：在后台递归搜索，最多 4000 个文件或 200 个命中。
- `guard let self`：弱引用捕获，防止 pane 被关闭后回写。
- `!task.isCancelled`：检查任务是否已被取消，避免过期结果覆盖新结果。

---

## 小结

- 闭包是可捕获上下文变量的函数片段，Swift 里函数是一等公民
- 尾随闭包语法让 `Task.detached { ... }` 这样写起来很自然
- 默认闭包是非逃逸的；存起来以后调用要标 `@escaping`
- `[weak self]` 打破 retain cycle，`guard let self` 安全解包
- `map` / `filter` / `compactMap` / `sorted(by:)` / `reduce` 是集合处理的主力
- `compactMap` 适合「变换 + 过滤 nil」，xfinder 读取卷信息就这么用
- `@autoclosure` 自动把表达式包成闭包，适合断言和日志，但别滥用

## 练习

1. **识别逃逸闭包**：在 `macos/Sources/XFinder/FileService.swift` 里找出所有带 `@escaping` 的闭包参数，说明每一个为什么需要逃逸。

2. **改写 `sortEntries`**：`WorkspaceModel.sortEntries` 目前用 `Task.detached` 排序。把排序闭包里的逻辑提取成一个独立的纯函数 `sortEntries(_:key:ascending:foldersFirst:) -> [FileEntry]`，不依赖任何实例状态。然后在 `sortEntries` 里调用它。

3. **防止循环引用**：给 `WorkspaceModel.reload()` 里的 `Task.detached` 内层 `Task` 加上 `[weak self]`，并把 `self.entries = ...` 改成 `guard let self else { return }` 风格。对比改前改后，如果 pane 在排序完成前被关闭，会发生什么？

4. **用 `compactMap` 重构**：`WorkspaceModel.filterEntries` 里的隐藏文件过滤目前用 `filter { !$0.hidden }`。把它改成用 `compactMap` 实现同等功能（提示：这不太自然，思考为什么 `filter` 更合适，`compactMap` 更适合什么场景）。

5. **跑一次排序测试**：执行 `cd macos && swift test --filter FileTransferTests`，确认现有测试通过。然后在 `WorkspaceModel.swift` 里临时把 `sortEntries` 里的 `Task.detached` 改成同步执行，观察对 10,000 个文件目录的 UI 响应影响（可参考 `PerformanceTests.testLargeDirectoryFilteringResponsiveness`）。

---

**下一章** → [第 4 章 协议与泛型：Swift 的抽象核心](04-protocols.md)

闭包解决「传递行为」的问题；协议与泛型解决「抽象数据类型」的问题。xfinder 的 `FileEntry`、`SidebarFavorite`、`VolumeInfo` 都遵循 `Identifiable`、`Hashable`、`Codable`，下一章讲这些协议是如何设计和使用的。
