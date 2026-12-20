# 附录 A：Swift 语法速查表

一页纸速查。每一项都对应本书的章节，可回查深入讲解。

---

## 变量与常量

```swift
let immutable = 42          // 声明后不能改
var mutable = 42            // 可以改
mutable = 43

let inferred = "hello"      // 类型推断
let explicit: String = "hi" // 显式类型
```

## 基本类型

```swift
Int, Int8, Int16, Int32, Int64
UInt, UInt8, ...
Double, Float
String, Character
Bool
Array<T>, Dictionary<K, V>, Set<T>
Optional<T>  // T?
Tuple: (Int, String)
```

## 可选值

```swift
var maybe: String? = nil

if let value = maybe {          // 解包并使用
    print(value)
}

guard let value = maybe else {  // 解包，否则退出作用域
    return
}

let fallback = maybe ?? "default"   // nil 合并
maybe?.someMethod()                 // 可选链
let forced: String = maybe!         // 强制解包（危险）

if case let x? = maybe { }          // 模式匹配可选
```

详见[第 2 章](02-optionals.md)。

## 闭包

```swift
let greet = { (name: String) -> String in
    "Hello, \(name)"
}

let sorted = items.sorted { $0.name < $1.name }
let sorted2 = items.sorted(by: { $0.name < $1.name })

// 尾随闭包
doWork { print("done") }

// 捕获列表
Task { [weak self] in
    guard let self else { return }
    self.update()
}

// @escapuring
func register(_ handler: @escaping () -> Void) { }
```

详见[第 3 章](03-closures.md)。

## 函数

```swift
func greet(name: String, age: Int = 30) -> String {
    return "Hi \(name)"
}
greet(name: "Ann")                 // 参数标签
greet(name: "Ann", age: 25)

// 多返回值
func minMax(_ arr: [Int]) -> (min: Int, max: Int)? { }

// 变长参数
func sum(_ nums: Int...) -> Int { }

// inout
func swap(_ a: inout Int, _ b: inout Int) { }
```

## 集合操作

```swift
let nums = [1, 2, 3, 4, 5]

nums.map { $0 * 2 }                    // [2,4,6,8,10]
nums.filter { $0 > 3 }                 // [4,5]
nums.compactMap { $0 > 2 ? $0 : nil }  // [3,4,5]
nums.reduce(0, +)                      // 15
nums.sorted(by: >)
nums.contains { $0 == 3 }
nums.first(where: { $0 > 3 })

let dict = ["a": 1, "b": 2]
dict.mapValues { $0 * 10 }
dict.keys.sorted()

let set: Set<Int> = [1, 2, 3]
set.contains(2)                        // O(1)
```

## 结构体、类、枚举

```swift
struct Point {                       // 值类型
    var x: Int
    var y: Int
    init(x: Int, y: Int) { ... }
}

final class Node {                    // 引用类型
    var value: Int
    init(value: Int) { self.value = value }
}

enum Direction {                     // 值类型
    case north, south
    case custom(Int, String)          // 关联值
}

indirect enum Tree {                  // 递归
    case leaf
    case node(Tree, Tree)
}
```

## 属性包装器

```swift
@Published var count = 0             // Combine
@State private var text = ""         // SwiftUI：视图拥有
@Binding var text: String            // SwiftUI：引用
@StateObject private var model = M() // SwiftUI：拥有对象生命周期
@ObservedObject var model: M         // SwiftUI：观察他人对象
@EnvironmentObject var model: M      // SwiftUI：环境注入
@Environment(\.dismiss) var dismiss   // SwiftUI：环境值
@FocusState private var focused: Bool // SwiftUI：焦点
```

## 属性观察

```swift
var count = 0 {
    didSet { print("old: \(oldValue), new: \(count)") }
    willSet { print("about to be \(newValue)") }
}

private(set) var count = 0           // 只允许类内修改
```

## 协议

```swift
protocol Greeter {
    associatedtype Output            // 关联类型
    func greet() -> Output
    var name: String { get }
}

extension Greeter {                   // 默认实现
    var name: String { "anonymous" }
}

struct English: Greeter {
    typealias Output = String
    func greet() -> String { "Hello" }
}

func process<T: Greeter>(_ item: T) { }   // 泛型约束
func process<T>(_ item: T) where T: Greeter, T.Output == String { }

protocol P {}
func f(_ p: any P) { }                // 存在类型（动态分发）
func g() -> some P { ... }            // 不透明类型（静态分发）
```

详见[第 4 章](04-protocols.md)。

## 错误处理

