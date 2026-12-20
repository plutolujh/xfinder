# 第 1 章 从零到 `swift build`

xfinder 的第一行代码不是 `import SwiftUI`，而是一个没有任何修饰的枚举：

```swift
enum TransferOp: String, Codable {
    case copy
    case move
}
```

`macos/Sources/XFinder/FileService.swift:5`

一个从 Java 或 Go 过来的人看到这行，会觉得它平淡无奇 —— 不就是定义了两个常量吗？但如果你同时看过 Swift 的 `struct`、`enum`、协议扩展、`@propertyWrapper`，再回头看这四行，你会发现：它同时是**类型**、**命名空间**、**可序列化的值**，还自带一个 `Codable` 实现的钩子。

这本书的目标，就是让你读懂这一行背后的全部设计。

## 本章目标

读完这一章，你应该能够：

- 说清 Swift 的值类型（struct/enum）与引用类型（class）在语义上的根本差别，并用代码证明它
- 判断一个数据类型该用 `struct` 还是 `class`，并给出理由
- 读懂 `Codable`、`Hashable`、`Identifiable`、`Sendable` 这四个协议各自解决什么问题
- 用 SwiftPM 从零搭出一个能 `swift build` 的命令行程序，并解释 `Package.swift` 里每个字段的作用
- 看懂 xfinder 的 `FileEntry` 为什么几乎全部由 `let` 构成

## 前置知识

无。这是第一章。

需要你已具备的是：至少一门编程语言的经验、命令行基础、知道「编译」和「解释」的区别。

---

## 1.1 一切都是值

Swift 里最需要重新校准的直觉，来自它的类型系统顶层区分：

| 类别 | 关键字 | 语义 |
|---|---|---|
| **值类型** | `struct`、`enum` | 赋值、传参、放进集合时**复制** |
| **引用类型** | `class` | 赋值、传参时**共享同一个实例** |

这不是「性能优化」层面的选择，而是**语义**层面的选择。Swift 的官方文档把它称为 "value semantics" 与 "reference semantics"。

### 一个最小实验

```swift
struct Point {
    var x: Int
    var y: Int
}

final class Cursor {
    var x: Int
    var y: Int
}

var p1 = Point(x: 0, y: 0)
var p2 = p1
p2.x = 100

print(p1.x)   // 0   ← struct：p2 是独立副本
print(p2.x)   // 100

var c1 = Cursor()
var c2 = c1
c2.x = 100

print(c1.x)   // 100 ← class：c1 和 c2 是同一个对象
print(c2.x)   // 100
```

如果你来自 Java：上面 `class` 的行为和 Java 完全一致，`struct` 的行为则相当于 Java 里每个赋值都隐式调用了一次 `clone()`。

如果你来自 Go：`struct` 的行为类似 Go，但要注意 Go 的 struct 是**始终**值类型，而 Swift 允许你按需选择。

### 这个差别为什么重要

在 xfinder 里，这个差别被用作**并发安全的基石**。

`FileEntry` 是一个 `struct`：

