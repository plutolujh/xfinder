# 第 7 章 Actor 与并发模型深入

第 6 章讲了 Swift 并发的基础：`async/await`、`Task`、`@MainActor`、`nonisolated`、协作式取消。本章进一步深入，讨论三个决定并发代码是否正确、是否高效的核心概念：**`actor`**、**`Sendable`**、**`isolated`**。

在 xfinder 里，这些概念直接决定了 `Task.detached` 能不能安全读文件、`WorkspaceModel` 的 `@Published` 属性能不能被后台写、以及 `FileService` 为什么被设计成 `nonisolated` 静态函数集合。

## 本章目标

读完这一章，你应该能够：

- 解释 `actor` 的作用：保护可变状态，防止数据竞争
- 理解 `Sendable`：哪些类型可以跨并发边界传递，哪些不能
- 区分 `@MainActor`、`nonisolated`、`isolated` 三个关键字的作用域
- 读懂 xfinder 中 `FileService` 作为 `nonisolated` 静态函数 namespace 的设计动机
- 识别 `MainActor.assumeIsolated` 的滥用风险
- 理解 `@MainActor` 类中 `deinit` 为什么是非隔离的，以及取消 task 的正确位置

## 前置知识

第 6 章：并发基础、`Task.detached`、`async/await`、`@MainActor`、`nonisolated`、协作式取消。

---

## 7.1 actor：线程安全的状态容器

`actor` 是 Swift 并发模型中用来保护可变状态的引用类型。和 class 不同，actor 保证同一时间只有一个任务在访问它的可变状态，从而**天然免于数据竞争**。

```swift
actor Counter {
    var value = 0
    func increment() {
        value += 1  // 安全：同一时间只有一个任务在执行
    }
}

let counter = Counter()
await counter.increment()  // 跨 actor 边界需要 await
```

关键点：
- actor 内部的方法默认是**隔离的（isolated）**，同一时间只有一个任务在 actor 域内执行。
- 调用 actor 方法从 actor 外部发起，必须 `await`，因为可能需要等待 actor 域内当前任务完成。
- actor 的属性默认是隔离的，外部访问也需要 `await`。

### xfinder 里用得很少

xfinder 并没有显式定义 `actor` 类型。相反，它的并发设计选择是：

- `WorkspaceModel`（`@MainActor`）：UI 层状态，全部在主线程访问，不需要跨线程竞争。
- `FileService`（`nonisolated` 静态函数）：纯计算 + 文件系统 IO，不持有可变共享状态，不需要 actor 保护。

这种「状态全在主 Actor，计算全在 detached 任务」的设计，避免了 actor 跨边界 `await` 的复杂性，代价是所有 UI 更新都必须回到主线程。

---

## 7.2 Sendable：跨并发边界的类型

Swift 并发要求，**跨 `Task` / `actor` 边界传递的值必须是 `Sendable`**。`Sendable` 是一个空协议，表示一个类型的实例可以安全地在并发上下文中共享，不会发生数据竞争。

### 哪些类型天然是 Sendable

| 类型 | 是否 Sendable | 原因 |
|---|---|---|
| `Int`、`String`、`Bool`、`Double` | ✅ | 值类型，不可变 |
| `URL` | ✅ | 值类型，不可变 |
| `Date` | ✅ | 值类型，不可变 |
| `struct`（所有存储属性都是 Sendable） | ✅ | 自动合成 |
| `enum`（所有关联值都是 Sendable） | ✅ | 自动合成 |
| `class`（最终类，所有属性是 `let` 且 Sendable） | ✅ | 需要显式声明 |
| `@MainActor` 类（如 `WorkspaceModel`） | ❌ | 隔离在主 actor，不能跨线程共享 |
| 普通 `class`（可变属性） | ❌ | 可能发生数据竞争 |

### xfinder 里的 Sendable 使用

`FileEntry` 是 Sendable 的，所以可以放进 `Task.detached` 里传递：

```swift
// macos/Sources/XFinder/FileService.swift:42-57
struct FileEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let targetPath: String?
    let size: Int64
    let modified: Date
    let kind: String
    let hidden: Bool

    var id: URL { url }
}
```

`WorkspaceModel` 是 `@MainActor` 的，**不是** Sendable，所以不能在 `Task.detached` 里直接持有它并修改。xfinder 的做法是：`Task.detached` 里只处理值类型数据（`[FileEntry]`），完成后通过 `Task { [weak self] }` 切回主 Actor 再写入 `@Published` 属性。

### 非 Sendable 的陷阱

