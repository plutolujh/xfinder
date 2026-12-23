# 第 5 章 错误处理与 `Result`

文件管理器每天都要面对错误：目录不存在、没有权限、目标路径已有同名文件、不能把文件夹移进它自己的子目录、网络请求失败……如果这些错误处理得不好，用户看到的不是友好的提示，就是静默失败或程序崩溃。

Swift 的错误处理不是“异常”，也不是栈展开。错误是值，通过 `throws`、`try`、`do/catch` 显式地在函数之间传递。xfinder 的 `FileService.transfer` 就是一个典型的例子：检测到同名冲突时，抛出一个携带具体冲突项的 `FileError.conflict`，上层 `WorkspaceModel.transfer` 捕获它，弹出冲突表单，让用户决定替换、跳过还是保留两者。

这一章以 xfinder 的文件传输、重命名、废弃操作为主线，讲清楚 Swift 错误处理、类型化错误、`LocalizedError`、`Result` 类型，以及错误如何在 UI 层流转。

## 本章目标

- 读者读完能写出正确的 `throws`/`try`/`do/catch` 代码，并说明 Swift 错误不是异常、不做栈展开。
- 读者读完能用带关联值的枚举定义类型化错误，并理解为什么比字符串错误更好。
- 读者读完能实现 `LocalizedError` 的 `errorDescription`，让错误在 UI 里显示友好文本。
- 读者读完能解释 `Result<Success, Failure>` 作为值的优势，以及何时选 `Result`、何时选 `throws`。
- 读者读完能还原 xfinder 从“检测冲突 → 抛出错误 → 捕获错误 → 弹出面板 → 用户选择 → 重新传输”的完整流程。

## 前置知识

- 第 3 章 闭包、函数与高阶抽象（闭包、逃逸闭包、Task）
- 第 2 章 值类型与引用类型

## Swift 错误处理：错误是值，不是异常

Swift 的错误处理机制由四个关键字组成：

- `throws`：标记一个函数可能抛出错误。
- `try`：调用可能抛出错误的函数。
- `do/catch`：捕获并处理错误。
- `throw`：抛出一个错误实例。

Swift 错误不是 Java 的受检异常，也不是 C++ 的异常，更没有栈展开。错误被封装成一个遵循 `Error` 协议的值，沿调用链显式传递。调用方必须用 `try` 标记调用点，编译器强制你处理错误，不能忽略。

xfinder 的 `FileService.rename` 就是一个简单的抛错函数：

```swift
// macos/Sources/XFinder/FileService.swift:986-1009
static func rename(_ url: URL, to name: String) throws -> URL {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/") else {
        throw FileError.failed("名字不能包含斜杠")
    }
    let dest = url.deletingLastPathComponent().appendingPathComponent(trimmed)
    if dest.path != url.path && fm.fileExists(atPath: dest.path) {
        throw FileError.failed("已经有同名项目")
    }
    try fm.moveItem(at: url, to: dest)
    return dest
}
```

