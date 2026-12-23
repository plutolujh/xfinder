# 第 4 章 协议与泛型：Swift 的抽象核心

如果闭包是 Swift 的快递网络，那么**协议（Protocol）**就是它的接口标准，**泛型（Generic）**就是它的标准化零件。

xfinder 的核心类型全靠协议组装：

```swift
struct FileEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    // ...
    var id: URL { url }
}

struct SidebarFavorite: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var url: URL
    var symbol: String
    var groupName: String
}

enum FileError: LocalizedError {
    case missing(String), notDirectory(String), unreadable(String)
    // ...
}
```

`macos/Sources/XFinder/FileService.swift:42-57`、`:49-63`、`:262-280`

`Identifiable` 让 SwiftUI 的 `List` 知道每一行是谁；`Hashable` 让它能放进 `Set` 和 `Dictionary` 做去重；`Codable` 让侧栏收藏能保存到磁盘；`LocalizedError` 让错误信息能本地化显示。泛型则出现在 `Array<FileEntry>`、`Set<URL>`、`Task<...>`、`Optional<T>` 等到处可见的类型里。

本章讲清楚协议和泛型的设计思路，以及在 xfinder 里怎么用它们写出可复用、可测试的代码。

## 本章目标

读完这一章，你应该能够：

- 定义协议，并让结构体/枚举/类遵循它
- 理解 `Identifiable`、`Hashable`、`Codable`、`Sendable`、`LocalizedError` 在 xfinder 里的具体作用
- 写泛型函数和泛型类型，理解泛型约束（`where` 子句）
- 区分 `some P`（opaque type）和 `any P`（existential），知道 SwiftUI `some View` 是什么意思
- 理解协议导出类型（AssociatedType）和 `Self` 要求
- 用协议替代类继承，实现面向协议编程

## 前置知识

第 1 章：结构体、枚举、类的基础；第 3 章：闭包与高阶函数。

---

## 4.1 协议：定义「能做什么」，而不是「是什么」

协议定义了一组属性和方法的规范，遵循协议的类型承诺实现这些成员。这和 Java 的 `interface`、Go 的 `interface` 类似，但 Swift 的协议更强大：它可以对结构体和枚举也生效，不仅仅是类。

### 一个最小的协议

```swift
protocol Named {
    var name: String { get }
    func describe() -> String
}

struct FileEntry: Named {
    let name: String
    func describe() -> String { "File: \(name)" }
}
```

### 为什么 xfinder 大量用协议

xfinder 里的 `FileEntry` 同时遵循三个标准库协议：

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

`macos/Sources/XFinder/FileService.swift:42-57`

| 协议 | 在 xfinder 里的作用 |
|---|---|
| `Identifiable` | SwiftUI `List` 需要知道每一行的唯一标识，`id = url` |
| `Hashable` | 能放进 `Set<URL>` 做选择集合，能当 `Dictionary` 的 key |
| `Sendable` | 能安全地在 `Task.detached` 等并发上下文中传递 |
| `Codable`（在 `SidebarFavorite` 里） | 侧栏收藏能序列化到 UserDefaults，持久化 |

每个协议都对应一类能力。`FileEntry` 遵循 `Hashable`，所以可以用 `selection: Set<URL>` 记录选中行；遵循 `Identifiable`，所以 `ForEach(entries) { entry in ... }` 不需要额外指定 id。

---

## 4.2 标准库协议速查

### Identifiable

```swift
protocol Identifiable {
    associatedtype ID
    var id: ID { get }
}
```

`id` 的类型由遵循者决定。`FileEntry` 用 `URL` 作为 id（文件路径天然唯一），`SidebarFavorite` 用 `UUID`。

### Hashable

```swift
protocol Hashable: Equatable {
    func hash(into hasher: inout Hasher)
}
```

遵循 `Hashable` 的类型自动遵循 `Equatable`。Swift 会为结构体自动合成 `hash(into:)` 和 `==`，只要所有存储属性本身也是 `Hashable`。

`PaneModel.selection` 是 `Set<URL>`，URL 遵循 `Hashable`，所以选中集合可以高效去重和查找。

### Codable

```swift
protocol Codable: Encodable & Decodable {}
```

`SidebarFavorite` 需要持久化到 `UserDefaults`，所以遵循 `Codable`：

```swift
struct SidebarFavorite: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var url: URL
    var symbol: String
    var groupName: String

    init(id: UUID = UUID(), name: String, url: URL, symbol: String = "folder", groupName: String = "个人收藏") {
        self.id = id
        self.name = name
        self.url = url
        self.symbol = symbol
        self.groupName = groupName
    }
}
```

