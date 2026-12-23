# 第 18 章 学习路线与进阶资源

读完这本书，你已经掌握了 Swift 的核心语言特性、并发模型、SwiftUI 心智模型和 AppKit 桥接。但「读完」和「能独立写出一个好用的 macOS 应用」之间还有距离。这一章是路标。

## 本章目标

读完这一章，你应该能够：

- 制定一份从「读完本书」到「能独立交付 macOS 应用」的具体计划
- 知道接下来该读什么、学什么、用什么工具
- 识别自己最容易掉进去的坑
- 建立一个可持续的练习节奏

## 前置知识

第 1～17 章全部。

---

## 18.1 三个阶段的学习路线

### 阶段一：把语法变成肌肉记忆（1～2 周）

**目标**：不看教程也能写出符合 Swift 风格的代码。

关键动作：
1. **重写一遍** `FileService` 的核心函数：不要看 xfinder 源码，自己写一遍 `list`、`rename`、`trash`。写完再对比源码，看漏了哪些「细节」（比如 `Task.checkCancellation()`、大小写判断）。
2. **做 100 道 Swift 练习题**：用 [Swift by Sundell 的 100 Days of Swift](https://www.swiftbysundell.com/100-days-of-swift)，每天一题。
3. **刻意练习可选值**：写代码时强迫自己不用 `!`，全部用 `if let` / `guard let` / `??`。一周后你会发现 `!` 变少了，代码的可读性变好了。

**检验标准**：能说出 `map`、`flatMap`、`compactMap` 三者的区别，并知道什么时候用哪个。

### 阶段二：写出真正的并发正确代码（2～4 周）

**目标**：写出不会崩溃、不会泄漏、能正确取消的并发代码。

关键动作：
1. **读完《Swift Concurrency》相关章节**：[Swift Concurrency](https://www.swift.org/documentation/swift-concurrency/) 官方文档，特别是 `Sendable` 和 actor isolation 两部分。
2. **刻意制造竞态**：写一个多线程读写共享状态的 bug，然后用 `actor` 修它，用 `@MainActor` 修它，用 `Task.detached` + 消息传递修它——比较三种方案的取舍。
3. **用 Instruments 的 Time Profiler 抓一次主线程卡顿**：在 xfinder 里打开一个 10000 文件的目录，对比同步排序和 `Task.detached` 排序的火焰图差异。

**检验标准**：能说清「什么时候该用 actor，什么时候用 `@MainActor`，什么时候用 detached task」。

### 阶段三：交付一个真实的 macOS 应用（1～3 个月）

**目标**：从零到发布一个别人能用的应用。

关键动作：
1. **选一个你自己会用的需求**。不要选「又一个 todo app」，选一个你每天真的想用的东西。动机决定你能不能坚持到发布。
2. **用 SwiftUI + SwiftPM 起步**，参考 xfinder 的 `Package.swift` 结构（macos/Package.swift:1-25）：
   ```swift
   // swift-tools-version: 5.9
   import PackageDescription

   let package = Package(
       name: "YourApp",
       platforms: [.macOS(.v13)],
       targets: [
           .executableTarget(
               name: "YourApp",
               linkerSettings: [
                   .linkedFramework("AppKit"),
                   .linkedFramework("SwiftUI"),
               ]
           ),
           .testTarget(name: "YourAppTests", dependencies: ["YourApp"], path: "Tests")
       ]
   )
   ```
3. **每天写测试**。xfinder 的 24 个测试覆盖了核心逻辑，你至少要覆盖你应用里最容易出错的那 20%。
4. **用 `make-app.sh` 的思路做打包脚本**（macos/scripts/make-app.sh），但**修好 Info.plist 污染问题**（不要修改 tracked 文件）。

**检验标准**：你的应用被另一个人安装并正常使用了至少一周。

---

## 18.2 后续该深入的主题

本书覆盖的是「入门到提高」的主干。以下主题是主干之后的分支：

### 并发深入

| 主题 | 为什么重要 | 资源 |
|---|---|---|
| 自定义 Actor | 需要保护跨线程共享的可变状态时 | Apple 的 "Concurrent Programming with Actors in Swift" WWDC session |
| `AsyncSequence` | 流式处理数据（文件监听、大文件读取） | Swift 标准库文档 |
| `withTaskCancellationHandler` | 正确传播取消 | 第 6 章已初步接触 |
| 结构化并发 | `async let`、`TaskGroup` | Swift Concurrency 文档 |
| Continuous Clock | 精确计时、超时控制 | macOS 13+ API |

### SwiftUI 深入

| 主题 | 为什么重要 | 资源 |
|---|---|---|
| `@Observable`（macOS 14+） | 细粒度依赖追踪，解决 xfinder 的核心性能债 | Apple "Observation" 文档 |
| 自定义 `Layout` 协议 | 替代 xfinder 的 `GeometryReader` workaround | WWDC23 "Custom Layouts" |
| `Transferable` | 新的拖放 API，替代 `NSItemProvider` | WWDC23 "Explore drag and drop" |
| `NavigationSplitView` | macOS 13+ 的原生分栏导航 | Apple 文档 |
| Scene 生命周期 | 多窗口、`SceneStorage`、`WindowGroup` | xfinder 第 12 章已初步接触 |

### AppKit 与系统集成

| 主题 | 为什么重要 | 资源 |
|---|---|---|
| `NSDocument` / `NSPersistentDocument` | 需要文档式架构时 | Apple 文档 |
| `NSOutlineView` / `NSTableView` | 大数据量表格（比 SwiftUI `List` 更可控） | Apple 文档 |
| Sandbox 沙盒 | 上架 Mac App Store 的必要条件 | Apple "App Sandbox" 文档 |
| Notarization 公证 | 公开分发的必要条件 | Apple "Notarizing macOS Software" |
| `NSMetadataQuery` | 原生 Spotlight 集成（替代 xfinder 的 `mdfind` 子进程） | Core Spotlight 文档 |

### 工程实践

| 主题 | 为什么重要 | 资源 |
|---|---|---|
| SwiftLint / SwiftFormat | 代码风格自动化 | 各自官网 |
| Swift Package Manager 进阶 | 本地依赖、资源包、插件 | SwiftPM 文档 |
| CI（GitHub Actions） | xfinder 目前缺失的一环 | GitHub Actions 文档 |
| Instruments 全家桶 | Time Profiler、Leaks、Allocations | Xcode 文档 |

---

## 18.3 最容易掉进去的 5 个坑

### 坑 1：以为 Swift 是「换个语法的 Java」

最常见的误解。Swift 有值类型、`Optional`、`Result`、协议扩展、`actor`——这些不是语法糖，是不同的编程范式。用 Java 的思维写 Swift，会写出「一个巨大的 class 到处传」这种代码，在 Swift 里既有性能问题（引用类型无法跨 actor），也有表达力问题（错误处理退化成字符串）。

**对策**：先掌握第 1、2、4、7 章的概念，再动手写业务代码。

### 坑 2：在 `body` 里做副作用

```swift
// ❌ 每次 body 重新求值都会执行
var body: some View {
    let x = doSomethingWithSideEffects()  // 读文件、发请求
    return Text("\(x)")
}
```

**对策**：副作用放 `.task`、`.onAppear`、`Button` action 里。`body` 应该是纯函数。

### 坑 3：什么都用 `@StateObject`

```swift
// ❌ 每次视图重建都会创建新的 model，状态全丢
struct MyView: View {
    @StateObject private var model = MyModel()
}
```

**对策**：自己创建的对象用 `@StateObject`，别人传进来的用 `@ObservedObject`，从环境拿的用 `@EnvironmentObject`。这一条对应第 9 章的核心内容。

### 坑 4：以为 `Task {}` 是后台线程

```swift
// ❌ 这个 Task 继承当前 actor（主线程），不是后台
Task {
    let data = try Data(contentsOf: bigFile)  // 还是在主线程阻塞！
}
```

**对策**：需要真正的后台执行用 `Task.detached`，或者把 IO 函数本身声明为 `async` 让 runtime 决定调度。

### 坑 5：不做取消检查

```swift
// ❌ 用户快速切换目录时，这些任务全部跑完
Task.detached {
    for file in files {
        process(file)  // 没有 Task.isCancelled 检查
    }
}
```

**对策**：长循环里每 N 项检查 `Task.isCancelled` 或 `try Task.checkCancellation()`。这是第 6 章的内容，也是 xfinder 做对了的地方。

---

## 18.4 一份 30 天练习计划

| 周 | 主题 | 产出 |
|---|---|---|
| 第 1 周 | 值类型、可选、错误处理 | 把 xfinder 的 `FileService.list` 和 `rename` 独立重写一遍 |
| 第 2 周 | 协议、泛型、闭包 | 给你的模型加 `Identifiable`、`Hashable`、`Codable`，写一个 `Dictionary` 索引 |
| 第 3 周 | 并发 | 把一个同步的文件遍历改成可取消的 `Task.detached`，加进度回调 |
| 第 4 周 | SwiftUI | 用 SwiftUI 写一个文件浏览器，列表 + 图标视图切换 + 排序 |
| 第 5 周（可选） | AppKit 桥接 + 打包 | 加一个 Quick Look 预览，写 `make-app.sh`，打包成 `.app` |

每天 1～2 小时，周末做一个稍大一点的练习。**关键不是做完，而是每一题都跑一遍 `swift build`，看编译器怎么说。**

---

## 18.5 持续学习的几个渠道

### 官方

- **Swift.org Documentation** — 语言和标准库的权威文档，写代码时随时查。
- **WWDC Sessions** — Apple 的年度技术大会视频。SwiftUI、并发、Observation 都有专门的 session，免费且质量极高。
- **Swift Package Index** — 社区包索引，找库用。

### 社区

- **Swift by Sundell**（Sundell 的博客 + 播客 + 100 Days of Swift）— 面向中高级，写法贴近生产代码。
- **Point-Free**（Point-Free 播客 + 视频）— 函数式 Swift 风格，技巧密度极高。
- **Hacking with Swift** — 面向初学者的教程，适合刚起步时快速建立信心。

### 读代码

最好的学习材料是**真实的开源项目**：

- [swift-server / 各类官方 sample code](https://developer.apple.com/documentation/) — Apple 官方示例，代码质量最高。
- [Xcode 的开源组件](https://github.com/apple/swift-*) — 工业级 Swift 代码。
- **xfinder 本书** — 一个完整的中型 macOS 应用。

---

## 18.6 结语

回到 xfinder 本身。这个项目有 9 个源文件、4,779 行代码、一个完整的文件管理器功能集：多栏浏览、拖放、标签、目录比较、Quick Look、自动更新。

它也有一堆真实的问题：标签往返损坏、case-only 重命名失败、空目录闪烁、保存风暴、两个 magic number。

**这正是它作为教材的价值。** 一个只有优点的项目没法教你——你不知道它为什么长这样。只有一个带着真实缺陷的项目，才能让你看到「这个决定的后果是什么」。

这本书里每一行代码引用都指向真实的文件真实的行号。你可以逐条去核对，也可以逐条去修复。

> Swift 的学习曲线不在语法，在**思维方式的转换**：
> 从「找到控件改属性」到「描述状态让框架推导界面」；
> 从「处理异常」到「让错误成为携带数据的值」；
> 从「共享可变状态」到「用类型系统隔离并发」。
>
> 一旦完成这三次转换，剩下的都是熟练度问题。

祝写得开心。

---

## 练习

1. **制定你的 30 天计划**：基于第 18.4 节的表格，结合你自己的项目，填出一份具体的每周任务表。

2. **选一个真实需求**：写下你想做的 app 的一句话描述、一句话说明「谁会用它、什么时候用」。如果写不出来，说明需求还不够具体，先想清楚。

3. **回看第 16 章的架构清单**：挑 3 条你觉得在自己项目里最容易犯的，写下具体怎么避免（比如用 lint 规则、code review checklist、或者写个模板函数）。

4. **给 xfinder 提一个 PR**：从第 17 章的练习里选一个你已经修好的改动（FinderTag 往返、rename 大小写、trash 明细、no-op 反馈），整理成一个完整的 PR 描述。这是把本书知识变成真实产出的最好方式。

---

**全书完** → 回到 [目录](README.md)｜继续查阅 [附录 A 语法速查](appendix-a-syntax.md)｜[附录 B 常见错误](appendix-b-troubleshooting.md)｜[附录 C 项目索引](appendix-c-project-map.md)

---

## 附录

- [附录 A：Swift 语法速查表](appendix-a-syntax.md) — 一页纸的语法速查
- [附录 B：常见错误与解决方案](appendix-b-troubleshooting.md) — 编译错误、运行时问题的排查
- [附录 C：xfinder 项目结构与文件索引](appendix-c-project-map.md) — 全部源文件的职责说明
