# 第 17 章 代码评审与常见缺陷模式

代码评审不是找风格差异，而是找**会在未来某天咬你一口的 bug**。本章以 xfinder 里真实存在的缺陷为素材，讲怎么在评审中识别它们：强解包、魔法数字、错误处理不一致、并发陷阱、状态竞态。

所有缺陷都来自 xfinder 的真实代码，标注了确切行号，你可以自己去仓库里对照。

## 本章目标

读完这一章，你应该能够：

- 在代码评审中识别 Swift 的 8 类高频缺陷模式
- 用具体行号指出 xfinder 里每类缺陷的代表实例
- 为每个缺陷写出具体的失败场景（什么输入 → 什么错误结果）
- 掌握 Swift 代码评审的检查顺序：先并发，再错误，再状态，最后才是风格

## 前置知识

第 2 章：可选值与 `!`；第 5 章：错误处理；第 6 章：并发与取消；第 10 章：状态失效；第 13 章：文件系统操作。

---

## 17.1 评审的优先级：并发 → 错误 → 状态 → 风格

Swift 代码评审最容易犯的错是按行号从上往下读，抓着一处风格问题讨论十分钟，漏掉后面一个会崩溃的竞态。

正确的顺序是：

1. **并发**：有没有数据竞争？有没有 retain cycle？取消是否被遵守？
2. **错误**：错误是否被吞掉？错误信息是否准确？失败是否原子？
3. **状态**：有没有竞态？状态和显示是否一致？
4. **正确性**：边界条件、空值、强制解包。
5. **风格**：命名、重复、魔法数字。

xfinder 的真实缺陷正好按这个顺序排列，下面逐类展开。

---

## 17.2 缺陷模式 1：强制解包

**症状**：`!` 出现在不该出现的地方。

xfinder 有 4 处：

```swift
// macos/Sources/XFinder/UpdateChecker.swift:16
private static let latestReleaseURL = URL(
    string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest"
)!

// macos/Sources/XFinder/XFinderApp.swift:156
let repositoryURL = URL(string: "https://github.com/plutolujh/xfinder")!
```

```swift
// macos/Sources/XFinder/WorkspaceView.swift:195, 199, 204
override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
    true
}
```

**评估**：`UpdateChecker` 的两处 URL 是编译期常量，`URL(string:)` 对合法绝对 URL 不会返回 nil，实际风险极低。但 `WorkspaceView` 的 `QLPreviewPanel!` 是 Objective-C API 的隐式解包参数，Swift 语法要求写 `!`（其实可以写成 `QLPreviewPanel` 非可选，因为 ObjC 参数默认是 nonnull），属于「语言要求」而非「危险选择」。

**失败场景**：如果有人把 `latestReleaseURL` 改成带空格的字符串，`URL(string:)` 返回 nil，程序在**全局初始化时**崩溃——还没进 `main`，无法捕获。

**评审建议**：

```swift
// ✅ 更好的写法
private static let latestReleaseURL: URL = {
    guard let url = URL(string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest") else {
        preconditionFailure("latestReleaseURL 必须是合法 URL")
    }
    return url
}()
```

---

## 17.3 缺陷模式 2：魔法数字

**症状**：同一个常量散落在多处，没有命名。

xfinder 的 500-item 阈值：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:125
if source.count < 500 { ... }