```swift
// ❌ 错误：MyModel 不是 Sendable，不能在 Task.detached 里捕获并修改
class MyModel {
    var count = 0  // 可变，不是 Sendable
}

Task.detached {
    let m = MyModel()  // 警告：捕获非 Sendable 类型到并发上下文
    m.count += 1       // 数据竞争风险
}
```

> **最佳实践**
>
> - 优先用 `struct` / `enum` 作为跨并发边界的数据载体，它们天然是 `Sendable`（只要存储属性也是 Sendable）。
> - 如果必须用 class，确保所有属性都是 `let` 且类型 Sendable，或者显式标注 `@unchecked Sendable`（需要你自己保证线程安全）。
> - `@MainActor` 的类（如 `WorkspaceModel`）不要在 `Task.detached` 里直接捕获修改，改用 `Task { [weak self] }` 切回主 Actor。

---

## 7.3 @MainActor vs nonisolated vs isolated

这三个关键字决定了代码在哪个 actor 域内执行：

| 关键字 | 作用 | xfinder 里的典型用法 |
|---|---|---|
| `@MainActor` | 隔离到主 actor，同一时间只有一个任务在主线程访问 | `WorkspaceModel`、`PaneModel`（所有 UI 状态） |
| `nonisolated` | 显式声明**不**属于任何 actor，可在任何并发上下文调用 | `FileService` 静态函数、`ordered`、`filtered` |
| `isolated` | 指定方法属于某个 actor（较少用） | xfinder 未大量使用 |

### `@MainActor` 类

```swift
@MainActor
final class WorkspaceModel: ObservableObject {
    @Published var entries: [FileEntry] = []
    @Published var error: String?
    // ...
}
```

`WorkspaceModel` 的所有方法和属性都在主 actor 上。这意味着：
- 读写 `@Published` 属性不需要 `await`（因为都在主线程）。
- 从 `Task.detached`（非 actor）调用 `WorkspaceModel` 的方法，需要 `await MainActor.run { ... }` 或者通过 `Task { [weak self] }` 回到主 actor。
- 从 SwiftUI 视图（也是 `@MainActor`）访问 `WorkspaceModel` 不需要 `await`。

### `nonisolated` 静态函数

```swift
// macos/Sources/XFinder/FileService.swift:42
fileprivate enum FileService {
    static let fm = FileManager.default
    
    // 所有函数都是静态的，不依赖实例状态
    // 故意不标 @MainActor，以便在任何并发上下文调用
    
    static func list(_ url: URL) throws -> [FileEntry] { ... }
    static func transfer(...) throws -> Bool { ... }
}
```

`FileService` 故意设计成 `nonisolated`，因为：
1. 它没有可变实例状态（只有静态 `fm = FileManager.default`，`FileManager.default` 是线程安全的）。
2. 它在 `Task.detached`、`DispatchQueue.global()`、UI 回调里都可能被调用。
3. 如果标了 `@MainActor`，每次从后台调用都要 `await`，增加不必要的复杂度。

### `isolated` 参数

`isolated` 通常用于函数参数，表示这个参数属于某个 actor：

```swift
func process(model: isolated WorkspaceModel) {
    // model 的访问在 WorkspaceModel 的 actor 域内
}
```

xfinder 未大量使用这个特性，因为它的设计已经把「主 Actor 状态」和「后台计算」清晰分开了。

---

## 7.4 deinit 与 actor 隔离的陷阱

`@MainActor` 类的 `deinit` 是**非隔离（nonisolated）**的，这是一个容易被忽略的细节。

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:696-705
deinit {
    readTask?.cancel()
    searchTask?.cancel()
    sortTask?.cancel()
    filterTask?.cancel()
}
```

这里的问题：
- `deinit` 是 `nonisolated`，但它访问 `@MainActor` 隔离的 `readTask` 等属性。
- Swift 5.9 允许这种写法，但可能读到过期的或垃圾状态。
- 更重要的是：`readTask` 等 detached task 持有的闭包是 `[weak self]`，所以 task 本身不会强持有 `self`。pane 被销毁时，task 会继续运行直到完成，只是回写时 `self` 已为 nil，安全退出。

更好的做法是：在 `deinit` 里不要依赖 `@MainActor` 隔离的状态，或者确保 task 的取消在 pane 从 `panes` 数组移除时就已经发生。

---

## 7.5 MainActor.assumeIsolated 的风险

`MainActor.assumeIsolated { ... }` 告诉编译器：「我确定当前已经在主 actor 上了，请把这段代码当作主 actor 代码处理，不要强制 `await`。」

```swift
try MainActor.assumeIsolated {
    // 这里不需要 await 就能访问 @MainActor 的属性
}
```

这个 API 很危险：如果你错了，当前其实不在主 actor 上，就会发生数据竞争，编译器也不会报警。

xfinder 中没有大量使用 `assumeIsolated`，而是靠 `Task { [weak self] }` 这种结构化方式回到主 actor。这是更安全的选择。

> **最佳实践**
>
> - 避免使用 `MainActor.assumeIsolated`，除非你 100% 确定当前上下文。
> - 优先用 `Task { [weak self] in ... }` 或 `await MainActor.run { ... }` 显式切回主 actor。
> - `@MainActor` 类的 `deinit` 里不要访问隔离状态，取消 task 应该在 pane 被移除前就完成。

---

## 7.6 xfinder 的并发设计总结

xfinder 把并发边界画得很清晰：

```
┌─────────────────────────────────────────┐
│  主 Actor (@MainActor)                  │
│  WorkspaceModel, PaneModel              │
│  @Published 属性，SwiftUI 视图          │
│  UI 更新、用户交互、文件系统通知        │
└─────────────────────────────────────────┘
                    ▲
                    │ try await / Task { [weak self] }
                    │
