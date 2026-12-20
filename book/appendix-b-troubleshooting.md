# 附录 B：常见错误与解决方案

这个附录收集 Swift（尤其是 macOS + SwiftUI + 并发）开发者最常撞上的编译错误、运行时问题和它们的解法。xfinder 项目里真实遇到过的坑也在其中。

---

## 编译错误

### `Cannot convert value of type 'X' to expected argument type 'Y'`

**典型原因**：类型不匹配，或者可选值没解包。

```swift
// ❌
let name: String = entry.targetPath   // targetPath 是 String?

// ✅
let name: String = entry.targetPath ?? ""
```

### `Call to main actor-isolated instance method 'xxx' in a synchronous nonisolated context`

**典型原因**：在非 `@MainActor` 的上下文里调用主 actor 隔离的方法。

```swift
// ❌
func doStuff() {           // 非隔离的全局函数
    model.reload()         // model 是 @MainActor 类
}

// ✅ 方案 A：标记调用方
@MainActor
func doStuff() { model.reload() }

// ✅ 方案 B：切到主 actor
Task { @MainActor in model.reload() }
await MainActor.run { model.reload() }
```

**xfinder 里的例子**：`FileService` 故意不标 `@MainActor`，就是为了避免这类错误（第 7 章）。

### `Actor-isolated property 'xxx' can not be referenced from a Sendable closure`

**典型原因**：在 `Task.detached` 里捕获了 `@MainActor` 类的属性。

```swift
// ❌
Task.detached {
    self.entries = listing    // self 是 @MainActor 类
}

// ✅ 先取出值，在 detached 里用值
let url = self.url           // 在主 actor 上取值
Task.detached {
    let listing = try FileService.list(url)
    Task { [weak self] in self?.entries = listing }
}
```

### `Expression of type 'X' is not assignable to type 'some View'`

**典型原因**：`@ViewBuilder` 里分支的类型不一致，或者把 `some View` 当具体类型用。

```swift
// ❌
var body: some View {
    if condition { Text("a") } else { Image("icon") }   // 类型不同
}

// ✅ 用 @ViewBuilder 容器或 Group
var body: some View {
    Group {
        if condition { Text("a") } else { Image("icon") }
    }
}
```

**xfinder 里的例子**：`WorkspaceView.body`（WorkspaceView.swift:11-35）里有 `if model.showSidebar { SidebarView() }`，SwiftUI 的 `ViewBuilder` 自动把它包成 `_ConditionalContent`，所以能编译。

### `'xxx' is inaccessible due to 'private' protection level`

**典型原因**：跨文件访问了 `private` 成员。

```swift
// FileService.swift
fileprivate enum LegacyStore { }   // 只有本文件可见

// WorkspaceModel.swift
LegacyStore.list(...)               // ❌ 编译错误
```

**解决**：改成 `internal`（不写修饰符就是 internal，同 module 可见）。xfinder 里的 `FileService` 就是 `internal` —— 模型层和视图层都要调用它，如果标了 `private` 或 `fileprivate` 就编译不过。

### `Type 'X' does not conform to protocol 'Identifiable'`

**典型原因**：用 `ForEach` 时元素类型缺少 `id`。

```swift
// ✅ 方案 A：让类型遵循 Identifiable
struct FileEntry: Identifiable { let id: URL }

// ✅ 方案 B：显式指定 id
ForEach(items, id: \.name) { item in }
```

### `Concurrent execution of 'xxx' risks causing data races`

**典型原因**：Swift 6 严格并发检查（或 Swift 5.9 的部分检查）发现可能被并发访问。

```swift
// ✅ 方案 A：标记为 Sendable
struct Payload: Sendable { let id: Int }

// ✅ 方案 B：标记为 @MainActor
@MainActor
final class ViewModel { }

// ✅ 方案 C：用 @preconcurrency 桥接 ObjC 协议
final class PreviewView: NSView, @preconcurrency QLPreviewPanelDataSource { }
```

**xfinder 里的例子**：`PreviewPanelView`（WorkspaceView.swift:188）用了 `@preconcurrency`。

### `Cannot find 'xxx' in scope`（找不到方法）

**典型原因**：调用了 Objective-C API 的 Swift 名称，猜错了命名规则。

Objective-C → Swift 的命名转换：
- `+ (void)doThing:(id)a with:(id)b` → `doThing(_:with:)`
- `NSApp.orderFrontStandardAboutPanel(options:)` → `NSApp.orderFrontStandardAboutPanel(options:)`
- `fm.moveItem(at:to:)` → `fm.moveItem(at:to:)`

**对策**：在 Xcode 里输入 `NSApp.` 看自动补全，不要凭记忆猜。

---

## 运行时问题