// macos/Sources/XFinder/WorkspaceModel.swift:173
if source.count < 500 { ... }
```

**失败场景**：有人想调高阈值到 1000（比如发现某些机器上 800 个文件还是卡），改了 `:125` 忘了改 `:173`。结果是：排序在 1000 项时异步了，筛选在 1000 项时还是同步——用户仍然感觉卡顿，而代码读起来像是「都改了」。

**评审建议**：提取成常量，并写清为什么是这个值：

```swift
/// 超过此数量则把排序/筛选放到后台任务，避免主线程卡顿。
/// 500 是实测值：一万个文件时同步排序约 40ms，500 个约 1ms。
private static let asyncThreshold = 500
```

---

## 17.4 缺陷模式 3：错误处理不一致

**症状**：同一个项目里，相同的失败在不同地方被报成不同的错误。

xfinder 的 `list` 把所有错误都报成「没有权限查看」：

```swift
// macos/Sources/XFinder/FileService.swift:474-478
do {
    urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(entryKeys))
} catch {
    throw FileError.unreadable(url.path)
}
```

**失败场景**：用户的磁盘满了（ENOSPC），或者进程 fd 耗尽（EMFILE），这两种错误都会被报成「没有权限查看 /Users/x/Documents」。用户去检查「隐私与安全性 → 文件与文件夹」权限，发现没问题，反而困惑。真实原因（磁盘满）被隐藏了。

**对比**：同一个项目里的 `DirectoryComparison.directorySnapshot`（DirectoryComparison.swift:61）用的是 `try url.resourceValues(forKeys:)`，抛出的是原始 Cocoa 错误，没有任何包装。三个目录遍历实现（`list`、`search`、`directorySnapshot`）有三套不同的错误策略。

**评审建议**：
- 区分「用户能理解并能行动」的错误（权限不足）和「用户无能为力」的错误（磁盘满）。
- 至少在 `.unreadable` 之外加一个 `.outOfSpace` 之类的 case，或者保留原始 error 让上层决定。

---

## 17.5 缺陷模式 4：批量操作非原子

**症状**：循环里逐个执行会失败的操作，第一个失败就抛出，但前面的已经生效了。

xfinder 的 `trash`：

```swift
// macos/Sources/XFinder/FileService.swift:755-759
static func trash(_ urls: [URL]) throws {
    for url in urls {
        try fm.trashItem(at: url, resultingItemURL: nil)
    }
}
```

**失败场景**：用户选中 5 个文件按 Cmd-Delete。前 2 个成功进了废纸篓，第 3 个因为权限失败抛错。`WorkspaceModel.trashSelection`（:978-988）捕获后 `show(error.localizedDescription)` 提示失败，但：
- 用户不知道前 2 个已经被删了。
- `notifyDirectories` 在 throw 时被跳过，UI 不刷新，列表里还显示着已进废纸篓的文件。

**评审建议**：返回明细而不是中途抛出：

```swift
struct TrashResult {
    let trashed: [URL]
    let failed: [(url: URL, error: Error)]
}
```

---

## 17.6 缺陷模式 5：no-op 没有反馈

**症状**：操作成功了但什么都没发生，用户不知道。

xfinder 的 `transfer` 在「把文件移到它已经在的目录」时：

```swift
// macos/Sources/XFinder/FileService.swift:658-659
let sources = sources.filter { op != .move || !sameDirectory($0.deletingLastPathComponent(), dest) }
guard !sources.isEmpty else { return false }
```

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:842
guard didTransfer else { return }
```

**失败场景**：用户从 A 栏复制文件，然后在 A 栏自己身上按 Cmd-V。`FileService.transfer` 过滤掉源文件（同目录的 move 是 no-op），返回 `false`。`WorkspaceModel.transfer` 的 `guard didTransfer else { return }` 直接返回——**没有任何 toast，没有任何视觉变化**。用户以为程序卡了。

**评审建议**：`guard didTransfer else { show("文件已在目标文件夹中"); return }`。

---

## 17.7 缺陷模式 6：大小写敏感性未考虑

**症状**：文件存在性检查用了区分大小写的比较，但底层卷不区分大小写。

xfinder 的 `rename`：

```swift
// macos/Sources/XFinder/FileService.swift:747-750
let dest = url.deletingLastPathComponent().appendingPathComponent(trimmed)
if dest.path != url.path && fm.fileExists(atPath: dest.path) {
    throw FileError.failed("已经有同名项目")
}
```

**失败场景**：macOS 默认的 APFS 卷是大小写不敏感的。目录里只有 `report.txt`，用户重命名为 `Report.txt`：
- `dest.path != url.path` → `true`（字符串不同）。
- `fm.fileExists(atPath: "/x/Report.txt")` → `true`（大小写不敏感匹配到了 `report.txt`）。
- 抛出「已经有同名项目」，但根本没有冲突。

Finder 允许这种重命名。**这是一个日常操作直接失败的功能缺陷。**