调用方 `WorkspaceModel.commitRename` 用 `do/catch` 包裹，失败时通过 `show()` 弹出 toast：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:1756-1781
func commitRename() {
    guard let url = current.renaming else { return }
    let name = current.renameText
    current.renaming = nil
    do {
        let dest = try FileService.rename(url, to: name)
        notifyDirectories([dest.deletingLastPathComponent()])
        current.selection = [dest]
    } catch {
        show(error.localizedDescription)
    }
}
```

这里 `error.localizedDescription` 之所以能用，是因为 `FileError` 遵循了 `LocalizedError`。

## throws 与 rethrows

`throws` 表示函数本身可能抛出错误；`rethrows` 表示函数**只在它的闭包参数抛出时才抛出**。标准库的 `map`、`filter`、`reduce` 都是 `rethrows` 的：如果传给它们的闭包不抛错，它们就不抛错；如果闭包抛错，错误会透传上来。

`rethrows` 存在的意义是避免不必要的 `try`。如果没有 `rethrows`，即便闭包本身不抛错，调用 `map` 也要写 `try`，造成样板代码。

xfinder 的 `FileService.transfer` 并不是 `rethrows`：它自己直接抛出 `FileError`，不只是把闭包的错误透传。不过它内部有一个非抛出的闭包场景（递归合并目录时的 `try transfer(op: sources:dest:policy:)`），如果你以后给 `transfer` 增加一个可选的进度回调闭包，那个闭包如果本身不抛错，就不需要 `rethrows`。

## 类型化错误：enum 与关联值

Swift 鼓励用枚举定义错误，并给错误案例加关联值，这样错误本身携带丰富的上下文信息。xfinder 的 `FileError` 是一个典型的类型化错误枚举：

```swift
// macos/Sources/XFinder/FileService.swift:365-385
enum FileError: LocalizedError {
    case missing(String)
    case notDirectory(String)
    case unreadable(String)
    case insideItself
    case conflict([NameConflict])
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missing(let name): return "找不到 \(name)"
        case .notDirectory: return "这是文件，不是文件夹"
        case .unreadable(let name): return "没有权限查看 \(name)"
        case .insideItself: return "不能把文件夹放进它自己里面"
        case .conflict: return "已有同名项目"
        case .failed(let message): return message
        }
    }
}
```

每个案例都有明确的语义：

- `missing(String)`：某个源文件不存在，关联值是路径。
- `notDirectory(String)`：目标不是文件夹。
- `unreadable(String)`：无权限读取。
- `insideItself`：试图把文件夹移入它自己的子目录。
- `conflict([NameConflict])`：同名冲突，关联值是所有冲突项的数组。
- `failed(String)`：兜底错误，关联值是错误消息。

类型化错误比字符串错误好在哪里？你可以用 `switch` 或 `catch` 模式匹配精确捕获每一种错误，并做不同的 UI 处理。字符串错误只能靠字符串匹配，脆弱且难以本地化。

## LocalizedError 与 errorDescription

`LocalizedError` 是 Swift 标准库提供的协议，要求实现 `errorDescription` 返回一段人类可读的描述。xfinder 的 `FileError` 遵循它，所以 `error.localizedDescription` 能直接拿到中文提示，交给 UI 层显示。

```swift
// macos/Sources/XFinder/FileService.swift:374-384
var errorDescription: String? {
    switch self {
    case .missing(let name): return "找不到 \(name)"
    case .notDirectory: return "这是文件，不是文件夹"
    case .unreadable(let name): return "没有权限查看 \(name)"
    case .insideItself: return "不能把文件夹放进它自己里面"
    case .conflict: return "已有同名项目"
    case .failed(let message): return message
    }
}
```

注意 `conflict` 案例只返回概括性的“已有同名项目”，具体的冲突项列表保存在关联值 `[NameConflict]` 里，由 UI 层在面板中逐行展示。这体现了“错误消息给用户看，错误数据给逻辑用”的分离。

`UpdateChecker` 也有自己的类型化错误，同样遵循 `LocalizedError`：

```swift
// macos/Sources/XFinder/UpdateChecker.swift:18-27
static func latestRelease() async throws -> GitHubRelease {
    var request = URLRequest(url: latestReleaseURL)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.timeoutInterval = 10

    let (data, response) = try await URLSession.shared.data(for: request)
    guard let response = response as? HTTPURLResponse,
          response.statusCode == 200 else {
        throw UpdateCheckerError.invalidResponse
    }
    ...
}
```

```swift
// macos/Sources/XFinder/UpdateChecker.swift:51-63
private enum UpdateCheckerError: LocalizedError {
    case invalidResponse
    case invalidRelease

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "GitHub 返回了无效响应，请稍后重试。"
        case .invalidRelease:
            "Release 信息不完整或下载页面地址无效。"
        }
    }
}
```

## 模式匹配捕获错误

`catch` 后面可以跟模式，把错误关联值解构出来。xfinder 在传输时精确捕获 `FileError.conflict`：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:1519-1545
func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy = .ask) {
    guard !sources.isEmpty else { show("先选择文件"); return }
    guard transferLabel == nil else { show("此窗口已有传输任务"); return }
    let label = op == .move ? "移动" : "复制"
    transferLabel = "\(label) \(sources.count) 项到 \(dest.path)"
    Task {
        defer { transferLabel = nil }
        do {
            let didTransfer = try await FileService.transferInBackground(
                op: op,
                sources: sources,
                dest: dest,
                policy: policy
            )
            guard didTransfer else { return }
            if op == .move, let owner = Self.cutOwner, owner.cut == sources { owner.cancelCut() }
            show("已\(label)")
        } catch FileError.conflict(let items) {
            conflict = ConflictRequest(op: op, sources: sources, dest: dest, items: items)
            return
        } catch {
            show(error.localizedDescription)
        }
        let folders = [dest] + sources.map { $0.deletingLastPathComponent() }
        notifyDirectories(folders)
    }
}
```

