# 第 13 章 文件系统操作：读取、传输、重命名、废弃

文件管理器的核心就是文件系统操作：列出目录、复制/移动文件、重命名、废弃、创建文件夹。xfinder 把这些操作都封装在 `FileService` 里——一个纯静态函数的 `enum` namespace，不持有实例状态，故意不标 `@MainActor`，以便在 `Task.detached` 等任何并发上下文中调用。

本章讲 xfinder 的文件系统操作是如何设计的，重点是目录读取、文件传输（5 种冲突策略）、重命名、废弃，以及 `FileError` 类型化错误怎么从底层传到 UI 提示。

## 本章目标

读完这一章，你应该能够：

- 读懂 `FileService.list` 如何读取目录并构造 `FileEntry` 数组
- 理解 `FileService.transfer` 的 5 种冲突策略（ask/replace/skip/keep/merge）和两阶段检测机制
- 解释 `FileError.conflict` 如何携带冲突项数据，由 UI 层决定如何处理
- 理解 `FileService.rename` 的同名检查和 case-insensitive 卷的局限（R1 问题）
- 理解 `FileService.trash` 的非原子性问题（R25 问题）
- 识别 `FileService.pathInput` 对 `#`、`?`、`%20` 的处理问题（R4/R5 问题）

## 前置知识

第 5 章：Swift 错误处理、`FileError`、`LocalizedError`、`Result`；第 6 章：`Task.detached`、`nonisolated`、`Sendable`；第 7 章：`@MainActor`、`Sendable` 跨并发边界。

---

## 13.1 FileService：纯静态函数的 namespace

`FileService` 是一个 `enum`（不能实例化），里面全是 `static` 函数：

```swift
// macos/Sources/XFinder/FileService.swift:387
enum FileService {
    static let fm = FileManager.default
    static var home: URL { fm.homeDirectoryForCurrentUser }
    
    // 目录读取
    static func list(_ url: URL) throws -> [FileEntry]
    private static func makeEntry(item: URL, values: URLResourceValues) -> FileEntry?
    
    // 导航
    static func resolveInput(_ raw: String, base: URL) throws -> (directory: URL, selected: URL?)
    private static func pathInput(_ raw: String) -> String
    static func siblings(of url: URL) -> [Place]
    static func complete(prefix raw: String, base: URL) -> [URL]
    
    // 传输
    static func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) throws -> Bool
    static func transferInBackground(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) async throws -> Bool
    
    // 变更
    static func createFolder(in parent: URL) throws -> URL
    static func createFile(in parent: URL) throws -> URL
    static func rename(_ url: URL, to name: String) throws -> URL
    static func trash(_ urls: [URL]) throws
    static func uniqueName(in dir: URL, name: String) -> String
    
    // 搜索
    static func search(root: URL, query: String) -> [FileEntry]
    
    // 标签
    static func tagGroups() async -> TagGroupsResult
    static func tagGroups(from resourceNames: [String]) -> [TagGroup]
    static func taggedItems(_ tag: TagGroup) async -> TaggedItems
    
    // 侧栏
    static func favorites() -> [Place]
    static func volumes() -> [VolumeInfo]
    static func recents() -> [Place]
}
```

设计要点：
1. **无状态**：没有实例属性，只有静态 `fm = FileManager.default`。`FileManager.default` 是线程安全的，所以多个 `Task.detached` 并发调用 `FileService` 函数是安全的。
2. **`nonisolated`**：不标 `@MainActor`，可以在后台任务、主线程、任意并发上下文直接调用，无需 `await`。
3. **参数/返回值都是 `Sendable`**：`[FileEntry]`、`URL`、`Bool` 等都是值类型，可安全跨任务边界传递。

注意 `enum FileService` 前面**没有** `private` —— 这是有意的。`FileService` 是整个应用共享的文件系统门面，模型层和视图层都要调用它，用 `private` 会让 `WorkspaceModel` 编译不过（见附录 B 的「访问级别」条目）。

---

## 13.2 目录读取：list 与 makeEntry

`FileService.list` 是读取目录的核心函数（macos/Sources/XFinder/FileService.swift:602-647）：