### 崩溃：`Fatal error: Unexpectedly found nil`

**原因**：强制解包了 nil。

```swift
// ❌
let name = entry.targetPath!
```

**对策**：全部改成 `if let` / `guard let` / `??`。

**排查**：Xcode 崩溃报告里会给出出错的文件和行号。也可以开 `SWIFT_BACKTRACE=enable=yes` 环境变量拿完整调用栈。

### 崩溃：`EXC_BAD_ACCESS` / signal 11

**原因**：访问已释放的对象，或者悬垂指针。

**xfinder 里的真实案例**：`RealHierarchyClickTests`（macos/Tests/RealHierarchyClickTests.swift）在 `NSHostingView`/`NSWindow` 相关操作上崩溃，signal 11。根因是 AppKit 测试环境里 autorelease pool 在视图仍被引用时就释放了。

**对策**：
1. 确认 `@MainActor` 标注正确（AppKit 必须在主线程）。
2. 检查 `@StateObject` 是否被误用为 `@ObservedObject`（对象被反复创建销毁）。
3. 用 Instruments 的 Leaks 模板定位。
4. UI 测试考虑改用 XCUITest 而不是单元测试。

### 卡顿：主线程冻结

**原因**：在主线程做了重活。

**排查**：Xcode → Product → Profile → Time Profiler，看主线程的调用栈。

**xfinder 的解法**：500-item 阈值，超过就走 `Task.detached`（第 8 章）。

**对策**：
```swift
// ❌
let entries = try FileService.list(url)     // 主线程

// ✅
let entries = try await Task.detached {
    try FileService.list(url)
}.value
```

### 内存泄漏：内存持续增长

**常见原因 1：闭包循环引用**

```swift
// ❌ self → task → closure → self
readTask = Task.detached { self.doWork() }

// ✅
readTask = Task.detached { [weak self] in self?.doWork() }
```

**常见原因 2：监听器没移除**

```swift
// ❌
NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ... }

// ✅
let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ... }
defer { NSEvent.removeMonitor(monitor) }
```

**排查**：Instruments 的 Leaks 模板；或用 `deinit` 打印日志看对象是否被释放。

### 数据竞争：偶发的崩溃或脏数据

**症状**：时有时无，Release 模式下更容易复现。

**对策**：
1. 开 Thread Sanitizer：Scheme → Diagnostics → 勾选 Thread Sanitizer。
2. 用 actor 保护共享可变状态。
3. 用 `MainActor.run` / `await MainActor.run` 回到主线程更新 UI。

### 任务不取消：切换目录后旧任务还在跑

**症状**：用户快速切换目录，CPU 占用很高。

**原因**：长循环里没有检查取消。

**对策**：
```swift
for item in items {
    try Task.checkCancellation()   // 抛 CancellationError
    process(item)
}
```

**xfinder 里的做法**：`FileService.list` 每 256 项检查一次（FileService.swift:482）。

**注意**：`Task.detached` 里的闭包必须**显式**检查取消——取消不会自动传播到 detached task 内部。

### 状态不同步：UI 显示旧数据

**症状**：数据已经变了，界面还是旧的。

**原因**：
1. 在后台线程改了 `@Published` 属性（应该回主 actor）。
2. 手动调了 `objectWillChange.send()` 造成全树失效但顺序不对。
3. `loading = false` 早于数据写入，中间有空状态闪烁。

**对策**：
```swift
// ✅ 后台计算，主 actor 写回
let result = await Task.detached { heavyWork() }.value
self.data = result        // 已在主 actor
```

---

## macOS 特有问题

### 应用打不开：提示「已损坏，无法打开」

**原因**：ad-hoc 签名 + Gatekeeper。

**解决**：
1. 用户侧：在 Finder 里右键 → 「打开」→ 确认。
2. 开发者侧：用开发者 ID 证书签名 + 公证。

### 应用打不开：提示「无法验证开发者」

**原因**：同上加。

**解决**：同上。

### NSAppleScript 失败：无错误信息

**原因**：缺少 `NSAppleEventsUsageDescription`，或者 Apple Events 权限被拒绝。

**解决**：
1. 在 `Info.plist` 加 `NSAppleEventsUsageDescription`。
2. 检查「系统设置 → 隐私与安全性 → 自动化」里是否允许。

### 拖放不工作

**排查清单**：
1. `.onDrag` 的闭包返回了 `NSItemProvider` 吗？
2. `.onDrop(of:isTargeted:perform:)` 的 `of:` 类型和提供方一致吗？
3. 自定义 UTType 在 `Info.plist` 的 `UTExportedTypeDeclarations` 里声明了吗？（xfinder 声明了 4 个）
4. 拖放处理函数返回 `Bool` 表示是否接受了吗？