`macos/Sources/XFinder/FileService.swift:107-121`

`URL` 和 `UUID` 本身都遵循 `Codable`，所以 `SidebarFavorite` 可以自动合成编解码。保存时用 `JSONEncoder`，读取时用 `JSONDecoder`，旧字段缺失可用 `decodeIfPresent` 兜底（见第 2 章的数据兼容模式）。

注意这里 `id` 是 `UUID` 而不是 `URL`：同一个收藏项在用户手动重命名后，`name` 变了但 `url` 也可能指向同一目录 —— 用 `UUID` 才是稳定标识符，不会因为路径变化而「换了一个人」。而 `FileEntry` 用 `url` 当 id 是因为文件条目本来就是一次目录扫描的产物，生命周期只有那一瞬间。

### Sendable

Swift 并发模型要求跨 `Task` 边界传递的值必须是 `Sendable`（线程安全）。`FileEntry` 是纯值类型，所有属性都是 `Sendable` 的（`URL`、`String`、`Int64`、`Bool`、`Date?`），所以自动合成 `Sendable` 符合。

### LocalizedError

```swift
enum FileError: LocalizedError {
    case missing(String), notDirectory(String), unreadable(String)
    case insideItself, conflict([NameConflict]), failed(String)
    
    var errorDescription: String? {
        switch self {
        case .missing(let path): return "找不到项目：\(path)"
        case .notDirectory(let path): return "不是文件夹：\(path)"
        case .unreadable(let path): return "没有权限查看：\(path)"
        case .insideItself: return "不能把文件夹移动到自身"
        case .conflict(let collisions): return "有名称冲突"
        case .failed(let msg): return msg
        }
    }
}
```

`macos/Sources/XFinder/FileService.swift:365-385`

`LocalizedError` 让 `error.localizedDescription` 能返回人类可读的中文消息，xfinder 的 toast 提示直接复用这个字符串。

---

## 4.3 泛型：写一次，适用于多种类型

泛型让函数和类型能处理「任何符合约束的类型」，而不是写死具体类型。

### 泛型函数

```swift
func swapTwoValues<T>(_ a: inout T, _ b: inout T) {
    let temp = a
    a = b
    b = temp
}
```

`<T>` 叫类型参数，调用时 Swift 根据实参推断 `T` 是什么。

### 泛型类型

```swift
struct Stack<Element> {
    var items: [Element] = []
    mutating func push(_ item: Element) { items.append(item) }
    mutating func pop() -> Element? { items.popLast() }
}
```

`Optional<T>`、`Array<T>`、`Dictionary<K, V>`、`Set<T>`、`Task<Success, Failure>` 都是泛型类型。

### 泛型约束：`where` 子句

不是所有类型都适合做泛型参数，可以加约束：

```swift
func printNames<T: Named>(_ items: [T]) {
    for item in items {
        print(item.name)  // T 遵循 Named，保证有 name 属性
    }
}

// 多个约束
func process<T: Identifiable & Hashable>(_ items: [T]) {
    // T 既要 Identifiable 又要 Hashable
}
```

xfinder 里的 `FileService.compareDirectories` 就是泛型约束的典型应用：

```swift
static func compareDirectories(
    _ request: DirectoryComparisonRequest
) async throws -> [FileStamp: DirectoryComparisonResult] {
    // ...
}
```

`macos/Sources/XFinder/DirectoryComparison.swift:47`

---

## 4.4 opaque type `some` vs existential `any`

这是 Swift 5.6+ 引入的重要区分，也是 SwiftUI 代码里最常见的 `some View`。

### `some P` —— opaque type（不透明类型）

```swift
func makeView() -> some View {
    Text("Hello")
}
```

`some View` 意味着：「这个函数返回某个遵循 `View` 的具体类型，但我不用告诉你到底是什么类型。」编译器知道具体类型，调用方不知道。

优点：返回类型是确定的单一类型，性能好，没有动态分发开销。

SwiftUI 里的 `body` 属性就是 `some View`：

```swift
var body: some View {
    List(...) { ... }
}
```

每个 SwiftUI 视图的 `body` 返回具体的视图树类型，编译器在编译期就知道，但对外隐藏实现。

### `any P` —— existential（存在类型）

```swift
let items: [any Named] = [FileEntry(...), Folder(...)]
```

`any Named` 意味着：「数组里每个元素可能是任何遵循 `Named` 的类型。」这是运行时动态分发，有性能开销，但更灵活。