```swift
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

`macos/Sources/XFinder/FileService.swift:18`

它是 `Sendable` 的 —— 意思是「可以安全地从一个并发上下文送到另一个」。为什么它能是？因为它所有的存储属性都是值类型（`URL`、`String`、`Bool`、`Int64`、`Date`、`String?`），而值类型天然没有跨线程共享的可变状态。

对比一下 xfinder 里的模型类：

```swift
@MainActor
final class PaneModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var url: URL
    @Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
    // ...
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:28`

`PaneModel` 是 `class`，是引用类型，它**不能**是 `Sendable` 的 —— 它有一堆 `@Published` 的可变状态，两根线程同时改它就是数据竞争。所以它被 `@MainActor` 隔离（详见第 7 章）。

**这就是 Swift 并发设计的全部秘密**：不是加锁，不是加锁的替代品 —— 而是用「值类型可自由传递，引用类型必须隔离」把大部分并发错误消灭在编译期。

> **最佳实践**
>
> 建模时先问：这个数据需要被多方观察和修改吗？
> - 需要 → `class` + `@MainActor`（或 `actor`）
> - 不需要，只是被搬运和读取 → `struct`，顺便直接拿到 `Sendable`

---

## 1.2 `let` 还是 `var`

Swift 用 `let` 和 `var` 区分常量与变量，而且**默认应该用 `let`**。

看 `FileEntry` 的定义：九个属性，八个是 `let`，唯一可变的 `id` 其实也是计算属性：

```swift
var id: URL { url }
```

这不是巧合。`FileEntry` 是从磁盘读出来的目录快照 —— 它描述的是某一时刻的状态，一旦生成就不该变。所以全部 `let`。

### `didSet` 是 Swift 的一个特色

`PaneModel` 里大量使用了属性观察器：

```swift
@Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
@Published var filter = "" { didSet { filterEntries() } }
@Published var showHidden = false { didSet { filterEntries(); onLocationChange?() } }
@Published var sortKey = "name" { didSet { sortEntries() } }
```

`macos/Sources/XFinder/WorkspaceModel.swift:31-44`

`didSet` 在**旧值被替换之后**触发。这比 setter 覆写更简洁，而且能读到新值：

```swift
@Published var view: String {
    didSet {
        if oldValue != view { iconSize = Self.defaultSize(for: view) }
        onLocationChange?()
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:45-50`

注意 `oldValue` 是 `didSet` 独有的 —— `willSet` 才有旧值，但那时新值还没定。

### `private(set)`：一个值得学的小技巧

```swift
@Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
```

这行的意思是：**属性对外可读，对内可写**。外部代码读 `pane.entries` 没问题，但只有 `PaneModel` 自己能改它。

在 SwiftUI 里这特别有用 —— 视图只该读状态，不该改状态：

```swift
// ✅ 视图读取状态
Text("\(pane.visible.count) 项")

// ❌ 视图试图直接改状态（编译报错）
pane.entries = []
```

xfinder 里凡是「外部只该触发一个动作、不该直接改数据」的地方都用了这个模式，比如 `visible`、`freeSpace`、`breadcrumb` 都是 `private(set)`。

> **最佳实践**
>
> - 默认用 `let`，只有在确实需要重新赋值时才用 `var`
> - `@Published private(set) var x` —— 让状态可读不可写，把修改权收回到模型内部
> - 用 `didSet` 表达「这个属性变了之后要做什么」，而不是到处散落调用

---

## 1.3 四个协议，一次看懂

`FileEntry` 声明了四个协议。它们每一个都解决一个具体问题。

### `Identifiable` —— 给 SwiftUI 一个稳定的身份

```swift
var id: URL { url }
```

SwiftUI 用 `id` 来判断「这是同一个东西吗」，从而决定要不要重建视图、要不要保留选中状态、要不要动画过渡。

xfinder 里的每个模型都实现了它，但方式不同：

```swift
struct Place: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL
    var id: URL { url }
}

struct TagGroup: Identifiable, Hashable, Sendable {
    let name: String
    let color: TagColor
    let resourceName: String
    var id: String { resourceName }
}
```

`macos/Sources/XFinder/FileService.swift:43`、`:183`

`TagGroup` 的 `id` 用 `resourceName` 而不是 `name`，因为同一个标签名可以有不同颜色（Finder 的标签就是「名字 + 颜色」的组合）。

### `Hashable` —— 让它能进字典和集合

`Hashable` 继承自 `Equatable`，要求两件事：能判断相等，能算哈希。

`FileEntry` 的 `Hashable` 是**自动合成**的 —— 编译器为它的所有存储属性各生成一段代码。这意味着 `FileEntry` 的相等性是**逐字段**的：两个 `url` 不同但 `name` 相同的 `FileEntry` **不相等**。

这在 xfinder 里是有意为之的。`selectedEntries` 依赖 `rowIndices` 做查找，而 `rowIndices` 是以 URL 为键的字典：

```swift
var selectedEntries: [FileEntry] {
    guard !selection.isEmpty else { return [] }
    return selection.compactMap { rowIndices[$0] }.sorted().map { sorted[$0] }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:207-211`

### `Codable` —— 序列化到 JSON

xfinder 要把窗口布局存到 `UserDefaults`：

```swift
struct SavedPane: Codable {
    var path: String
    var showHidden: Bool
    var view: String
    var iconSize: Double?
    var compactRows: Bool?
    var dateColumnWidth: Double?
    var sizeColumnWidth: Double?
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:5`

`Codable` 是 `Encodable` + `Decodable` 的组合，Swift 自动合成的实现会把属性名直接当作 JSON 的 key。

但自动合成不够用时，你要手写。看 `SidebarPreferences`：

```swift
struct SidebarPreferences: Codable, Sendable {
    var favorites: [SidebarFavorite]
    var groups: [String]
    var sectionOrder: [SidebarSection]
    var defaultsVersion: Int

    // ...
    private enum CodingKeys: String, CodingKey {
        case favorites, groups, sectionOrder, defaultsVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favorites = try container.decode([SidebarFavorite].self, forKey: .favorites)
        groups = try container.decode([String].self, forKey: .groups)
        sectionOrder = try container.decodeIfPresent([SidebarSection].self, forKey: .sectionOrder) ?? []
        defaultsVersion = try container.decodeIfPresent(Int.self, forKey: .defaultsVersion) ?? 0
    }
}
```

`macos/Sources/XFinder/FileService.swift:140-168`

**这里有个值得学的细节**：`decodeIfPresent` 配 `?? 默认值`。

xfinder 的侧栏偏好要能兼容旧版本用户的数据。早期版本存出来的 JSON 里没有 `sectionOrder` 和 `defaultsVersion` 两个字段，如果用 `decode`（非可选）就会解码失败，整个偏好丢失，用户的所有收藏夹都没了。用 `decodeIfPresent` 加默认值，就实现了**向前兼容的升级路径**。

这个模式是 Swift 里处理「数据格式会演进」的标准做法，第 15 章会专门展开讲。

### `Sendable` —— 可以跨并发边界传递

前面讲过：`FileEntry` 全是值类型字段，所以自动满足 `Sendable`。

注意 `Codable` 和 `Sendable` 经常同时出现，因为「要跨线程传递」和「要存到磁盘」是同一个数据的两面。

### 一个实用的速查

| 协议 | 你需要提供 | 什么时候要 |
|---|---|---|
| `Identifiable` | `var id: <Hashable>` | 放进 `ForEach`、`.sheet(item:)`、SwiftUI 列表 |
| `Hashable` | 全部字段自动合成，或手写 `==`/`hash(into:)` | 放进 `Set`、当字典键 |
| `Codable` | 自动合成，或手写 `init(from:)`/`encode(to:)` | 存 JSON、存 UserDefaults |
| `Sendable` | 全字段值类型即自动满足 | 要跨 actor / 跨线程传递 |

---

## 1.4 `enum` 比你想的强

Swift 的 `enum` 不是 C 那种「整数常量集合」。它是一个**带关联值的和类型（sum type）**，可以携带数据。

xfinder 的侧栏分组：

```swift
enum SidebarSection: Codable, Hashable, Identifiable, Sendable {
    case favoriteGroup(String)
    case recents
    case locations
    case network
    case tags

    var id: String {
        switch self {
        case .favoriteGroup(let name): "favorite:\(name)"
        case .recents: "recents"
        case .locations: "locations"
        case .network: "network"
        case .tags: "tags"
        }
    }
}
```

`macos/Sources/XFinder/FileService.swift:65-81`

`favoriteGroup` 携带一个 `String`，其他四个不携带。这就是「要么是一个有名收藏组，要么是最近使用/位置/网络/标签」的类型级表达 —— 编译器保证这五种情况穷尽，多一种少一种都会编译报错。

用 `switch` 穷举它时，Swift 要求你**处理所有情况**（除非有 `default`）：

```swift
switch section {
case .favoriteGroup(let group):
    let favorites = model.sidebarFavorites.filter { $0.groupName == group }
    // ...
case .recents:
    // ...
case .locations:
    // ...
case .network:
    // ...
case .tags:
    // ...
}
```

`macos/Sources/XFinder/WorkspaceView.swift:334-435`

没有 `default` 分支。加一个新 case 到枚举里，所有 switch 都会编译失败，强制你去处理。

### `switch` 作为表达式

上面那段 `id` 计算属性，注意 Swift 5.9 的一个能力：**`switch` 可以当表达式用**。

```swift
var id: String {
    switch self {
    case .favoriteGroup(let name): "favorite:\(name)"
    case .recents: "recents"
    // ...
    }
}
```

没有 `return`，没有 `case ...: return ...`。整个 `switch` 的值就是表达式的值。这在 Swift 5.9 之前需要写 `return`，5.9 之后（SE-0380）可以省掉。

**这不只是语法糖**。它让「多分支的值计算」变得像表达式一样自然，避免了 `var result: String` + 提前 return 的样板。

xfinder 里大量用了这个特性：

```swift
var finderLabelNumber: Int {
    switch self {
    case .gray: return 1
    case .green: return 2
    case .purple: return 3
    case .blue: return 4
    case .yellow: return 5
    case .red: return 6
    case .orange: return 7
    }
}
```

`macos/Sources/XFinder/FileService.swift:193-203`

这段用的是旧式的 `return`（每个 case 一行）。写成新式会更紧凑：

```swift
var finderLabelNumber: Int {
    switch self {
    case .gray: 1
    case .green: 2
    case .purple: 3
    case .blue: 4
    case .yellow: 5
    case .red: 6
    case .orange: 7
    }
}
```

> **最佳实践**
>
> - 有一组「互斥的、有或没有数据的情况」→ 用 `enum` + 关联值，别用多个 Bool 或魔法字符串
> - `switch` 尽量不写 `default`，让编译器帮你检查穷尽性
> - Swift 5.9+ 优先用「switch 作为表达式」的写法

---

## 1.5 魔法字符串是技术债

xfinder 早期版本用 `String` 表示视图模式：

```swift
@Published var view: String {
    didSet {
        if oldValue != view { iconSize = Self.defaultSize(for: view) }
        onLocationChange?()
    }
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:45`

而渲染的地方是这样：

```swift
} else if pane.view == "icon" && pane.searchHits == nil {
    iconGrid
        .contentShape(Rectangle())
} else {
    listBody
        .contentShape(Rectangle())
}
```

`macos/Sources/XFinder/WorkspaceView.swift:967-971`

**问题**：字符串 `"icon"` / `"list"` 散落在多处。如果有人拼错成 `"Icon"`，不会编译报错，只会静默地落到 list 分支。

更好的做法是定义枚举：

```swift
enum PaneViewMode: String, Codable, CaseIterable {
    case icon
    case list
}
```

然后：

```swift
@Published var view: PaneViewMode { didSet { /* ... */ } }
```

好处有三个：

1. 拼错是**编译错误**，不是运行时惊喜
2. `switch pane.view { case .icon: ...; case .list: ... }` 穷举检查
3. `CaseIterable` 白送「图标视图」「列表视图」两个菜单项的循环

> **最佳实践**
>
> 任何「有限的一组字符串」都应该是一个 `enum`，哪怕只有一个使用点。
> 字符串比较的成本不在于运行时，而在于**它把错误从编译期推迟到了用户点下去的那一刻**。

---

## 1.6 用 SwiftPM 搭起项目

现在动手。xfinder 的包定义只有 25 行：

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XFinder",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "XFinder",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "XFinderTests",
            dependencies: ["XFinder"],
            path: "Tests"
        )
    ]
)
```

`macos/Package.swift`

逐行拆解：

**`// swift-tools-version: 5.9`** —— 第一行必须是注释形式的版本声明。它决定这个清单用什么语法解析，也决定 Swift 语言模式。xfinder 声明 5.9，意味着即使你用 Swift 6.4 的编译器构建，语言模式仍按 5.9 的规则走。

**`platforms: [.macOS(.v13)]`** —— 最低支持版本。这里有个**重要陷阱**：SwiftPM 的 `platforms` 只设置*可用性标注的起点*，不会阻止你在代码里写 `macOS 14` 的 API。编译器会报错，但如果你写了 `#available` 检查，它能编译。

**`.executableTarget`** —— 生成一个可执行文件。`linkedFramework` 是必需的，因为 SwiftPM 不会自动链接系统框架。SwiftUI 和 AppKit 都要显式声明。

**`.testTarget`** —— 测试目标。`path: "Tests"` 说明测试代码不在默认的 `Tests/<TargetName>` 目录结构里，而是直接放在 `Tests/` 下。

### 构建与运行

```bash
cd macos
swift build              # 调试构建
swift build -c release   # 发布构建
swift test               # 跑测试
swift run                # 直接运行（但注意：没有 .app bundle）
```

最后一条对 macOS 应用有个**关键区别**：

> **最佳实践**
>
> `swift run` 启动的是一个裸的可执行文件，**没有 Info.plist、没有 bundle identifier、没有图标**。
> 对 xfinder 来说这意味着：
> - `Bundle.main.infoDictionary` 是空的 → 第 14 章会看到，版本号回退逻辑因此暴露
> - 没有 Dock 图标，窗口标题栏是默认的
> - 没有 `NSAppleEventsUsageDescription`（它来自 Info.plist）→ 在终端打开会失败
>
> 所以开发 macOS 应用时，应该用 `scripts/make-app.sh` 生成真正的 `.app` bundle 再跑，而不是 `swift run`。

---

## 1.7 `Foundation` 与 `Darwin`

xfinder 的 `FileService.swift` 开头是：

```swift
import Foundation
import Dispatch
import Darwin
```

`macos/Sources/XFinder/FileService.swift:1-3`

- **`Foundation`** —— 跨平台基础库，提供 `URL`、`Data`、`Date`、`JSONEncoder`、`FileManager` 等
- **`Dispatch`** —— GCD，提供 `DispatchQueue`。xfinder 用它把文件操作扔到后台队列
- **`Darwin`** —— POSIX 系统调用。这里用它是为了 `getxattr`（读扩展属性，Finder 标签颜色就藏在那儿）

`Darwin` 的导入是第 13 章的主题。现在只要记住：**Swift 标准库之外，macOS 平台能力分三层**——

```
Swift 标准库          → Array, Dictionary, Optional, Result …
    ↓
Foundation            → URL, Date, JSON, FileManager, NotificationCenter
    ↓
Darwin / AppKit / SwiftUI  → POSIX 系统调用, 窗口, 控件, 视图
```

---

## 小结

- Swift 的顶层区分是**值类型 vs 引用类型**，这是语义选择，不是性能选择
- `struct` 是默认值。只有需要多方观察修改时才用 `class`
- `let` 是默认值；`private(set)` 把写权限收回到模型内部
- `Identifiable` / `Hashable` / `Codable` / `Sendable` 各自解决一个明确问题，绝大多数情况自动合成
- `enum` + 关联值是类型级的「互斥情况」，`switch` 穷举检查是免费的正确性保障
- 有限的一组字符串应该是 `enum`，不是 `String`
- `Codable` 的 `decodeIfPresent` + 默认值，是数据格式演进的向前兼容路径
- `platforms:` 不阻止你用高版本 API；`swift run` 不等于一个真实的 macOS 应用

## 练习

1. **读代码找魔法字符串**：在 `macos/Sources/XFinder/` 里找出所有用作「模式标志」的 `String`，列出来。提示：`view`、`sortKey` 是两个明显的候选。把 `view` 改成枚举 `PaneViewMode` 需要动几处？

2. **验证值语义**：新建一个 SwiftPM 临时包，写一段代码验证 `struct` 和 `class` 在**数组**里的行为差异。`var arr = [p1, p2]` 这种写法在 struct 和 class 下分别意味着什么？

3. **看看 `enum` 的 JSON 长什么样**：把 `SidebarSection` 单独拷到一个临时文件里编码一次。你会发现带关联值的 case 编出来是这样：

   ```json
   [{"favoriteGroup":{"_0":"个人收藏"}},{"recents":{}}]
   ```

   这个 `{"_0": ...}` 是 Swift 编译器自动合成的产物 —— 它能正确往返，但对人类不友好，而且**不保证跨 Swift 版本稳定**。请手写一套 `Codable`（用 `CodingKeys` + `init(from:)`），把 JSON 改成 `[{"kind":"favoriteGroup","name":"个人收藏"},{"kind":"recents"}]` 这种扁平形状。

   然后回答：如果你新增 `case remoteConnection(String)`，旧的 JSON 数据解码会怎样？你需要写额外的兼容分支吗？

4. **跑一次构建**：执行 `cd macos && swift build -c release`，然后 `swift run` 启动它。观察 Dock 图标和窗口标题 —— 验证本章「`swift run` 不是真 app」的论断。然后执行 `bash scripts/make-app.sh`，对比两者的区别。

5. **读 `Package.swift`**：把 `swift-tools-version` 改成 `6.0` 会发生什么？（先 `cp Package.swift /tmp/` 备份。）这和「语言模式」是什么关系？

---

**下一章** → [第 2 章 可选值：Swift 的核心张力](02-optionals.md)

在 xfinder 里，`Optional` 不是一个可选的特性 —— 到处都是它。`selectedEntries.first`、搜索结果 `searchHits: [FileEntry]?`、`targetPath: String?`、`error: String?`。理解 Swift 如何处理「可能没有值」，是理解后面所有并发和 UI 代码的前提。