```swift
static func list(_ url: URL) throws -> [FileEntry] {
    var isDirectory: ObjCBool = false
    guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
        throw FileError.missing(url.path)
    }
    guard isDirectory.boolValue else { throw FileError.notDirectory(url.path) }
    
    let urls: [URL]
    do {
        urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(entryKeys))
    } catch {
        throw FileError.unreadable(url.path)
    }
    
    var entries: [FileEntry] = []
    entries.reserveCapacity(urls.count)
    for item in urls {
        try Task.checkCancellation()  // 每次循环检查一次取消
        guard let values = try? item.resourceValues(forKeys: entryKeys) else { continue }
        // ...解析符号链接/别名，构造 FileEntry
        entries.append(FileEntry(
            url: item.standardizedFileURL,
            name: item.lastPathComponent,
            isDirectory: directory,
            isSymlink: isLink,
            targetPath: target?.standardizedFileURL.path,
            size: Int64(values.fileSize ?? 0),
            modified: values.contentModificationDate ?? .distantPast,
            kind: isAlias ? "替身" : kindLabel(...),
            hidden: values.isHidden == true || item.lastPathComponent.hasPrefix(".")
        ))
    }
    return entries
}
```

### 关键点

1. **前置校验**：`list` 先确认路径存在（否则 `FileError.missing`）且确实是目录（否则 `FileError.notDirectory`）。这两层检查在 `transfer` 之类的地方会被复用。

2. **错误包装**：`fm.contentsOfDirectory` 抛出的任何错误（ENOSPC、EMFILE、ENOENT 竞态等）都被包成 `FileError.unreadable(url.path)`（"没有权限查看"）。这在某些情况下会误导用户（比如真正的问题是磁盘满而非无权限），但至少不会暴露原始 Cocoa 错误。

3. **取消检查**：`try Task.checkCancellation()` 在循环里检查，支持 `readTask` 被取消时提前退出。

4. **`makeEntry` 与 `list` 的重复**：`list` 里内联构造 `FileEntry`（499-509），而 `makeEntry`（515-541）做几乎同样的事情，被 `taggedItems`（435、460）和 `search`（784）三处调用。两份逻辑有 drift 风险，修复一个需要同步修改另一个。

5. **元数据预取**：`contentsOfDirectory` 的 `includingPropertiesForKeys: Array(entryKeys)` 让系统批量预取元数据，避免每个文件单独 `stat`。这是 `list` 性能的关键。

6. **`FileEntry` 构造**：每个条目都要解析符号链接/别名目标（`destinationOfSymbolicLink` / `URL(resolvingAliasFileAt:)`），这是最耗时的部分，所以 `list` 始终在 `Task.detached` 里异步执行，不阻塞 UI。

---

## 13.3 文件传输：transfer 与 5 种冲突策略

`FileService.transfer` 是 xfinder 最复杂的函数（macos/Sources/XFinder/FileService.swift:860-934），支持复制和移动，以及 5 种冲突处理策略：

| 策略 | 含义 |
|---|---|
| `.ask` | 发现冲突时抛出 `FileError.conflict`，让用户决定 |
| `.replace` | 直接替换目标文件 |
| `.skip` | 跳过冲突文件，继续处理剩下的 |
| `.keep` | 重命名为唯一名（如 "文件 1.txt"） |
| `.merge` | 文件夹合并：递归合并子项 |

### 两阶段冲突检测

`transfer` 采用“先检测所有冲突，再执行”的两阶段模式：

**第一阶段：检测冲突**（line 663-676）

```swift
for source in sources {
    guard exists(source) else { throw FileError.missing(source.path) }
    if isRegularDirectory(source) {
        let sourceDirectory = source.resolvingSymlinksInPath()
        let relation = relationship(of: sourceDirectory, to: dest)
        if relation != .other || isInside(dest, of: sourceDirectory) { throw FileError.insideItself }
    }
    let name = source.lastPathComponent
    let target = dest.appendingPathComponent(name)
    if !names.insert(caseSensitive ? name : name.lowercased()).inserted || exists(target) {
        collisions.append(NameConflict(source: source, destination: target, isDirectory: ...))
    }
}
if policy == .ask, !collisions.isEmpty { throw FileError.conflict(collisions) }
```

- 检查每个源文件是否存在，不存在抛 `FileError.missing`。
- 检查是否在把文件夹移进自身（`insideItself`）。
- 收集同名冲突，记录到 `collisions` 数组。
- 如果策略是 `.ask` 且有冲突，**抛出 `FileError.conflict(collisions)`，此时尚未做任何文件写入**。这是关键：错误承载了全部冲突数据，UI 层可以据此弹出面板让用户选择。

**第二阶段：执行传输**（line 678-725）

