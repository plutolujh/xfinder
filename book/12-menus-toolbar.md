# 第 12 章 菜单、工具栏与快捷键

一个文件管理器的效率，很大程度上取决于键盘能操作多少、鼠标要点多少下。xfinder 的交互设计围绕“快捷优先”：菜单栏、CommandMenu、工具栏、全局快捷键，共同构成一套以键盘为主的操作体系。

本章讲 xfinder 的菜单、工具栏、快捷键是如何设计的，以及 SwiftUI 的 `CommandMenu`、`CommandGroup`、`keyboardShortcut` 是怎么和 AppKit 的 `NSToolbar` 协同工作的。

## 本章目标

读完这一章，你应该能够：

- 解释 `XFinderCommands` 如何通过 `.commands { }` 注册到菜单栏
- 区分 `CommandMenu`（自定义菜单）和 `CommandGroup`（插入系统菜单）的用法
- 理解 `keyboardShortcut` 如何给菜单项绑定快捷键
- 读懂 `WindowToolbar` 工具栏按钮及其与 `model.showToolbar` 的联动
- 理解 `focusedSceneObject` 如何让菜单命令访问当前窗口的 `WorkspaceModel`
- 识别快捷键冲突和禁用状态（`.disabled`）的设计

## 前置知识

第 9 章：SwiftUI `View` 协议、`body` 为配方、`.sheet`、`.task`；第 11 章：AppKit 桥接、`NSApp.keyWindow`、`NSAlert`。

---

## 12.1 菜单架构：XFinderCommands

xfinder 的菜单栏由 `XFinderCommands` 定义，是一个 `Commands` 结构体，通过 `.commands { XFinderCommands() }` 注册到 `WindowGroup`（XFinderApp.swift:7-14）：

```swift
// macos/Sources/XFinder/XFinderApp.swift:7-14
@main
@MainActor
struct XFinderApp: App {
    var body: some Scene {
        WindowGroup {
            WorkspaceWindow()
                .frame(minWidth: 660, minHeight: 460)
        }
        .commands { XFinderCommands() }
        .defaultSize(width: 1180, height: 720)
    }
}
```

`Commands` 是 SwiftUI 提供的协议，遵循它的类型可以定义应用级菜单。`.commands { }` 修饰符把菜单注册到场景（Scene）级别，所有窗口共享同一套菜单。

### 为什么用 `@FocusedObject` 获取模型

```swift
// macos/Sources/XFinder/XFinderApp.swift:17-36
@MainActor
struct XFinderCommands: Commands {
    @FocusedObject private var model: WorkspaceModel?
    // ...
}
```

`@FocusedObject` 是 SwiftUI 提供的属性包装器，它获取当前**有焦点的场景**里通过 `.focusedSceneObject(model)` 注入的对象（XFinderApp.swift:26）。这样菜单命令可以访问当前用户正在操作的那个窗口的 `WorkspaceModel`，而不是某个固定的实例。

如果有多个窗口，每个窗口有自己的 `WorkspaceModel`，`@FocusedObject` 确保菜单命令作用于正确的窗口。

---

## 12.2 CommandMenu：自定义菜单

`CommandMenu` 用来创建自定义菜单，如“显示”“前往”这样的顶级菜单项。xfinder 定义了两个主要的 `CommandMenu`：

### “显示”菜单（XFinderApp.swift:117-161）