┌─────────────────────────────────────────┐
│  非 Actor 后台 (Task.detached)          │
│  FileService (nonisolated 静态函数)     │
│  文件系统 IO、排序、过滤、搜索、标签    │
│  纯值类型数据 (FileEntry, VolumeInfo)   │
└─────────────────────────────────────────┘
```

关键设计决策：
1. **状态全在主 Actor**：所有 `@Published` 属性都在 `@MainActor` 类里，UI 更新简单直接。
2. **计算全在后台**：`FileService.list`、`FileService.transfer`、`FileService.search` 等在 `Task.detached` 里执行，不阻塞 UI。
3. **非 Actor 服务**：`FileService` 是 `nonisolated` 静态函数 namespace，不持有可变状态，可在任何并发上下文调用。
4. **值类型数据**：`FileEntry`、`VolumeInfo` 等都是 `Sendable` 值类型，可安全跨任务边界传递。
5. **弱引用回写**：后台任务完成后通过 `Task { [weak self] }` 切回主 Actor 写入 `@Published` 属性，防止 retain cycle。

---

## 小结

- `actor` 保护可变状态，同一时间只有一个任务在访问。xfinder 未显式定义 actor，依赖 `@MainActor` + `Task.detached`。
- `Sendable` 表示类型可以安全地跨并发边界传递。值类型（struct/enum）天然 Sendable，`@MainActor` 类不是。
- `@MainActor`：UI 层状态的归宿。`nonisolated`：纯计算/IO 服务的归宿。`isolated`：指定方法所属的 actor。
- `@MainActor` 类的 `deinit` 是非隔离的，不要在里面依赖隔离状态。
- 避免 `MainActor.assumeIsolated`，优先用 `Task { [weak self] }` 或 `await MainActor.run { ... }`。
- xfinder 的并发边界：主 Actor 管 UI，后台 detached 管计算，非 Actor 静态函数管 IO。

## 练习

1. **识别 Sendable 类型**：在 `macos/Sources/XFinder/FileService.swift` 里列出所有遵循 `Sendable` 的类型，并说明每一个为什么可以安全跨并发边界（或为什么不应该）。

2. **验证 FileService 的非隔离性**：`FileService.list` 是静态函数，不依赖实例状态。试着在 `Task.detached` 和主线程两个地方调用它，确认都不需要 `await` 或 `MainActor.run`。

3. **改写 deinit**：在 `WorkspaceModel.deinit` 里，`readTask?.cancel()` 等访问的是 `@MainActor` 隔离属性。尝试把 `deinit` 改成非隔离上下文，或者移到一个明确的 `cancelAllTasks()` 方法里，由 pane 从 `panes` 数组移除时调用。对比两种做法的安全性。

4. **跨 Actor 错误传递**：写一个小例子，在 `Task.detached` 里抛出 `FileError.missing`，然后在主 Actor 的 `do/catch` 里用 `try await` 捕获并显示 `error.localizedDescription`。

5. **跑现有测试**：执行 `cd macos && swift test --skip RealHierarchyClickTests`，确认 24 个测试通过。这是验证并发模型没有回退的关键。

---

**下一章** → [第 8 章 性能优化：主线程、500-item 阈值与懒加载](08-performance.md)

并发解决了「多线程如何不崩」，第 8 章讲「怎么快」。从 xfinder 的 500-item 阈值到 `LazyVGrid` 懒加载，再到 `save()` 风暴和 `objectWillChange` 全树失效，这是把 xfinder 从「能用」推向「好用」的关键章节。