Swift 5.6 开始，如果没有 `some` 或 `any`，编译器会给警告，提示你显式选择。

### 在 xfinder 里的体现

SwiftUI 视图到处都是 `some View`：

```swift
struct WorkspaceView: View {
    @ObservedObject var model: WorkspaceModel
    
    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
        } detail: {
            ContentView(model: model)
        }
    }
}
```

`macos/Sources/XFinder/AppKitBridges.swift:4`

而 xfinder 的模型层（`FileEntry`、`SidebarFavorite`）使用的是具体类型，没有 `any` 开销，因为它们在编译期就确定了。

> **最佳实践**
>
> - 函数返回值如果只需要暴露协议能力，用 `some P`，不要用 `any P`。
> - 集合里需要存不同具体类型但都遵循同一协议时，才用 `[any P]`。
> - 优先 `some`，因为静态分发更快，编译器也能做更多优化。

---

## 4.5 关联类型（AssociatedType）与 `Self`

协议里可以定义关联类型，让遵循者决定具体类型：

```swift
protocol Container {
    associatedtype Item
    var count: Int { get }
    mutating func append(_ item: Item)
    subscript(i: Int) -> Item { get }
}
```

`Item` 是关联类型，遵循 `Container` 的类型决定 `Item` 是什么。

`Self` 表示「遵循该协议的具体类型本身」：

```swift
protocol Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool
}
```

这里的 `Self` 在 `FileEntry` 里就是 `FileEntry`，在 `SidebarFavorite` 里就是 `SidebarFavorite`。

带关联类型的协议不能直接当作类型用（除非加 `any` 和 `where` 约束），这是 Swift 泛型系统的复杂部分之一。xfinder 里大部分情况下不需要直接处理关联类型，因为 `Identifiable` 和 `Hashable` 的标准实现已经够用了。

---

## 4.6 面向协议编程：用协议替代继承

传统的面向对象编程喜欢用类继承：`class WindowController: NSViewController`。Swift 更推荐**面向协议编程（Protocol-Oriented Programming, POP）**：定义能力协议，让结构体遵循，通过协议扩展提供默认实现。

### 协议扩展提供默认实现

```swift
protocol FileEntryRepresentable {
    var name: String { get }
    var iconName: String { get }
}

extension FileEntryRepresentable {
    var iconName: String {
        "doc"  // 默认图标
    }
}
```

遵循者可以不用实现 `iconName`，直接用默认值；也可以重写。

### xfinder 里的实际应用

`SidebarLocation` 枚举定义了侧栏的「位置」类型，每个位置有自己的图标、标题和对应路径：

```swift
enum SidebarLocation: String, CaseIterable, Identifiable, Sendable {
    case iCloudDrive
    case home
    case disk
    case airDrop
    case network
    case trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iCloudDrive: "iCloud 云盘"
        case .home: "家目录"
        case .disk: "Macintosh HD"
        case .airDrop: "隔空投送"
        case .network: "网络"
        case .trash: "废纸篓"
        }
    }

    var url: URL? {
        let home = FileService.home
        return switch self {
        case .iCloudDrive:
            home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        case .home:
            home
        case .disk:
            URL(fileURLWithPath: "/")
        case .airDrop, .network:
            nil
        case .trash:
            home.appendingPathComponent(".Trash")
        }
    }

    var finderApplicationName: String? {
        switch self {
        case .airDrop: "AirDrop.app"
        case .network: "Network.app"
        default: nil
        }
    }

    var finderIconName: String {
        switch self {
        case .iCloudDrive: "SidebariCloud"
        case .home: "SidebarHomeFolder"
        case .disk: "SidebarInternalDisk"
        case .airDrop: "SidebarAirDrop"
        case .network: "SidebarNetwork"
        case .trash: "TrashIcon"
        }
    }
}
```

`macos/Sources/XFinder/FileService.swift:141-198`

这里用枚举 + 计算属性，而不是建一堆子类。每个 case 都有自己的一组行为，代码紧凑，且枚举是值类型，天然线程安全。

三个细节值得注意：

1. **`String` 原始值**：`rawValue` 直接当 `id` 用（`var id: String { rawValue }`），因为这些 case 名本身已经唯一。
2. **`url` 是可选的**：`.airDrop` 和 `.network` 在文件系统里没有对应路径 —— 它们是「需要交给 Finder 的专用应用打开」的特殊位置。所以 `url: URL?` 而不是 `URL`，调用方必须处理「没有路径」的情况（见第 2 章）。
3. **`finderApplicationName` 和 `url` 是一对**：有应用名没路径的位置，直接启动 Finder 内置的那个应用；其余位置直接用 URL 打开。调用方 `openSidebarLocation`（`WorkspaceModel.swift:1234-1254`）就是按这个分工写：