```swift
CommandMenu("显示") {
    if let model {
        Button("作为图标") { model.current.view = "icon" }.keyboardShortcut("1")
        Button("作为列表") { model.current.view = "list" }.keyboardShortcut("2")
        Button("显示视图选项") { model.showViewOptions = true }.keyboardShortcut("j")
        Divider()
        Button("自定工具栏…") {
            NSApp.keyWindow?.runToolbarCustomizationPalette(nil)
        }
        Button(model.showToolbar ? "隐藏工具栏" : "显示工具栏") { model.showToolbar.toggle(); model.save() }
            .keyboardShortcut("t", modifiers: [.command, .option])
        Button(model.showSidebar ? "隐藏边栏" : "显示边栏") { model.showSidebar.toggle(); model.save() }
            .keyboardShortcut("s", modifiers: [.command, .option])
        Button(model.showPathBar ? "隐藏路径栏" : "显示路径栏") { model.showPathBar.toggle(); model.save() }
            .keyboardShortcut("p", modifiers: [.command, .option])
        Button(model.showStatus ? "隐藏状态栏" : "显示状态栏") { model.showStatus.toggle(); model.save() }
        Button(model.showInspector ? "隐藏检查器" : "显示检查器") { model.showInspector.toggle(); model.save() }
        Button(model.current.showHidden ? "隐藏隐藏文件" : "显示隐藏文件") { model.current.showHidden.toggle() }
            .keyboardShortcut(".", modifiers: [.command, .shift])
        Divider()
        Button("交换目录栏") { model.swap() }.disabled(model.paneCount < 2)
        Button("把另一栏同步到此栏路径") { model.syncOther() }.disabled(model.paneCount < 2)
        Button("比较目录") { model.compareOther() }.disabled(model.paneCount < 2)
        Button("刷新目录") { model.reloadAll() }.keyboardShortcut("r")
    }
}
```

关键设计点：

1. **`if let model` 守卫**：菜单命令只有在有焦点窗口且 `model` 可用时才显示。没有窗口时，菜单项不点亮。
2. **`.keyboardShortcut`**：给菜单项绑定快捷键。如 `"1"` 切图标视图，`"2"` 切列表视图，`"j"` 打开视图选项，`"r"` 刷新目录。
3. **修饰符组合**：`.keyboardShortcut("t", modifiers: [.command, .option])` 表示 ⌘⌥T。SwiftUI 支持 `.command`、`.option`、`.control`、`.shift` 组合。
4. **`.disabled` 条件**：如 `.disabled(model.paneCount < 2)`，只有一个目录栏时“交换目录栏”不可点。这是声明式地控制菜单项可用性，比命令式地在点击后判断更好。
5. **状态绑定标题**：`Button(model.showToolbar ? "隐藏工具栏" : "显示工具栏")`，菜单标题随状态动态变化，用户一眼知道当前是显示还是隐藏。

### “前往”菜单（XFinderApp.swift:162-186）

```swift
CommandMenu("前往") {
    if let model {
        Button("编辑路径") { model.editPath() }.keyboardShortcut("l")
        Button("前往文件夹") { model.editPath() }.keyboardShortcut("g", modifiers: [.command, .shift])
        Button("上一级") { model.current.goUp() }.keyboardShortcut(.upArrow)
        Button("后退") { model.current.back() }.keyboardShortcut("[")
        Button("前进") { model.current.forward() }.keyboardShortcut("]")
        Button("前往链接目标") { model.followTarget() }.keyboardShortcut(.rightArrow)
        Divider()
        Button("电脑") { model.openPlace(URL(fileURLWithPath: "/")) }
        ForEach(model.favorites) { place in
            Button(place.name) { model.openPlace(place.url) }
        }
    }
}
```

这里用 `ForEach` 动态生成收藏夹菜单项，每个收藏都是一个 `Button`，点击打开对应位置。这是 SwiftUI 声明式菜单的优势：数据变化，菜单自动更新。

`.keyboardShortcut(.upArrow)` 等使用 SwiftUI 预定义的按键常量，而 `.keyboardShortcut("[")` 使用字符。

---

## 12.3 CommandGroup：插入系统菜单

`CommandGroup` 用于把自定义项插入到系统标准菜单的指定位置，而不是创建新顶级菜单。

xfinder 用它在“窗口排列”菜单组后插入“添加/关闭目录栏”（XFinderApp.swift:187-197）：

```swift
CommandGroup(after: .windowArrangement) {
    if let model {
        Divider()
        Button("添加目录栏") { model.addPane() }.keyboardShortcut("=", modifiers: [.command, .option])
        Button("关闭当前目录栏") { model.closePane() }
            .keyboardShortcut("-", modifiers: [.command, .option])
            .disabled(model.paneCount <= 1)
        Button("聚焦左侧目录栏") { model.focus(model.active - 1) }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .control])
            .disabled(model.active == 0)
        Button("聚焦右侧目录栏") { model.focus(model.active + 1) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .control])
            .disabled(model.active >= model.paneCount - 1)
    }
}
```

