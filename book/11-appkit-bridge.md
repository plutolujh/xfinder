# 第 11 章 AppKit 桥接：命令式与声明式的边界

xfinder 的界面大部分是 SwiftUI 声明式的，但 macOS 文件管理器离不开 AppKit 的命令式能力：菜单栏、工具栏自定义、全局键盘监听、剪贴板、AppleScript、Quick Look 预览面板。这些在 SwiftUI 里要么没有直接对应物，要么封装得不够灵活。

xfinder 的解法是**两种范式并存**：SwiftUI 负责声明式界面描述，AppKit 负责没有 SwiftUI 对应物的系统交互。两者通过 `NSViewRepresentable`、环境对象和通知中心进行桥接。

## 本章目标

读完这一章，你应该能够：

- 解释 SwiftUI 与 AppKit 的范式差异：声明式描述“什么” vs 命令式做“做什么”
- 理解 `NSViewRepresentable` 的作用：把 AppKit 视图嵌入 SwiftUI
- 读懂 xfinder 的 `PreviewPanelView`（Quick Look）和 `QuickLookPreviewHost` 是如何桥接 AppKit 的
- 理解 `NSEvent.addLocalMonitorForEvents` 全局键盘监听的用法与限制
- 理解 `NSAppleScript` 如何驱动 Terminal 打开目录
- 理解 `NSPasteboard` 剪贴板操作在 xfinder 里的角色
- 识别命令式 AppKit 代码不应该出现在 `body` 里的原则

## 前置知识

第 9 章：SwiftUI `View` 协议、`body` 为配方、`@State`/`@ObservedObject`/`@EnvironmentObject`；第 10 章：`ObservableObject`、`@Published`。

---

## 11.1 声明式 vs 命令式：两种范式并存

SwiftUI 的核心心智模型是**声明式**：你描述“在什么状态下界面长什么样”，剩下的交给框架。xfinder 的上下文菜单就是典型的声明式写法：

```swift
// macos/Sources/XFinder/GalleryBrowserView.swift:138
.contextMenu {
    Button("打开") { model.open(entry, in: pane) }
    Button("复制路径") { model.copyPaths([entry.url]) }
    Button("快速查看") { model.preview([entry.url]) }
}
```

没有“创建菜单项”“添加到菜单”“设置目标动作”的命令式代码。你只声明菜单里有哪些按钮，点击后调用什么。

与此同时，xfinder 的窗口顶部工具栏自定义用的是**命令式 AppKit**：

```swift
// macos/Sources/XFinder/XFinderApp.swift:125-127
Button("自定工具栏…") {
    NSApp.keyWindow?.runToolbarCustomizationPalette(nil)
}
```

这是直接告诉 AppKit：“立刻打开工具栏自定义面板。”找到窗口，找到工具栏，调用一个方法让它做某事。

两种范式在同一个窗口里共存。最佳实践是：优先用 SwiftUI 的声明式描述，只有在需要调用没有 SwiftUI 对应物的 AppKit API 时，才退回命令式。**不要把命令式思维带进 `body` 里**——不要在 `body` 中去“查找视图并修改属性”，那会和 SwiftUI 的重新求值机制打架。

---

## 11.2 NSViewRepresentable：把 AppKit 视图嵌入 SwiftUI

`NSViewRepresentable` 是 SwiftUI 提供的桥接协议，让你把一个 AppKit `NSView`（或它的子类）包装成 SwiftUI `View`，嵌入到 SwiftUI 的层级里。

xfinder 用它来嵌入 Quick Look 预览面板。`PreviewPanelView` 是一个 `NSView` 子类，遵循 `QLPreviewPanelDataSource` 和 `QLPreviewPanelDelegate`：

```swift
// macos/Sources/XFinder/AppKitBridges.swift:51-57
@MainActor
final class PreviewPanelView: NSView, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var items: [URL] = []
    var presentedItem: URL?
    var onClose: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
    // ...
}
```

`@preconcurrency` 是 Swift 5.9 的特性，告诉编译器这个类遵循的协议在并发上下文中不需要额外的 actor 隔离检查。这是因为 `QLPreviewPanelDataSource` / `QLPreviewPanelDelegate` 是 Objective-C 协议，Swift 的并发检查器无法推断它们的隔离性，`@preconcurrency` 关闭了这种检查。

`PreviewPanelView` 本身是 `@MainActor` 的，因为它直接操作 AppKit 视图（AppKit 大部分 API 都要求在主线程调用）。

### `@preconcurrency` 的使用场景

当你桥接一个 Objective-C 框架（如 Quick Look、AppKit、Combine）的协议，而编译器因为无法推断协议的 actor 隔离性而报错时，可以在协议遵循声明前加 `@preconcurrency`。这告诉编译器：“我知道自己在做什么，不要对这个遵循做并发检查。”

> **最佳实践**
>
> - 只在桥接 Objective-C API 时才用 `@preconcurrency`，不要在纯 Swift 代码里滥用。
> - `NSViewRepresentable` 包装的视图通常应该是 `@MainActor` 的，因为 AppKit 要求主线程访问。