```swift
func openSidebarLocation(_ location: SidebarLocation, inOther: Bool = false) {
    if let applicationName = location.finderApplicationName {
        let applicationURL = URL(
            fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications"
        ).appendingPathComponent(applicationName)
        guard FileManager.default.fileExists(atPath: applicationURL.path) else {
            show("系统中找不到 \(location.title)")
            return
        }
        guard NSWorkspace.shared.open(applicationURL) else {
            show("无法打开 \(location.title)")
            return
        }
        return
    }
    guard let url = location.url else {
        show("此侧栏位置没有可打开的路径")
        return
    }
    openPlace(url, inOther: inOther)
}
```

`macos/Sources/XFinder/WorkspaceModel.swift:1234-1254`

注意两个 `guard` 是**串联**的：先判「有应用名 → 走应用路径」，再判「有 URL → 走路径」。因为 `url` 是可选的，最后那个 `guard let url` 同时承担了「兜底」和「解包」两个职责。

而「最近项目」「标签」「收藏分组」这些不属于「物理位置」的侧栏项，由另一个枚举 `SidebarSection` 承担：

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

`macos/Sources/XFinder/FileService.swift:123-139`

`SidebarSection` 需要 `Codable`，因为整个侧栏布局（`SidebarPreferences`）要存进 `UserDefaults`；`SidebarLocation` 不需要，因为它是由代码固定写死的、不可配置的。

---

## 4.7 小结：协议与泛型在 xfinder 里的分工

| 特性 | xfinder 里的典型用途 |
|---|---|
| `Identifiable` | `FileEntry.id = URL`，SwiftUI `List` 行标识 |
| `Hashable` | `selection: Set<URL>`，去重，Dictionary key |
| `Codable` | `SidebarFavorite` 持久化到 UserDefaults |
| `Sendable` | `FileEntry` 跨 `Task.detached` 传递 |
| `LocalizedError` | `FileError` 的本地化错误消息 |
| 泛型函数/类型 | `Array<FileEntry>`、`Set<URL>`、`Task<...>` |
| `some View` | SwiftUI 视图的 `body` 返回类型 |
| 枚举 + 协议 | `SidebarLocation` 侧栏位置定义 |

> **最佳实践**
>
> - 值类型（struct/enum）优先遵循协议，不用为了复用而建类继承。
> - 需要持久化的模型遵循 `Codable`；需要跨线程传递的值遵循 `Sendable`；需要被 List/ForEach 识别的遵循 `Identifiable`。
> - 函数返回值用 `some P` 隐藏具体实现；集合需要多态时才用 `any P`。

## 练习

1. **协议遵循检查**：在 `macos/Sources/XFinder/FileService.swift` 里列出所有遵循 `Codable`、`Hashable`、`Identifiable`、`Sendable`、`LocalizedError` 的类型，并为每个类型说明它为什么需要这个协议。

2. **自定义协议**：定义一个协议 `FileAction`，要求有一个 `func perform() async throws` 方法。让 `TrashAction`、`RenameAction`、`CopyAction` 三个结构体分别遵循它，并在 `WorkspaceModel` 里用 `[any FileAction]` 数组统一调度。对比用「基类 + 继承」实现同样的功能，哪种更符合 Swift 风格？

3. **opaque vs existential**：把 `WorkspaceView.body` 的返回类型从 `some View` 改成 `any View`，编译会报什么错？改回 `some View` 后，解释为什么 SwiftUI 要求 `some` 而不是 `any`。

4. **关联类型实验**：定义一个带关联类型的协议 `Container`，让 `Array<FileEntry>` 和 `Set<URL>` 都遵循它。尝试写一个函数 `func printCount<T: Container>(_ c: T)`，看看能否通过编译。

5. **跑现有测试**：执行 `cd macos && swift test --filter UpdateCheckerTests`，确认测试通过。`UpdateChecker` 用了哪些协议（`LocalizedError`、`Error` 等）？

---

**下一章** → [第 5 章 错误处理：从 `throw` 到用户提示](05-errors.md)

协议和泛型搞定了数据的抽象；错误处理搞定了「事情出错时怎么告诉用户」。xfinder 的 `FileError` 是一个设计精良的 `LocalizedError` 枚举，下一章讲它是怎么被抛出、捕获、转成 toast 提示的。