`catch FileError.conflict(let items)` 把冲突项数组绑定到 `items`，构造 `ConflictRequest`，赋给 `model.conflict`。SwiftUI 通过 `.sheet(item: $model.conflict)` 呈现冲突面板。

## 错误在 UI 中的流转：xfinder 的冲突处理全过程

xfinder 的文件传输错误处理是一段完整的“错误作为值在 UI 层流转”的示例，分五步：

**第一步：传输函数检测冲突并抛出错误。**

`FileService.transfer` 遍历源文件，发现目标已有同名项目时，把冲突项收进 `collisions` 数组。如果策略是 `.ask` 且有冲突，就抛出 `FileError.conflict(collisions)`，并**不做任何文件写入**：

```swift
// macos/Sources/XFinder/FileService.swift:893-899
if !names.insert(caseSensitive ? name : name.lowercased()).inserted || exists(target) {
    collisions.append(NameConflict(source: source, destination: target, isDirectory: isRegularDirectory(source) && isRegularDirectory(target)))
}
...
if policy == .ask, !collisions.isEmpty { throw FileError.conflict(collisions) }
```

**第二步：错误跨 Actor 与线程边界传递。**

`transfer` 是同步抛出函数，被包在 `FileService.transferInBackground` 里，通过 `ioQueue` 异步执行，再用 `withCheckedThrowingContinuation` 把结果转成 `async throws`：

```swift
// macos/Sources/XFinder/FileService.swift:815-821
static func transferInBackground(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) async throws -> Bool {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
        ioQueue.async {
            continuation.resume(with: Result { try transfer(op: op, sources: sources, dest: dest, policy: policy) })
        }
    }
}
```

错误在这里被 `Result { ... }` 捕获，再通过 `continuation.resume(with:)` 抛出，跨越后台队列回到调用方。

**第三步：WorkspaceModel 捕获 `FileError.conflict`，构造冲突请求。**

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:1593-1596
} catch FileError.conflict(let items) {
    conflict = ConflictRequest(op: op, sources: sources, dest: dest, items: items)
    return
}
```

`ConflictRequest` 保存了操作类型、源文件、目标目录和冲突项列表：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:2125-2131
struct ConflictRequest: Identifiable {
    let id = UUID()
    let op: TransferOp
    let sources: [URL]
    let dest: URL
    let items: [NameConflict]
}
```

**第四步：SwiftUI 呈现冲突面板。**

`WorkspaceView` 绑定 `.sheet(item: $model.conflict)`：

```swift
// macos/Sources/XFinder/WorkspaceView.swift:73
.sheet(item: $model.conflict) { ConflictSheet(request: $0) }
```

`ConflictSheet` 列出每个冲突项，并提供“替换、跳过、保留两者、合并文件夹、取消”五个按钮：

```swift
// macos/Sources/XFinder/WorkspaceSheets.swift:402-430
struct ConflictSheet: View {
    let request: ConflictRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已有同名项目").font(.title3.weight(.semibold))
            ...
            List(request.items) { item in
                Text(item.name + (item.isDirectory ? " · 文件夹" : ""))
                    .font(.system(.body, design: .monospaced))
            }
            ...
            HStack {
                Button("替换") { apply(.replace) }
                Button("跳过") { apply(.skip) }
                Button("保留两者") { apply(.keep) }
                Button("合并文件夹") { apply(.merge) }.disabled(!request.items.allSatisfy(\.isDirectory))
                Button("取消") { dismiss() }
            }
        }
    }

    private func apply(_ policy: ConflictPolicy) {
        model.conflict = nil
        model.transfer(op: request.op, sources: request.sources, dest: request.dest, policy: policy)
    }
}
```