---

## 11.3 Quick Look：QLPreviewPanel 嵌入

xfinder 的 Quick Look 预览是通过 `QuickLookPreviewHost` 实现的，它是一个 SwiftUI 视图，内部持有 `PreviewPanelView`（AppKit `NSView` 子类）并通过 `NSViewRepresentable` 嵌入。

`WorkspaceView` 给整个窗口加了一个零尺寸的 Quick Look 预览宿主（WorkspaceView.swift:50-55）：

```swift
.background(Color(nsColor: .windowBackgroundColor))
.background {
    QuickLookPreviewHost(item: $model.previewItem, items: model.previewURLs)
        .frame(width: 0, height: 0)
}
```

第一个 `.background` 把窗口背景涂成标准窗口色；第二个 `.background` 把一个零尺寸的 Quick Look 预览宿主叠在上面。如果调换顺序，预览宿主可能被第一层背景覆盖或布局出错。

Quick Look 的工作流：
1. 用户选中文件，按空格键。
2. `model.previewItem` 被设置为选中的文件 URL。
3. `QuickLookPreviewHost` 响应变化，显示 `QLPreviewPanel`。
4. 用户关闭预览，`model.previewItem` 被清空。

这是一个很好的「SwiftUI 驱动 AppKit」范例：SwiftUI 负责状态（`previewItem` 是什么），AppKit 负责实际的预览面板渲染。

---

## 11.4 全局键盘监听：NSEvent.addLocalMonitorForEvents

xfinder 需要在应用范围内监听键盘事件，即使焦点不在某个特定视图上。这用 `NSEvent.addLocalMonitorForEvents` 实现：

```swift
// macos/Sources/XFinder/PathBar.swift:128, 1478（示例位置）
let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
    // 处理按键
    return event
}
```

这个 API 返回一个监听器对象，需要在视图销毁时移除，否则会泄漏。SwiftUI 里通常在 `.onDisappear` 或 `.task` 的清理闭包里移除。

全局键盘监听的适用场景：
- 全局快捷键（如空格键预览、Command 增强操作）。
- 某些需要拦截按键再分发给子视图的场景。

局限性：
- 只能监听**应用内**的事件，不能监听系统全局热键（那需要 `NSEvent.addGlobalMonitorForEvents`，且需要辅助功能权限）。
- 监听器生命周期需要手动管理，容易泄漏。

---

## 11.5 AppleScript：驱动 Terminal 打开目录

xfinder 有“在 Terminal 里打开当前目录”的功能，通过 `NSAppleScript` 发送 AppleScript 给 Terminal.app：

```swift
// macos/Sources/XFinder/WorkspaceModel+Interactions.swift:205-221
func openTerminal(at url: URL) {
    let quoted = "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    let cmd = "cd " + quoted
    let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
    let source = "tell application \"Terminal\" to do script \"\(escaped)\""
    var error: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&error)
    if error != nil {
        cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        show("已复制 cd 命令")
    }
}
```

这里有几个值得注意的点：

1. **路径转义**：`url.path` 里的单引号、反斜杠、双引号都需要转义，否则 AppleScript 字符串会破裂。这是一个容易出 bug 的地方（见章 2 的 `pathInput` `#`/`?` 问题）。
2. **可选构造**：`NSAppleScript(source:)` 返回 `NSAppleScript?`，构造可能失败（比如脚本语法错误），所以用 `?.` 可选链。
3. **降级方案**：如果 AppleScript 执行失败（比如用户没装 Terminal，或权限不足），xfinder 把 `cd` 命令复制到剪贴板，并提示用户。这是一种优雅的降级，而不是静默失败。
4. **`error` 是 `NSDictionary?`**：`executeAndReturnError(&error)` 用 `inout` 可选指针模式，这是 Objective-C 风格的 API，在 Swift 里用 `var error: NSDictionary?` 然后传 `&error`。

> **最佳实践**
>
> - `NSAppleScript` 是 Objective-C 风格 API，返回可选，错误通过 `inout` 参数传回。用 `?.` 可选链处理构造失败，用 `if error != nil` 处理执行失败。
> - 路径传入 AppleScript 前务必转义，防止注入或语法错误。

---

## 11.6 剪贴板：NSPasteboard

xfinder 用 `NSPasteboard.general` 做两件事：

1. **复制路径**：把选中文件的路径复制到剪贴板（Package.swift:23 附近）。
2. **剪贴/粘贴**：`cut` 操作时把文件 URL 写入剪贴板，`paste` 时读取（WorkspaceModel.swift:1644-1645）。

```swift
// 复制路径示例
NSPasteboard.general.clearContents()
NSPasteboard.general.setString(cmd, forType: .string)
```

剪贴板操作是命令式的：清空、写入、读取、检查 `changeCount`。xfinder 用 `clipboardChange`（WorkspaceModel.swift:834）记录剪贴板变更计数，用来判断剪贴板内容是否被其他应用修改过，从而决定是否丢弃过时的 cut 状态。

