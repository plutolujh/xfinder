# 第 2 章 可选值：Swift 的核心张力

如果把 Swift 比作一座城市，`Optional` 就是它的基础设施：水管、电线、下水道。你不需要每天去想它，但它每一秒都在支撑所有东西运转。

xfinder 里，可选值无处不在：

```swift
@Published var searchHits: [FileEntry]? { didSet { sortEntries() } }
@Published var error: String?
@Published var renaming: URL?
@Published private(set) var freeSpace: Int64?
private var lastClickedURL: URL?
private var sortTask: Task<([FileEntry], [URL: Int]), Never>?
```

`macos/Sources/XFinder/WorkspaceModel.swift:73,56,60,63,71`

不处理好 `Optional`，你连 xfinder 的第一个按钮都点不动；处理好了，编译器会替你扫清绝大多数「空指针」类崩溃。本章讲清楚 `Optional` 是怎么设计的，以及怎么不写成痛点。

## 本章目标

读完这一章，你应该能够：

- 说清 `Optional<T>` 的本质：它不是「可能为 nil 的 T」，而是「要么有 T，要么没有任何值」的两个 case 的枚举
- 熟练使用 `if let`、`guard let`、`??`、`if case let` 四种拆包场景，并知道各自的语义边界
- 理解「隐式解包」 `!` 为什么是 Swift 里最危险的符号，以及什么时候（极少数情况下）可以接受
- 用 `map`/`flatMap`/`compactMap` 对可选值做链式变换
- 识别 xfinder 里哪些可选值属于「正常业务状态」，哪些属于「数据格式不兼容」应该改成非可选
- 理解 `as?` / `as!` 和 `is` 在类型投影中的作用

## 前置知识

第 1 章：Swift 的值类型与 `enum` 的基础。

---

## 2.1 Optional 是一个枚举

先说结论，消除一个常见误解：

> `Optional<T>` 不是「给 T 加了个 nil 的特殊语法糖」。它是一个**标准库里的普通枚举**：

```swift
enum Optional<Wrapped>: ExpressibleByNilLiteral {
    case none
    case some(Wrapped)
}
```

所以 `String?` 就是 `Optional<String>`，它的值要么是 `.none`，要么是 `.some("hello")`。

写 `var x: String?`，编译器看到的是 `Optional<String>`。写 `x = nil`，实际是 `x = .none`。写 `let y: String = "hi"`，类型是 `String`，不是 `Optional<String>`，二者不兼容。

这是 Swift 和 Java/Go/C 最大的分水岭：**没有一个对象默认可以是 nil**。`String` 永远不是 `String?`，`Int` 永远不是 `Int?`。要表示「可能为空」，必须显式写 `?`。

### 这和 Java 的 `null` 有什么区别

Java 里，引用类型变量天然可以持有 `null`；C 里，指针天然可以是 `NULL`。Swift 里不是——只有显式标了 `?` 的类型才可以。

xfinder 反复体现这个设计：

```swift
let name = FileService.displayName(for: url)    // String，绝对不会为 nil
let size = entry.size                            // Int64，绝对不会为 nil
let targetPath = entry.targetPath                // String? —— 只有符号链接/别名才有
```

`macos/Sources/XFinder/FileService.swift:771-776`（`displayName`）和 `macos/Sources/XFinder/FileService.swift:42-57`（`FileEntry.targetPath`）

编译器强迫你处理 `targetPath: String?` 的「没有值」情况。这不是啰嗦，这是**把运行时的空指针崩溃，提前到编译期变成类型错误**。

> **最佳实践**
>
> 默认情况下，不要让类型变成可选。只有当「没有值」本身是一个**合法、可被理解的业务状态**时，才用 `?`。
> - `targetPath: String?` —— 普通文件没有目标，这是合法状态 ✅
> - `error: String?` —— 操作成功时没有错误，这是合法状态 ✅
> - 把「搜索没结果」做成 `searchHits: [FileEntry]?` —— 不太理想，空数组 `[]` 就能表达，用可选反而多了一种状态（见第 7 章的空态判断）

---

## 2.2 拆包：四种真实用法

xfinder 里最常见的拆包场景，按频率排序：

### 1. `guard let` —— 早期退出，保护后续逻辑

`guard let` 是 Swift 里「可选处理的主力」。它的语义是：要么提取出值，后续代码继续；要么立即退出当前作用域。

```swift
func updateSidebarFavorite(_ favorite: SidebarFavorite) {
    guard let index = sidebarFavorites.firstIndex(where: { $0.id == favorite.id }) else {
        return
    }
    let name = favorite.name.trimmingCharacters(in: .whitespacesAndNewlines)
    // ...
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:1020-1025`

`guard let` 的关键规则：`else` 分支**必须**退出当前作用域（`return`、`break`、`continue`、`throw`、`fatalError`）。离开 `guard` 之后，`index` 在后面的代码里就是**非可选的** `Int` 了，不用再 `!`。

### 2. `if let` —— 在分支里使用值