```swift
enum MyError: Error, LocalizedError {
    case notFound(String)
    var errorDescription: String? {
        switch self {
        case .notFound(let p): return "找不到 \(p)"
        }
    }
}

func risky() throws -> String { throw MyError.notFound("x") }

do {
    let r = try risky()
} catch MyError.notFound(let p) {
    print(p)
} catch {
    print(error.localizedDescription)
}

let opt = try? risky()                // 错误 → nil
let result: Result<String, Error> = Result { try risky() }
```

详见[第 5 章](05-errors.md)。

## 并发

```swift
// async 函数
func fetch() async throws -> Data { }

// async let：并行执行多个
async let a = fetchA()
async let b = fetchB()
let (ra, rb) = try await (a, b)

// Task
let task = Task { await doWork() }
let value = await task.value
task.cancel()

// detached：真正的后台
Task.detached(priority: .utility) {
    let result = heavyComputation()
    await MainActor.run { self.result = result }
}

// 取消检查
try Task.checkCancellation()
if Task.isCancelled { return }

// 隔离
@MainActor
class ViewModel { }

nonisolated func pureFunction() { }

actor DataStore {
    var items: [Int] = []
}

// Sendable
struct Payload: Sendable { let id: Int }
```

详见[第 6 章](06-concurrency.md)、[第 7 章](07-actors.md)。

## SwiftUI 速查

```swift
struct MyView: View {
    @State private var value = 0
    @StateObject private var model = Model()
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {         // 容器
            HStack { }
            Text("hello")
                .font(.headline)
                .padding()
                .foregroundStyle(.secondary)

            TextField("输入", text: $value)
                .focused($focused)
                .onSubmit { submit() }

            List(items, selection: $selection) { item in
                Row(item).tag(item.id)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))]) { }
            }

            ForEach(items) { item in }        // 需要 Identifiable
            ForEach(items, id: \.self) { }     // 或显式 id

            Button("确定") { }
                .keyboardShortcut(.defaultAction)
                .disabled(false)

            .sheet(isPresented: $showing) { }
            .sheet(item: $payload) { }         // 需要 Identifiable
            .alert("标题", isPresented: $showing) { }
            .confirmationDialog("标题", isPresented: $showing) { }

            .task { await load() }             // 视图出现时执行，自动取消
            .task(id: id) { await load(id) }
            .onChange(of: value) { newValue in }
            .onAppear { }
            .onDisappear { }
            .onReceive(publisher) { }
            .onDrag { provider }
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in }

            NavigationSplitView { } detail: { }
        }
    }
}
```

详见[第 9 章](09-swiftui.md)、[第 10 章](10-observation.md)。

## 字符串

```swift
let s = "hello"
s.uppercased()
s.hasPrefix("he")
s.split(separator: ",")
s.replacingOccurrences(of: "a", with: "b")
"a\(x)b"                            // 插值
String(format: "%.1f", 3.14159)
s.trimmingCharacters(in: .whitespacesAndNewlines)
```

## 数值与日期

```swift
Int("42")                            // Optional<Int>
Double("3.14") ?? 0
max(1, 2), min(1, 2), abs(-1)
let fmt = NumberFormatter()
Date()
let iso = ISO8601DateFormatter()
```

## 泛型

```swift
func swap<T>(_ a: inout T, _ b: inout T) { }

struct Stack<Element> {
    var items: [Element] = []
    mutating func push(_ item: Element) { items.append(item) }
    mutating func pop() -> Element? { items.popLast() }
}

func makeArray<T>(_ values: [T]) -> [T] { values }
```

## 类型转换

```swift
let n = Int("42")                     // 可选
let s = String(42)                    // 一定成功
let d = Double("3.14")                // 可选
let a = value as? SomeType            // 安全转换
let b = value as! SomeType            // 强制转换（危险）
if value is SomeType { }             // 类型检查
```

## 运算符

```swift
a ?? b                               // nil 合并
a?.b                                 // 可选链
a ?? b ?? c                           // 可链
x += 1, x -= 1, x *= 2
let r = 1...5                         // 闭区间
for i in 1...5 { }
let arr = Array(1...5)
if case 1...3 = value { }
```

## SwiftPM

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [.macOS(.v13)],
    dependencies: [ .package(url: "...", from: "1.0.0") ],
    targets: [
        .executableTarget(
            name: "MyApp",
            dependencies: [ .product(name: "Lib", package: "Dep") ],
            linkerSettings: [ .linkedFramework("SwiftUI") ]
        ),
        .testTarget(name: "MyAppTests", dependencies: ["MyApp"], path: "Tests")
    ]
)
```

## 常用命令

```bash
swift build                    # 调试构建
swift build -c release         # 发布构建
swift build --show-bin-path    # 二进制路径
swift test                     # 跑测试
swift test --filter XxxTests   # 跑特定测试
swift test --skip XxxTests     # 跳过特定测试
swift package clean            # 清理
swift package resolve          # 解析依赖
swift-format                   # 格式化（Swift 6 内置）
```