---

## 11.7 关于窗口、菜单、工具栏

- **窗口**：`XFinderApp` 是 `@main` 入口，用 `WindowGroup` 创建窗口（XFinderApp.swift:7-14）。`WorkspaceWindow` 用 `@StateObject` 创建 `WorkspaceModel`，通过 `.environmentObject(model)` 注入给 `WorkspaceView`（XFinderApp.swift:5-30）。
- **菜单**：`XFinderCommands` 定义菜单栏，通过 `.commands { XFinderCommands() }` 注册（XFinderApp.swift:12）。`CommandMenu` 用来创建“显示”“前往”这样的自定义菜单（XFinderApp.swift:117、102）。菜单项里用 `Button` 声明动作，和 SwiftUI 其他地方一致。
- **工具栏**：`WindowToolbar` 是 SwiftUI 视图，但里面调用 `NSApp.keyWindow?.runToolbarCustomizationPalette(nil)` 这样的命令式 AppKit API（XFinderApp.swift:125-127）。
- **About 面板**：`showAboutPanel()` 用 `NSApp.orderFrontStandardAboutPanel(options:)` 显示标准关于面板（XFinderApp.swift:223-262），这是纯 AppKit，没有 SwiftUI 对应物。
- **更新检查**：`checkForUpdates()` 用 `NSAlert` 显示更新提示（XFinderApp.swift:264-289），也是纯 AppKit。

---

## 11.8 命令式代码不应该出现在 body 里

xfinder 里的命令式 AppKit 代码都出现在：
- `Button` 的 action 闭包里（点击后执行命令式操作）。
- `NSViewRepresentable` 包装的 AppKit 视图类里。
- `XFinderApp` 的方法里（`showAboutPanel`、`checkForUpdates`）。

它们**没有**出现在 `body` 的计算过程中。这是关键原则：`body` 应该是纯粹的声明式配方，不应该包含“查找视图并修改属性”的命令式代码。

反面教材：如果你在 `body` 里写 `NSApp.keyWindow?.makeKeyAndOrderFront(nil)`，每次 `body` 重新求值都会调用一次，副作用不可控，而且和 SwiftUI 的响应式模型冲突。

---

## 小结

- SwiftUI 负责声明式界面描述，AppKit 负责没有 SwiftUI 对应物的系统交互，两者并存。
- `NSViewRepresentable` 把 AppKit `NSView` 包装成 SwiftUI `View`，xfinder 用它嵌入 Quick Look 预览。
- `PreviewPanelView` 是 `@MainActor` 的 `NSView` 子类，遵循 `QLPreviewPanelDataSource` / `QLPreviewPanelDelegate`，用 `@preconcurrency` 关闭 Objective-C 协议的并发检查。
- `NSEvent.addLocalMonitorForEvents` 监听应用内键盘事件，适合全局快捷键，但生命周期需手动管理。
- `NSAppleScript` 驱动 Terminal 打开目录，是 Objective-C 风格 API，返回可选，错误通过 `inout` 参数传回，路径需转义。
- `NSPasteboard.general` 做剪贴板读写，`clipboardChange` 用于检测剪贴板是否被其他应用修改。
- 命令式 AppKit 代码不应该出现在 `body` 里，应该放在 `Button` action、`NSViewRepresentable` 类或 `XFinderApp` 方法中。

## 练习

1. **识别桥接点**：在 `macos/Sources/XFinder/WorkspaceView.swift` 里找出所有 `NSViewRepresentable` 或 `UIViewControllerRepresentable` 的使用，列出每一个桥接了哪个 AppKit 类。

2. **分析 `@preconcurrency`**：在 `AppKitBridges.swift:51-57` 的 `PreviewPanelView` 里，去掉 `@preconcurrency`，编译会报什么错？解释为什么需要这个属性。

3. **AppleScript 转义实验**：在 `openTerminal(at:)` 里，把路径里的单引号转义逻辑注释掉，然后传入一个包含单引号的路径（如 `/Users/example/Documents/O'Brien/file.txt`），观察 AppleScript 是否执行失败。

4. **命令式 vs 声明式**：把 `XFinderApp.swift:125-127` 的“自定工具栏”按钮，尝试用纯 SwiftUI 方式重写（不调用 `NSApp.keyWindow`）。说明为什么这很难或不可能——哪些 AppKit 能力 SwiftUI 暂时没有对应物。

5. **跑现有测试**：执行 `cd macos && swift test --skip RealHierarchyClickTests`，确认 24 个测试通过。

---

**下一章** → [第 12 章 菜单、工具栏与快捷键](12-menus-toolbar.md)

AppKit 桥接解决了“SwiftUI 做不到什么”的问题；第 12 章则专门讲 xfinder 的菜单栏、工具栏、键盘快捷键是如何设计的，以及这些交互细节如何影响用户体验。