**评审建议**：判断卷的大小写敏感性再决定比较方式：

```swift
let caseSensitive = (try? dest.resourceValues(
    forKeys: [.volumeSupportsCaseSensitiveNamesKey]
).volumeSupportsCaseSensitiveNames) ?? false
let conflict = caseSensitive
    ? fm.fileExists(atPath: dest.path)
    : fm.fileExists(atPath: dest.path) && !sameFile(url, dest)
```

xfinder 的 `transfer` 里其实已经有这个判断了（FileService.swift:660），`rename` 缺了。

---

## 17.8 缺陷模式 7：状态与显示不一致

**症状**：标志位先关，数据后到，中间有个窗口期显示错误的 UI。

xfinder 的 `reload`：

```swift
// macos/Sources/XFinder/WorkspaceModel.swift:223-231
Task { [weak self] in
    let result = await task.result
    guard let self, !task.isCancelled else { return }
    self.readTask = nil
    self.loading = false          // ← 第 227 行
    switch result {
    case .success(let contents):
        self.entries = contents.entries  // ← 数据在这里才写入
```

**失败场景**：用户切换到一个有 5000 个文件的目录。`loading` 变成 `false`，但 `entries` 的赋值会触发 `sortEntries()` → `filterEntries()`，而排序因为超过 500 项是异步的。在 `visible` 还没被填充的那几十毫秒里，视图走到空状态分支：

```swift
// macos/Sources/XFinder/WorkspaceView.swift:958-960
} else if pane.visible.isEmpty {
    VStack(spacing: 6) {
        Text(pane.filter.isEmpty ? "此文件夹是空的" : "没有符合筛选的项目")
```

用户看到「此文件夹是空的」闪了一下，然后 5000 个文件刷出来。

**评审建议**：把 `loading = false` 移到数据真正就绪之后，或者引入一个能区分「加载中」「加载完但是空」「加载完有数据」三态的状态。

---

## 17.9 缺陷模式 8：解析逻辑的往返不闭合

**症状**：读的时候能解析，写回去的时候用的是原始字符串，导致格式被污染。

xfinder 的 Finder 标签：

```swift
// macos/Sources/XFinder/FileService.swift:227-247
init(resourceName: String) {
    var parts = resourceName.components(separatedBy: "\n")
    if parts.count > 2, parts.last == "0" {
        parts.removeLast()
    }
    if let number = parts.last.flatMap(Int.init), (1...7).contains(number), parts.count > 1 {
        name = parts.dropLast().joined(separator: "\n")
        switch number {
        case 2: color = .green
        // ...
        default: color = .gray
        }
    } else {
        name = resourceName
        color = .gray
    }
}
```

macOS 的 Finder 标签 xattr 格式是 `名称\n颜色编号\n0`。两个问题：

**问题 A：无色标签解析错误。** macOS 给无色标签写的是 `"Plain\n0"`。此时 `parts.count == 2`，第一个 `if` 要求 `count > 2` 所以不剥离；第二个 `if` 里 `number == 0` 不在 `(1...7)` 范围，走 `else` 分支 → `name = resourceName` = `"Plain\n0"`。**标签名变成「Plain」加上一个换行符和「0」，直接显示在 UI 上。**

**问题 B：往返不闭合。** `TagsSheet.apply()`（ViewOptions.swift:100-102）把原始 xattr 字符串直接写回去：

```swift
let tags = names.map { name in
    oldTags[name] ?? FinderTag(name: name, color: newTagColor).resourceName
}
```

原始字符串是 `"Project Blue\n4\n0"`。写回去后 macOS 追加成 `"Project Blue\n4\n0\n0"`。再解析时：`parts.count == 4 > 2`，`parts.last == "0"` → 剥离一个 → 变成 `"Project Blue\n4\n0"`，`count == 3 > 2` 但 `parts.last` 是 `"0"` 不是数字范围 → 走 `else` → `name = "Project Blue\n4\n0"`。**标签名彻底损坏。**

**评审建议**：读和写必须用同一套编解码逻辑。写的时候用 `FinderTag(name:color:).resourceName` 重新构造，不要透传原始字符串：