`.windowArrangement` 是系统预定义的菜单组，表示“窗口排列”。`CommandGroup(after: .windowArrangement)` 把 xfinder 的自定义项插入到这个组之后。

还有“帮助”菜单组后的“xfinder 快捷键”（XFinderApp.swift:215-220）：

```swift
CommandGroup(after: .help) {
    Button("xfinder 快捷键") {
        NotificationCenter.default.post(name: .xfinderAbout, object: model)
    }
    .disabled(model == nil)
}
```

点击后通过通知中心发送 `.xfinderAbout` 通知，让当前窗口显示关于面板（见第 11 章的 `showAboutPanel`）。

### CommandMenu vs CommandGroup

| | 用途 | 示例 |
|---|---|---|
| `CommandMenu("名称")` | 创建新顶级菜单 | “显示”“前往” |
| `CommandGroup(after:)` | 插入到系统菜单组 | `.windowArrangement` 后、“帮助”后 |

> **最佳实践**
>
> - 创建全新顶级菜单用 `CommandMenu`；在现有系统菜单旁边加几个项用 `CommandGroup`。
> - 菜单项的可用性用 `.disabled` 声明式控制，不要在 `Button` action 里再判断一次。
> - 菜单标题随状态变化（如“隐藏工具栏”/“显示工具栏”），提升可发现性。

---

## 12.4 工具栏：WindowToolbar

xfinder 的窗口顶部工具栏是 SwiftUI 视图 `WindowToolbar`，但里面调用命令式 AppKit API 做工具栏自定义。

工具栏按钮包括（XFinderApp.swift:198-202 等）：

- “聚焦左侧目录栏” ⌃⌘←
- “聚焦右侧目录栏” ⌃⌘→
- “自定工具栏…” → `NSApp.keyWindow?.runToolbarCustomizationPalette(nil)`

`runToolbarCustomizationPalette(nil)` 是 AppKit 命令式 API，打开 macOS 标准的工具栏自定义面板，让用户拖拽添加/移除工具栏按钮。SwiftUI 暂时没有等价的声明式 API，所以这里退回 AppKit。

工具栏的显示/隐藏由 `model.showToolbar` 控制，菜单里的“显示/隐藏工具栏”按钮会切换这个状态并保存（`.keyboardShortcut("t", modifiers: [.command, .option])`）。

---

## 12.5 快捷键设计原则

xfinder 的快捷键遵循以下原则：

1. **常用操作有单键快捷键**：`1`（图标）、`2`（列表）、`r`（刷新）、`.` ⌘⇧（显示隐藏文件）。
2. **修饰符组合避免与系统冲突**：⌘⌥T（工具栏）、⌘⌥S（边栏）、⌘⌥P（路径栏）都用了 ⌘⌥，减少与系统 ⌘ 快捷键的冲突。
3. **方向键配合修饰符**：⌃⌘←/→ 聚焦左右目录栏，⌃⇧（不，这是 . 显示隐藏文件）。
4. **禁用状态声明式**：只有一个栏时“交换目录栏”禁用；⌘⌥- 只在多栏时可用。

### 快捷键冲突检查

xfinder 没有显式的快捷键冲突检测机制，依赖开发者手动避免。如果两个菜单项绑定了相同的快捷键，系统会优先响应其中一个，另一个可能失效。添加新快捷键时，应该先检查现有快捷键列表，避免重复。

现有快捷键清单（从 `XFinderCommands` 提取）：

| 快捷键 | 功能 | 位置 |
|---|---|---|
| `1` | 作为图标 | 显示菜单 |
| `2` | 作为列表 | 显示菜单 |
| `j` | 显示视图选项 | 显示菜单 |
| `r` | 刷新目录 | 显示菜单 |
| `.` ⌘⇧ | 显示/隐藏隐藏文件 | 显示菜单 |
| `t` ⌘⌥ | 显示/隐藏工具栏 | 显示菜单 |
| `s` ⌘⌥ | 显示/隐藏边栏 | 显示菜单 |
| `p` ⌘⌥ | 显示/隐藏路径栏 | 显示菜单 |
| `=` ⌘⌥ | 添加目录栏 | 窗口排列后 |
| `-` ⌘⌥ | 关闭当前目录栏 | 窗口排列后 |
| `⌃⌘←` | 聚焦左侧目录栏 | 窗口排列后 |
| `⌃⌘→` | 聚焦右侧目录栏 | 窗口排列后 |
| `l` | 编辑路径 | 前往菜单 |
| `g` ⌘⇧ | 前往文件夹 | 前往菜单 |
| `.upArrow` | 上一级 | 前往菜单 |
| `[` | 后退 | 前往菜单 |
| `]` | 前进 | 前往菜单 |
| `.rightArrow` | 前往链接目标 | 前往菜单 |