**第五步：用户选择策略后，重新调用 transfer，这次带上非 `.ask` 的策略。**

用户点“替换”，`apply(.replace)` 被调用，`model.conflict = nil` 关闭面板，接着调用 `model.transfer(op:sources:dest:policy: .replace)`。此时 `FileService.transfer` 里 `policy == .ask` 为假，不会再抛 `conflict`，而是按替换策略直接执行：

```swift
// macos/Sources/XFinder/FileService.swift:911-913
switch policy {
case .ask:
    throw FileError.conflict([NameConflict(source: source, destination: target, isDirectory: ...)])
case .skip:
    continue
...
```

这个流程把一个“异常情况”变成了用户可交互的决策点，错误本身（`FileError.conflict`）承载了决策所需的全部数据。

## Result<Success, Failure>：错误作为值

Swift 标准库提供了 `Result<Success, Failure>` 枚举，有两个案例：`.success(Success)` 和 `.failure(Failure)`。它是一个**值类型**，可以存储、返回、传递、组合，不必立即处理。

`Result` 何时比 `throws` 更合适？

- 失败是**预期内的结果**，而非异常情况。比如网络请求失败后要重试，把 `Result` 传递给重试逻辑比 `do/catch` 更自然。
- 你要把操作延迟执行，或者把操作本身作为值传递。
- 你要把多个可能失败的步骤组合成管道，用 `flatMap` / `map` 链式处理。

xfinder 并不大量使用 `Result`，主流是 `throws` + `do/catch`。但有一处显式用例在 `TagsSheet.apply()`：

```swift
// macos/Sources/XFinder/ViewOptions.swift:166-185
Task {
    let result = await Task.detached(priority: .utility) {
        Result {
            for url in urls {
                if #available(macOS 26.0, *) {
                    var mutableUrl = url
                    var values = URLResourceValues()
                    values.tagNames = tags
                    try mutableUrl.setResourceValues(values)
                } else {
                    let nsurl = url as NSURL
                    try nsurl.setResourceValues([URLResourceKey.tagNamesKey: tags])
                }
            }
        }
    }.value
    applying = false
    switch result {
    case .success:
        dismiss()
        model.show("已更新 Finder 标签")
        model.refreshPlaces()
    case .failure(let error):
        self.error = error.localizedDescription
    }
}
```

`Result { ... }` 把一段可能抛错的代码包起来，返回一个 `Result<Void, Error>` 值。这个值可以被 `await` 取出，再用 `switch` 分支处理成功和失败。与 `do/catch` 不同，`Result` 不强制你在当前作作用域立即处理错误，适合异步回调里的延迟处理。

`DirectoryComparison` 也有类似模式，使用 `withTaskCancellationHandler` 获取 `task.result`：

```swift
// macos/Sources/XFinder/DirectoryComparison.swift:302-310
let result = await withTaskCancellationHandler(operation: { await task.result }, onCancel: { task.cancel() })
...
switch result {
case .success(let rows):
    self.rows = rows
    differences = rows.filter { $0.difference != .same }
case .failure(let error):
    self.error = error.localizedDescription
}
```

注意这里是 `Task<...>.result`（`Result` 类型），不是 `Result { ... }` 构造器，但处理方式一致：`switch` 区分成功和失败。

## 错误跨越并发边界

当错误跨越 Actor 界限（比如从后台 `Task.detached` 抛到主 Actor），Swift 使用 `try await` 传递。`transferInBackground` 就是例子：后台队列里的同步 `throw` 被 `withCheckedThrowingContinuation` 转成异步抛出，`WorkspaceModel.transfer` 用 `try await` 接收，并在 `do/catch` 中处理。

如果你在非 `isolated` 的后台任务里抛错，而调用方在 `@MainActor` 上，错误会正常沿 `await` 点抛出，由调用方的 `catch` 捕获。不需要额外的跨线程错误包装。

## 反模式：不要这样做