```swift
func openTerminal(at url: URL) {
    let quoted = "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    let cmd = "cd " + quoted
    // ...
    var error: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&error)
    if error != nil {
        // 失败时复制 cd 命令到剪贴板，作为降级方案
        NSPasteboard.general.setString(cmd, forType: .string)
        show("已复制 cd 命令")
    }
}
```

`macos/Sources/XFinder/WorkspaceModel+Interactions.swift:211-221`

这里 `NSAppleScript(source:)` 返回 `NSAppleScript?`（构造可能失败），所以用 `?.` 可选链调用方法；`error` 是 `NSDictionary?`，用 `if error != nil` 判断。

### 3. `??` —— nil 合并运算符，提供默认值

```swift
func addPane(at url: URL? = nil) {
    let pane = PaneModel(url: url ?? current.url)
    // ...
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:1990`

`url ?? current.url` 的意思是：「如果 `url` 不是 nil，用它；否则用 `current.url`」。结果是非可选的 `URL`。

这种写法在 xfinder 里非常常见，尤其是 UserDefaults 读取：

```swift
let view = UserDefaults.standard.string(forKey: "xfinder.defaultView") ?? "list"
// ...
pane.iconSize = item.iconSize ?? (item.view == "icon" ? max(20, saved.iconSize) : saved.iconSize)
```

`macos/Sources/XFinder/WorkspaceModel.swift:156`、`:749`

`??` 右侧的值只在左侧为 nil 时才会求值（短路求值），所以放一些稍微贵的计算是安全的。

### 4. `if case let` —— 配合模式匹配

xfinder 里的侧栏区分「收藏组」和「最近/位置/网络/标签」：

```swift
switch section {
case .favoriteGroup(let group):
    let favorites = model.sidebarFavorites.filter { $0.groupName == group }
    // ...
case .recents:
    // ...
}
```

`macos/Sources/XFinder/SidebarView.swift:105-128`

这里的 `let group` 是解构枚举关联值，本质也是一种「从可选/关联值里取值」的模式匹配。

---

## 2.3 可选链：`?.` 是 Swift 的杀手锏

当链式调用的某一环节可能为 nil，整条链优雅地短路，返回 nil，不崩溃：

```swift
let editorURL = url.deletingLastPathComponent().appendingPathComponent(trimmed)
// ...
guard let editor = field.currentEditor() else { ... }
// （可选链用于遍历可选对象的属性）
```

可选链最常见的 xfinder 用法：

```swift
NSAppleScript(source: source)?.executeAndReturnError(&error)
```

`macos/Sources/XFinder/WorkspaceModel+Interactions.swift:211`

如果 `NSAppleScript(source:)` 构造失败，整条链什么都不做，`error` 不会被赋值。

再比如读取自定义扩展属性（Finder 标签颜色）：

```swift
let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
guard size > 0 else { return fallback }
var data = Data(count: size)
let readSize = data.withUnsafeMutableBytes { buffer in
    getxattr(url.path, attribute, buffer.baseAddress, size, 0, XATTR_NOFOLLOW)
}
guard readSize == size,
      let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else {
    return fallback
}
return names
```

`macos/Sources/XFinder/FileService.swift:523-536`

注意 `try?` 的用法：`PropertyListSerialization.propertyList(from:format:)` 是 throwing 的，`try?` 把「抛错」变成「返回 nil」，配合 `as? [String]` 再过滤一次类型。这把一个可能抛异常的调用，变成了一个普通的可选值判断。

> **最佳实践**
>
> `try?` 是「错误变成 nil」的简写。它适合「失败了就算了」的场景（如读取可选的扩展属性），不适合「失败必须告知用户」的场景（后者要用 `do/catch`，见第 5 章）。

---

## 2.4 隐式解包 `!`：最危险的符号

Swift 允许写 `String!`（Implicitly Unwrapped Optional，IUO）和 `value!`（强制解包）。**这是 Swift 里唯一会让程序崩溃的运算符。**

xfinder 里到处都在用 `URL(string: ...)!` 这种隐式解包，因为编译器无法在编译期证明某个字符串一定是合法 URL：

```swift
private static let latestReleaseURL = URL(
    string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest"
)!
```

`macos/Sources/XFinder/UpdateChecker.swift:15`

以及：

```swift
let repositoryURL = URL(string: "https://github.com/plutolujh/xfinder")!
```

`macos/Sources/XFinder/XFinderApp.swift:249`

这里的 `!` 意味着：「我知道这个字符串是合法 URL，如果它不是，请立即崩溃。」在开发时这没问题——字符串是写死的；但如果以后这个 URL 变成用户输入，`!` 就是定时炸弹。

### 为什么 Swift 保留 `!`

因为有些东西编译器真的无法证明：

- `Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"` —— 这里 `as?` 是安全的类型投影，返回 `String?`，再用 `??` 兜底
- `UserDefaults.standard.string(forKey: ...)` —— 返回 `String?`，因为键可能不存在

这些地方用 `!` 是可以接受的，**前提是你对「这个值必然存在」有 100% 的把握**。

> **最佳实践**
>
> - 避免在产品代码里写 `value!`（强制解包）。如果必须用，加上注释说明为什么「绝对不可能为 nil」。
> - `URL(string:)` 等构造函数返回可选，不要习惯性地加 `!`；用 `guard let url = URL(string: s) else { ... }`。
> - `as?` 是安全的类型转换，`as!` 是危险的强制转换，优先用 `as?`。