---

## 12.6 focusedSceneObject：多窗口时的模型访问

`@FocusedObject` 配合 `.focusedSceneObject(model)` 是多窗口应用访问当前窗口模型的标准模式：

```swift
// XFinderApp.swift:5-30
@MainActor
private struct WorkspaceWindow: View {
    @StateObject private var model = WorkspaceModel()
    @SceneStorage("xfinder.window.layout") private var savedLayout: Data?

    var body: some View {
        WorkspaceView()
            .environmentObject(model)
            .focusedSceneObject(model)
            .onAppear { model.start(restoring: savedLayout) }
            .onChange(of: model.layoutData) { savedLayout = $0 }
    }
}
```

`.focusedSceneObject(model)` 把当前窗口的 `WorkspaceModel` 注册为“聚焦对象”。当用户点击某个窗口，该窗口的 `model` 成为焦点，`XFinderCommands` 里的 `@FocusedObject private var model: WorkspaceModel?` 就会指向这个窗口的模型。

这样菜单命令（如“刷新目录”）作用于用户当前正在操作的窗口，而不是固定的某一个窗口。

---

## 小结

- `XFinderCommands` 遵循 `Commands` 协议，通过 `.commands { XFinderCommands() }` 注册菜单栏。
- `CommandMenu("名称")` 创建新顶级菜单（如“显示”“前往”）。
- `CommandGroup(after:)` 插入到系统菜单组（如 `.windowArrangement` 后、“帮助”后）。
- `.keyboardShortcut` 给菜单项绑定快捷键，支持修饰符组合（`.command`、`.option`、`.control`、`.shift`）。
- `.disabled` 声明式控制菜单项可用性，如 `.disabled(model.paneCount < 2)`。
- `@FocusedObject` 获取当前聚焦窗口的 `WorkspaceModel`，配合 `.focusedSceneObject(model)` 实现多窗口正确的模型访问。
- 工具栏自定义用 `NSApp.keyWindow?.runToolbarCustomizationPalette(nil)`，这是命令式 AppKit，SwiftUI 暂无等价 API。
- 菜单标题可随状态动态变化（如“隐藏工具栏”/“显示工具栏”）。

## 练习

1. **梳理快捷键**：在 `macos/Sources/XFinder/XFinderApp.swift` 里列出所有 `.keyboardShortcut` 调用，按功能分组，检查是否有重复的快捷键。

2. **添加新菜单项**：在“显示”菜单里添加一个“按名称排序”的按钮，绑定快捷键 `.keyboardShortcut("n", modifiers: [.command, .shift])`，点击后把 `model.current.sortKey` 设为 `"name"`。验证菜单项出现且快捷键可用。

3. **禁用状态实验**：把“交换目录栏”按钮的 `.disabled(model.paneCount < 2)` 注释掉，只保留一个目录栏时点击该按钮，观察会发生什么（应该是 `model.swap()` 在单栏下的安全处理，或可能崩溃）。还原后确认 `.disabled` 正确工作。

4. **CommandGroup 位置实验**：把 `CommandGroup(after: .windowArrangement)` 改成 `CommandGroup(after: .help)`，观察“添加目录栏”等按钮出现在哪个系统菜单组后面。还原。

5. **跑现有测试**：执行 `cd macos && swift test --skip RealHierarchyClickTests`，确认 24 个测试通过。

---

**下一章** → [第 13 章 文件系统操作：读取、传输、重命名、废弃](13-filesystem.md)

菜单和快捷键是用户的入口；第 13 章讲入口背后真正干活的文件系统操作：目录读取、文件传输（5 种冲突策略）、重命名、废弃，以及 `FileService` 如何把这些操作封装成可测试的静态函数。