```swift
for source in sources {
    let name = source.lastPathComponent
    var target = dest.appendingPathComponent(name)
    if exists(target) {
        switch policy {
        case .ask:
            throw FileError.conflict([...])  // 第二次检测，作为兜底
        case .skip:
            continue
        case .keep:
            target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
        case .merge:
            // 递归合并文件夹子项
            let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            let mergedChildren = try transfer(op: op, sources: children, dest: target, policy: .keep)
            // ...
        case .replace:
            // 替换目标文件
            let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            let replacement = staging.appendingPathComponent(name)
            defer { try? fm.removeItem(at: staging) }
            try fm.copyItem(at: source, to: replacement)
            _ = try fm.replaceItemAt(target, withItemAt: replacement, backupItemName: nil, options: [])
            // ...
        }
    }
    if op == .move {
        try fm.moveItem(at: source, to: target)
    } else {
        try fm.copyItem(at: source, to: target)
    }
    didTransfer = true
}
```

### `FileError.conflict` 的 UI 流转

1. `FileService.transfer` 抛出 `FileError.conflict(collisions)`，携带所有冲突项。
2. `FileService.transferInBackground` 用 `withCheckedThrowingContinuation` 把同步 throw 转成 `async throws`（line 628-634）。
3. `WorkspaceModel.transfer` 用 `try await` 接收，`catch FileError.conflict(let items)` 捕获并构造 `ConflictRequest`（line 845-847）。
4. SwiftUI 通过 `.sheet(item: $model.conflict)` 弹出 `ConflictSheet`，用户选择策略。
5. 用户选择后，重新调用 `model.transfer(..., policy: .replace)` 等，这次 `policy != .ask`，不会再抛 `conflict`，直接执行。

这是完整的“错误作为值在 UI 层流转”示例（详见第 5 章）。

---

## 13.4 重命名：rename 与 case-insensitive 卷的局限

`FileService.rename`（macos/Sources/XFinder/FileService.swift:986-1009）：

```swift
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

### R1 问题：case-only 重命名在 case-insensitive 卷上被拒绝

macOS 默认卷（APFS）是**大小写不敏感但保留大小写**的。`fm.fileExists(atPath: "FOO.txt")` 会在只存在 `foo.txt` 时返回 `true`。所以把 `foo.txt` 重命名为 `FOO.txt` 时：
- `dest.path != url.path` 为 `true`（路径字符串不同）。
- `fm.fileExists(atPath: dest.path)` 为 `true`（因为 `foo.txt` 已存在，大小写不敏感匹配）。
- 抛出 `FileError.failed("已经有同名项目")`，但其实没有真正的冲突。

Finder 允许 case-only 重命名，xfinder 不允许，这是一个可用性缺陷。修复方案是：在 case-insensitive 卷上，用 `resolvingSymlinksInPath().path` 做大小写不敏感比较，只有当真正存在不同文件时才报冲突。

---

## 13.5 废弃：trash 的非原子性

`FileService.trash`（macos/Sources/XFinder/FileService.swift:1011-1015）：

```swift
static func trash(_ urls: [URL]) throws {
    for url in urls {
        try fm.trashItem(at: url, resultingItemURL: nil)
    }
}
```

问题是**非原子的**：如果废弃 5 个文件，第 3 个失败，前 2 个已经进了废纸篓，后面 2 个没处理。错误抛出后，`WorkspaceModel.trashSelection` 显示错误提示，但用户不知道哪些已经废弃了，哪些没废弃。而且 `notifyDirectories` 在 throw 时被跳过，UI 不会刷新，已废弃的文件会在列表里残留直到手动重载。

更好的做法是：逐个废弃，记录成功和失败的列表，错误信息里告诉用户“已废弃 N 个，失败 M 个”。

---

## 13.6 路径输入：pathInput 的 `#` / `?` / `%20` 问题

`FileService.pathInput`（macos/Sources/XFinder/FileService.swift:738-749）处理用户在路径栏粘贴的路径：

```swift
private static func pathInput(_ raw: String) -> String {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.count >= 2, let first = text.first, first == text.last, first == "\"" || first == "'" {
        text = String(text.dropFirst().dropLast())
    }
    if let url = URL(string: text), url.isFileURL,
       url.host == nil || url.host == "" || url.host == "localhost" {
        return url.path
    }
    text = text.replacingOccurrences(of: "\\ ", with: " ")
    return text.hasPrefix("~") ? (text as NSString).expandingTildeInPath : text
}
```