---

## 2.5 map / flatMap / compactMap：给可选值做变换

Swift 的 `Optional` 是一个容器，可以用 `map` / `flatMap` / `compactMap` 操作：

```swift
let urlString: String? = "/Users/example/Documents"
let url: URL? = urlString.map { URL(fileURLWithPath: $0) }
// url 的类型是 URL？
```

如果 `urlString` 是 nil，`map` 里的闭包不会执行，结果仍是 nil。

`compactMap` 在数组上常用，过滤掉 nil：

```swift
let urls: [URL] = strings.compactMap { URL(string: $0) }
```

xfinder 里有类似的处理：

```swift
return urls.compactMap { url in
    let values = try? url.resourceValues(forKeys: Set(keys))
    return VolumeInfo(...)
}
```

`macos/Sources/XFinder/FileService.swift:410-419`

这里 `try?` 把可能抛错的 `resourceValues` 变成可选，`compactMap` 过滤掉读不到资源值的卷。这是一个非常地道的 Swift 模式：**先把异常变成可选，再过滤掉可选，最后得到干净的数组**。

---

## 2.6 xfinder 里的可选值图谱

把 xfinder 里所有的可选值梳理一遍，你会发现它们分成三类：

| 类型 | 例子 | 性质 | 建议 |
|---|---|---|---|
| **业务可选** | `targetPath: String?`（符号链接才有目标） | 正常状态，不可消除 | 保留 `?` |
| **UI 可选** | `error: String?`、`toast: String?`、`renaming: URL?` | 临时状态，会出现又消失 | 保留 `?` |
| **数据兼容可选** | `sectionOrder: [SidebarSection]` 用 `decodeIfPresent` 兜底 | 旧版 JSON 没这个字段 | 保留可选反序列化，但模型内部统一成非可选 |

第三类值得深入。`SidebarPreferences.sectionOrder` 在早期版本不存在，旧用户的 JSON 里没有这个字段。xfinder 用 `decodeIfPresent` 把缺失处理成 `[]`：

```swift
sectionOrder = try container.decodeIfPresent([SidebarSection].self, forKey: .sectionOrder) ?? []
```

`macos/Sources/XFinder/FileService.swift:227`

这种「外部可选、内部非可选」的模式，是数据格式演进的标准做法。解码时允许缺失，解码后模型里就是一个确定的值，后续代码不用再处理 nil。

---

## 小结

- `Optional<T>` 是 `.none` / `.some(Wrapped)` 的枚举，不是「可为 nil 的 T」
- 没有 `?` 的类型，绝对不会为 nil —— 编译器保证
- `guard let` 用于早期退出；`if let` 用于分支内使用；`??` 提供默认值；`?.` 可选链短路
- `!` / `as!` 是危险的强制操作，优先用 `if let` / `guard let` / `as?`
- `try?` 把错误变成 nil，适合「失败就算了」的场景
- 数据格式升级时：解码用 `decodeIfPresent` + 默认值，模型内部统一成非可选

## 练习

1. **找可选值**：在 `macos/Sources/XFinder/FileService.swift` 里找出所有 `?` 标记的属性和返回类型，列出来，并为每一个判断它属于「业务可选」「UI 可选」还是「数据兼容可选」三类中的哪一类。

2. **重构 `searchHits`**：`PaneModel.searchHits` 是 `[FileEntry]?`（可选数组）。把它改成非可选的 `[FileEntry]`，并调整所有读取方（`WorkspaceView.swift`、`WorkspaceModel.swift`），使逻辑等价。改完后，`searchHits == nil` 和 `searchHits.isEmpty` 这两种情况的语义是否仍然清晰？

3. **消除 `!`**：`UpdateChecker.swift:15` 用了 `URL(string: ...)!`。把它改成安全的可选绑定，并在构造失败时给用户展示一个友好的 toast（调用 `model.show(...)`），而不是崩溃。注意：这是静态属性，不能直接访问 model，你需要改成懒加载或在 `latestRelease()` 里处理。

4. **验证 `compactMap`**：写一段 Swift 代码，把 `["a", "b", nil-as-string]` 这样的数组（元素本身是 `String?`）用 `compactMap` 过滤成 `[String]`，再用 `map` 把每个元素加上前缀。对比 `compactMap` 和 `filter + map` 的写法差异。

5. **跑一次测试**：执行 `cd macos && swift test --filter UpdateCheckerTests`，确认测试通过。然后尝试把 `latestReleaseURL` 改成一个明显不合法的字符串，看看 `!` 会让测试怎么失败——用这个实验加深对强制解包的直觉。

---

**下一章** → [第 3 章 闭包、函数与高阶抽象](03-closures.md)

可选值解决「可能没有值」的问题；闭包解决「把行为当数据传递」的问题。在 xfinder 里，排序、筛选、目录读取都是把函数塞进 `Task.detached` 再在后台执行，理解闭包的逃逸与捕获，是理解第 6 章并发的前提。