1. **用 `try?` 吞掉所有错误**：`try?` 会把错误变成 `Optional`，错误信息丢失，调用方不知道为什么失败。xfinder 基本不这么做，除了极少数“失败无所谓”的场景。
2. **用 `fatalError` 处理可恢复情况**：文件不存在、权限不足都是可恢复的，应该抛 `FileError`，而不是让程序直接崩溃。
3. **字符串化错误**：把错误直接当成字符串传递，失去类型信息，无法精确 `catch`，也难以本地化。xfinder 的 `FileError` 就是反面教材的正面例子。

## 错误处理的 UX 策略：show() toast

xfinder 在 UI 层统一用 `model.show(_:)` 弹出 toast 提示错误：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:1514
show(error.localizedDescription)
```

`show` 把短文本显示在窗口底部胶囊形气泡里，持续几秒后自动消失。对于可恢复的文件操作错误，这是轻量、不打断用户工作流的策略；对于需要用户决策的冲突，则用 `.sheet` 弹出面板。错误处理不仅是代码逻辑，也是用户体验设计。

## ❌ / ✅ 对比

下面是一个吞掉错误的反例，与 xfinder 的做法对比：

```swift
// ❌ 反例：try? 吞掉错误，用户不知道为什么失败
let _ = try? FileService.rename(url, to: name)
// 如果失败，entry 仍然在旧位置，用户毫无察觉
```

```swift
// ✅ 正例：xfinder 的 commitRename，错误通过 localizedDescription 告知用户
do {
    let dest = try FileService.rename(url, to: name)
    ...
} catch {
    show(error.localizedDescription)
}
```

## 小结

1. Swift 错误是值，不是异常，没有栈展开；通过 `throws`/`try`/`do/catch` 显式传递。
2. `throws` 表示函数本身可能抛错；`rethrows` 表示只在闭包参数抛错时才抛错，避免不必要的 `try`。
3. 类型化错误枚举（带关联值）比字符串错误更精确、更易本地化、支持模式匹配。
4. `LocalizedError` 的 `errorDescription` 提供人类可读的错误文本，适合 UI 直接显示。
5. `catch FileError.conflict(let items)` 可以解构关联值，用于构造 UI 所需的冲突数据。
6. `Result<Success, Failure>` 是值，可存储和延迟处理；适合失败是预期结果、或需要异步回调的场景。
7. `Result { ... }` 构造器把抛错代码包成值；`Task<...>.result` 获取异步任务的结果。
8. `try await` 让错误跨越 Actor 和线程边界，`transferInBackground` 就是典型。
9. 避免 `try?` 吞掉错误、避免 `fatalError` 处理可恢复情况、避免字符串化错误。
10. xfinder 用 `show()` toast 处理轻量错误，用 `.sheet` 面板处理需要用户决策的冲突，错误处理即 UX 设计。

## 练习

1. 在 `macos/Sources/XFinder/FileService.swift:365-385` 中，给 `FileError` 增加一个 `case cancelled`（无关联值），并为它添加 `errorDescription` 返回“操作已取消”，在 `WorkspaceModel.transfer` 中捕获并显示。
2. 阅读 `macos/Sources/XFinder/FileService.swift:860-934` 的 `transfer` 函数，找出所有 `throw` 语句（共 5 处），并说明每种情况下对应的用户提示应该是什么。
3. 在 `macos/Sources/XFinder/ViewOptions.swift:166-185` 中，把 `Result { ... }` 改成 `do/catch`，观察代码行数和可读性的变化，解释为什么 `Result` 在这里更合适。
4. 在 `macos/Sources/XFinder/UpdateChecker.swift:18-27` 中，把 `throw UpdateCheckerError.invalidResponse` 改成抛出字符串错误 `throw URLError(.badServerResponse)`，比较两种做法在 `catch` 时的类型安全差异。
5. 在 `macos/Sources/XFinder/WorkspaceModel.swift:1593-1596` 中，把 `catch FileError.conflict(let items)` 改成 `catch` 兜底并打印 `error`，运行后触发同名冲突，观察 UI 是否仍弹出冲突面板，说明模式匹配捕获的必要性。

下一章 → `06-concurrency.md`