### R4 问题：`file://` URL 中的 `#` 和 `?` 被当作片段/查询串丢弃

`URL(string: "file:///Users/x/Dir#notes")` 会把 `#notes` 解析为片段（fragment），`url.path` 只返回 `/Users/x/Dir`，`#notes` 被静默丢弃。用户粘贴带 `#` 的路径时，会丢失片段后的内容。

### R5 问题：`%20` 百分号编码处理不一致

- `file:///Users/x/a%20b.txt` → `url.path` 会解码为 `/Users/x/a b.txt`。
- 纯路径 `/Users/x/a%20b.txt` → `URL(string:)` 返回非 file URL，`isFileURL == false`，跳过分支，返回原始文本 `/Users/x/a%20b.txt`（不解码）。

同样的视觉路径，`file://` 前缀和无前缀的行为不一致，容易让用户困惑。

---

## 13.7 其他文件系统操作

| 函数 | 位置 | 作用 |
|---|---|---|
| `createFolder` | :728 | 在父目录创建新文件夹，自动去重命名 |
| `createFile` | :735 | 创建空文件，自动去重命名 |
| `uniqueName` | :802 | 在父目录里生成不重复的文件名（如 "文件 1.txt"） |
| `resolveInput` | :564 | 把用户输入的路径字符串解析为 `(directory, selected?)`，可选中文件 |
| `siblings` | :601 | 获取同一目录下的所有条目（返回 `[Place]`） |
| `complete` | :614 | 路径补全，按前缀过滤，最多返回 12 个 |
| `freeSpace` | :791 | 获取卷剩余空间 |
| `isReadOnly` | :797 | 判断路径是只读的（**死代码，未被调用**） |

---

## 13.8 小结

- `FileService` 是纯静态函数的 `enum` namespace，无状态、非 actor 隔离、可在任意并发上下文调用。
- `list` 读取目录，每个条目 `stat` 获取元数据，始终在 `Task.detached` 里异步执行。
- `transfer` 支持 5 种冲突策略（ask/replace/skip/keep/merge），采用“先检测所有冲突，再执行”的两阶段模式，`.ask` 时抛 `FileError.conflict(collisions)` 且尚未做任何写入。
- `FileError.conflict` 携带全部冲突项数据，由 `WorkspaceModel.transfer` 捕获，构造 `ConflictRequest`，交由 `ConflictSheet` 让用户选择。
- `rename` 在 case-insensitive 卷上会误拒 case-only 重命名（R1 问题）。
- `trash` 非原子，部分失败时用户不知道哪些已废弃（R25 问题）。
- `pathInput` 对 `file://` URL 中的 `#`、`?` 和 `%20` 处理不一致（R4/R5 问题）。

## 练习

1. **识别 transfer 的 throw 点**：在 `macos/Sources/XFinder/FileService.swift:860-934` 的 `transfer` 函数里，找出所有 5 处 `throw` 语句，并说明每种情况下对应的用户提示应该是什么。

2. **修复 case-only 重命名**：在 `FileService.rename` 里，把 `fm.fileExists(atPath: dest.path)` 改成大小写不敏感的检查：在 case-insensitive 卷上，用 `resolvingSymlinksInPath().path` 比较，只有当路径指向不同文件时才报冲突。

3. **改进 trash 部分失败报告**：把 `FileService.trash` 改成逐个废弃，返回 `(trashed: [URL], failed: [(url: URL, error: Error)])` 元组，而不是在第一个失败时就抛出。在 `WorkspaceModel.trashSelection` 里显示“已废弃 N 个，失败 M 个”的提示。

4. **验证 pathInput 问题**：写一段 Swift 脚本，分别测试 `FileService.pathInput("file:///Users/x/Dir#notes")`、`FileService.pathInput("/Users/x/Dir#notes")`、`FileService.pathInput("file:///Users/x/a%20b.txt")`、`FileService.pathInput("/Users/x/a%20b.txt")`，观察四种输入的输出差异，确认 R4/R5 问题。

5. **跑现有测试**：执行 `cd macos && swift test --filter FileTransferTests`，确认文件传输相关测试通过。

---

**下一章** → [第 14 章 打包与发布：构建、签名、自动更新](14-packaging.md)

文件系统操作是 xfinder 的核心功能；第 14 章讲如何把 xfinder 从源码打包成 `.app`，如何代码签名、如何做 Sparkle/GitHub 自动更新，以及 `Info.plist`、`CFBundleVersion` 等打包细节。