### Quick Look 预览不显示

**排查清单**：
1. `QLPreviewPanel` 需要 `NSView` 是 first responder（`acceptsFirstResponder` 返回 `true`）。
2. `beginPreviewPanelControl` 里设了 `dataSource` 和 `delegate` 吗？
3. `endPreviewPanelControl` 里清理了吗？（避免残留引用）

### 菜单项不显示

**原因**：`.commands { }` 注册在 `Scene` 上，但 `Commands` 结构体里的 `if let model` 守卫不成立。

**xfinder 里的例子**：`XFinderCommands` 用 `@FocusedObject private var model: WorkspaceModel?`，需要窗口通过 `.focusedSceneObject(model)` 注册（XFinderApp.swift:25）。

### 快捷键不生效

**排查**：
1. 快捷键和系统快捷键冲突（用不同的修饰符）。
2. 两个菜单项绑了同一个快捷键。
3. `.disabled(true)` 让它失效了。
4. 焦点不在应用内。

### UserDefaults 没保存

**排查**：
1. `UserDefaults.standard` 的 key 写对了吗？
2. 值类型是 `Codable` 吗？（需要 JSON 编解码）
3. `guard initialized else { return }` 把保存挡掉了吗？（xfinder 的 `save()` 有这个守卫，见 WorkspaceModel.swift:1090）

---

## 构建与打包问题

### `swift build` 报找不到某个 framework

```swift
// Package.swift 里需要显式链接
linkerSettings: [
    .linkedFramework("AppKit"),
    .linkedFramework("SwiftUI"),
    .linkedFramework("QuickLookUI"),
]
```

### `swift build` 成功但运行崩溃

**原因**：缺少运行时需要的资源文件（如 `.icns`、`.strings`）。

**对策**：SwiftPM 里用 `.copy("Resources/")` 声明资源，或在打包脚本里手动拷贝。

### `make-app.sh` 每次运行都产生 git diff

**原因**：脚本直接修改 tracked 的 `Info.plist`。

**对策**：改成只修改拷贝到 `Contents/Info.plist` 的副本：

```bash
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD_VERSION" "$APP/Contents/Info.plist"
```

### App Bundle 结构不对

标准结构：
```
xfinder.app/
└── Contents/
    ├── Info.plist
    ├── MacOS/
    │   └── xfinder        ← 可执行文件，名字要和 CFBundleExecutable 一致
    └── Resources/
        └── AppIcon.icns
```

---

## 性能问题排查

| 现象 | 优先怀疑 | 工具 |
|---|---|---|
| 滚动卡顿 | 列表行太复杂 / 用了非懒容器 | Time Profiler |
| 打开大目录卡 | 主线程做了 IO | Time Profiler |
| 切换开关卡 | 全树失效 | SwiftUI instrument / 自定义 `objectWillChange` 计数 |
| 内存持续涨 | 循环引用 / 监听器未移除 | Leaks |
| 保存卡顿 | 每帧 JSON 编码 | Time Profiler，看 `JSONEncoder.encode` |
| 电量高 | 任务没取消 | Instruments 的 CPU Usage，看后台线程 |

**xfinder 的 `save()` 风暴**：拖动列宽时每帧 JSON 编码整个布局（WorkspaceModel.swift:51-55 → 1089-1113）。用 Time Profiler 能直接看到 `JSONEncoder.encode` 占据大量 CPU。

---

## 调试技巧

```swift
// 打印带文件名和行号
print("(\(fileID)): \(line) \(function) — \(message)")

// 打印对象的类型和内存地址
dump(object)

// 打印一个类型的完整布局
MemoryLayout<FileEntry>.size
MemoryLayout<FileEntry>.stride

// 断点条件
// Xcode → 右键断点 → Edit Breakpoint → Condition
```

```bash
# 看崩溃时的完整调用栈
SWIFT_BACKTRACE=enable=yes swift run

# 性能分析
swift run --profile-release
```

**最有用的三个技巧**：
1. **断点里的 `po` / `p`**：在 LLDB 控制台用 `po object` 打印对象。
2. **View Body 调试器**（Xcode 15+）：SwiftUI 视图树上的眼睛图标，直接看属性状态。
3. **`print` 的时间戳**：用 `Date()` 打印时间戳，测出真实的耗时分布。

---

## 什么时候该停下来问人

如果一个 bug 满足以下任意一条，停下来重新想，而不是继续调：

- **改了三处还是不对**：说明你对问题的假设错了，不是实现细节错了。
- **需要加 `sleep` 才能复现**：这是竞态，`sleep` 只是掩盖了它。
- **修复引入了新问题**：通常说明根因找错了。
- **代码里出现了 `!` 或 `try!` 应急**：先标记 TODO，别让它留下。