```swift
let tags = names.map { name in
    // 从解析后的 tag 对象重新生成，而不是用原始字符串
    FinderTag(name: name, color: existingColor(for: name) ?? newTagColor).resourceName
}
```

---

## 17.10 一份 Swift 评审检查清单

| # | 检查项 | 怎么查 |
|---|---|---|
| 1 | 有没有 `!` 强解包？ | 搜 `)!`、`]!`、` !`；确认是常量还是用户输入 |
| 2 | 有没有魔法数字？ | 搜重复出现的字面量，尤其是阈值和上限 |
| 3 | 错误有没有被吞掉？ | 搜 `try?`、`catch { }`；确认是有意的还是遗漏 |
| 4 | 错误信息准确吗？ | 看 `catch` 里把所有错误归为同一类的地方 |
| 5 | 批量操作原子吗？ | 搜 `for ... { try ... }`，看中途抛出会留下什么 |
| 6 | no-op 有反馈吗？ | 找 `guard ... else { return }` 后没有任何 UI 反馈的路径 |
| 7 | 并发操作串行化了吗？ | 找 `FileManager` 的写操作，确认没有和读操作并发 |
| 8 | 异步回调捕获 self 了吗？ | 搜 `Task {` 和 `DispatchQueue`，看有没有 `[weak self]` |
| 9 | 长循环检查取消了吗？ | 搜 `while` / `for` 循环，看有没有 `Task.isCancelled` |
| 10 | 状态标志和数据显示同步吗？ | 找 `loading = false` 这类赋值，看它和实际数据写入的先后 |
| 11 | 大小写/路径规范化考虑了吗？ | 看 `fileExists` 附近有没有对应的卷特性判断 |
| 12 | 编解码往返闭合吗？ | 找到写回原始字符串的地方，确认读用同一套逻辑 |
| 13 | 强制解包外的 `try!`？ | 搜 `try!` |
| 14 | 死代码？ | 用 grep 确认每个 `static func` 都有调用点 |

---

## 小结

- 评审顺序：并发 → 错误 → 状态 → 正确性 → 风格。
- 8 类高频缺陷：强制解包、魔法数字、错误处理不一致、批量非原子、no-op 无反馈、大小写敏感性、状态与显示不一致、编解码往返不闭合。
- 每个缺陷都要能写出**具体的失败场景**（什么输入 → 什么结果），否则不算发现。
- xfinder 的 `FinderTag` 往返损坏是「编解码不闭合」的典型：读的时候能解析，写回去用了原始字符串，第二次往返就坏了。
- 大小写敏感性问题在 macOS 上特别隐蔽，因为默认卷是大小写不敏感的，但路径字符串比较是区分大小写的。

## 练习

1. **用清单扫一遍**：拿第 17.10 节的 14 项清单扫 xfinder 的 `Sources/XFinder/`，为每一项写下结论（通过 / 有问题 + 行号）。

2. **修复 FinderTag 往返**：修改 `ViewOptions.swift:100-102`，让写回的标签用 `FinderTag(name:color:).resourceName` 重新构造，而不是透传原始字符串。然后修复 `FileService.swift:227-247` 的解析，让 `"Plain\n0"`（count == 2）也能正确剥离尾部 `"0"`。

3. **给 trash 加明细**：把 `FileService.trash` 改成返回 `(trashed: [URL], failed: [(url: URL, error: Error)])`，并在 `WorkspaceModel.trashSelection` 里提示「已废弃 N 个，M 个失败」。

4. **给 rename 加大小写判断**：参考 `FileService.transfer:660` 的写法，给 `FileService.rename` 加上卷大小写敏感性判断，让 case-only 重命名能成功。

5. **验证 no-op 反馈**：在 `WorkspaceModel.transfer` 的 `guard didTransfer else { return }` 后面加一句 `show("文件已在目标文件夹中")`，然后测试把文件粘贴到它所在的目录，确认有提示。

---

**下一章** → [第 18 章 学习路线与进阶资源](18-roadmap.md)

最后一章是给读者的路标：从「读完这本书」到「能独立写出 Swift macOS 应用」，中间还有哪些坑，以及去哪里继续深入。
