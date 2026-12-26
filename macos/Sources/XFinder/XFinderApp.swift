import AppKit
import SwiftUI

@main
@MainActor
struct XFinderApp: App {
    @NSApplicationDelegateAdaptor(XFinderAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: "workspace") {
            WorkspaceWindow()
                .frame(minWidth: 660, minHeight: 460)
        }
        .commands { XFinderCommands() }
        .defaultSize(width: 1180, height: 720)

        Settings {
            SettingsView()
        }
    }
}

@MainActor
final class XFinderAppDelegate: NSObject, NSApplicationDelegate {
    static var openWorkspaceWindow: (() -> Void)?
    private static let workspaceWindows = NSHashTable<NSWindow>.weakObjects()
    private static var pendingReopenRestore = false

    static func registerWorkspaceWindow(_ window: NSWindow) {
        workspaceWindows.add(window)
    }

    static var activeWorkspaceWindows: [NSWindow] {
        workspaceWindows.allObjects.filter { $0.isVisible || $0.isMiniaturized }
    }

    static func consumePendingReopenRestore() -> Bool {
        defer { pendingReopenRestore = false }
        return pendingReopenRestore
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        AppPreferences.shared.applyAppearance()
        _ = ClipboardHistoryStore.shared
        NSApp.activate(ignoringOtherApps: true)
        if AppPreferences.shared.autoCheckUpdates {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await UpdateManager.shared.checkForUpdates(silent: true)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        sender.unhide(nil)
        sender.activate(ignoringOtherApps: true)

        let live = Self.activeWorkspaceWindows
        if let window = live.first(where: { $0.isVisible }) ?? live.first {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            return false
        }

        // Only when literally zero workspace windows are visible or minimized:
        Self.pendingReopenRestore = true
        if let openWindow = Self.openWorkspaceWindow {
            openWindow()
            return false
        }
        return true
    }
}

@MainActor
private struct WorkspaceWindow: View {
    @StateObject private var model = WorkspaceModel()
    @ObservedObject private var localization = AppLocalization.shared
    @Environment(\.openWindow) private var openWindow
    @SceneStorage("xfinder.window.layout") private var savedLayout: Data?

    var body: some View {
        WorkspaceView()
            .environmentObject(model)
            .focusedSceneObject(model)
            .id(localization.language)
            .onAppear {
                XFinderAppDelegate.openWorkspaceWindow = { openWindow(id: "workspace") }
                model.start(restoring: savedLayout)
            }
            .onChange(of: model.layoutData) { savedLayout = $0 }
    }
}

@MainActor
struct XFinderCommands: Commands {
    private static let fallbackVersion = "0.8.14"
    @FocusedObject private var model: WorkspaceModel?
    @ObservedObject private var localization = AppLocalization.shared
    @AppStorage(PreferredTerminalApp.defaultsKey) private var preferredTerminal = PreferredTerminalApp.terminal.rawValue

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("关于 xfinder")) { showAboutPanel() }
            Button(L("检查更新…")) {
                Task { await checkForUpdates() }
            }
            Divider()
            Menu(L("语言")) {
                Picker(L("语言"), selection: $localization.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.menuTitle).tag(lang)
                    }
                }
                .pickerStyle(.inline)
            }
            Menu(L("默认终端", "Default Terminal")) {
                Picker(L("默认终端", "Default Terminal"), selection: $preferredTerminal) {
                    ForEach(PreferredTerminalApp.allCases) { app in
                        Text(app.displayName).tag(app.rawValue)
                    }
                }
                .pickerStyle(.inline)
            }
        }
        CommandGroup(after: .newItem) {
            Button(L("新建标签页")) { model?.current.addTab() }
                .keyboardShortcut("t")
                .disabled(model == nil)
            Button(L("关闭标签页")) {
                if let pane = model?.current { pane.closeTab(pane.activeTabID) }
            }
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .disabled((model?.current.tabs.count ?? 0) <= 1)
            Button(L("重新打开关闭的标签页", "Reopen Closed Tab")) {
                model?.current.reopenLastClosedTab()
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(!(model?.current.canReopenClosedTab ?? false))
            Button(L("新建文件夹")) { model?.create(folder: true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button(L("新建文件")) { model?.create(folder: false) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(model == nil)
            Menu(L("从模板新建", "New From Template")) {
                ForEach(FileService.FileTemplate.allCases) { template in
                    Button(template.title) { model?.createFromTemplate(template) }
                }
            }
            .disabled(model == nil)
            Divider()
            Button(L("打开")) { model?.openSelected() }
                .keyboardShortcut("o")
                .disabled(model == nil)
            Button(L("复制副本")) { model?.duplicateSelection() }
                .keyboardShortcut("d")
                .disabled(model == nil)
            Button(L("制作替身")) { model?.makeSymlinkSelection() }
                .disabled(model == nil)
            Button(L("压缩为 ZIP")) { model?.compressSelection() }
                .disabled(model == nil)
            Button(L("加密压缩为 ZIP…", "Compress with Password…")) { model?.requestEncryptedCompressSelection() }
                .disabled(model == nil)
            Button(L("批量重命名…")) { model?.startBatchRename() }
                .disabled((model?.current.selection.count ?? 0) < 2)
            Button(L("复制路径")) { model?.copyPaths() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button(L("复制为 URL")) { model?.copyPaths(asURL: true) }
                .disabled(model == nil)
            Button(L("移到废纸篓")) { model?.trashSelection() }
                .keyboardShortcut(.delete)
                .disabled(model == nil)
            Button(L("在终端中打开")) {
                if let model { model.openTerminal(at: model.current.url) }
            }
            .keyboardShortcut("t", modifiers: [.command, .control])
            .disabled(model == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(model?.undoStack.undoTitle ?? L("撤销")) { model?.undoLastAction() }
                .keyboardShortcut("z")
                .disabled(!(model?.undoStack.canUndo ?? false))
            Button(model?.undoStack.redoTitle ?? L("重做")) { model?.redoLastAction() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(model?.undoStack.canRedo ?? false))
        }
        CommandGroup(after: .pasteboard) {
            Button(L("将项目移动到此处", "Move Item Here")) { model?.pasteMove() }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(model == nil)
            Divider()
            Button(L("复制到另一栏")) { model?.sendToOther(.copy) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                .disabled((model?.paneCount ?? 0) < 2)
            Button(L("移动到另一栏")) { model?.sendToOther(.move) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift, .option])
                .disabled((model?.paneCount ?? 0) < 2)
        }
        CommandGroup(before: .toolbar) {
            if let model {
                Picker(L("视图", "View Mode"), selection: Binding(
                    get: { model.current.view },
                    set: { model.current.view = $0 }
                )) {
                    Text(L("作为图标")).tag("icon").keyboardShortcut("1")
                    Text(L("作为列表")).tag("list").keyboardShortcut("2")
                    Text(L("作为分栏")).tag("column").keyboardShortcut("3")
                    Text(L("作为画廊")).tag("gallery").keyboardShortcut("4")
                }
                .pickerStyle(.inline)
                Button(L("显示视图选项")) { model.showViewOptions = true }.keyboardShortcut("j")
                Divider()
                Button(model.showToolbar ? L("隐藏工具栏") : L("显示工具栏")) { model.showToolbar.toggle(); model.save() }
                    .keyboardShortcut("t", modifiers: [.command, .option])
                Button(model.showSidebar ? L("隐藏边栏") : L("显示边栏")) { model.showSidebar.toggle(); model.save() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button(model.showPathBar ? L("隐藏路径栏") : L("显示路径栏")) { model.showPathBar.toggle(); model.save() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                Button(model.showStatus ? L("隐藏状态栏") : L("显示状态栏")) { model.showStatus.toggle(); model.save() }
                Button(model.showInspector ? L("隐藏检查器") : L("显示检查器")) { model.showInspector.toggle(); model.save() }
                    .keyboardShortcut("i")
                Button(model.showBottomDrawer ? L("隐藏底部抽屉", "Hide Bottom Drawer") : L("显示底部抽屉", "Show Bottom Drawer")) {
                    if !model.showBottomDrawer {
                        model.bottomDrawerModule = AppPreferences.shared.defaultBottomDrawerModule
                    }
                    model.showBottomDrawer.toggle()
                    model.save()
                }
                .keyboardShortcut("`", modifiers: [.control])
                Button(model.showDropStack ? L("隐藏暂存篮") : L("显示暂存篮")) { model.showDropStack.toggle(); model.save() }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                Button(L("显示活动日志…")) { model.showActivityLog = true }
                    .keyboardShortcut("a", modifiers: [.command, .option])
                Button(model.current.showHidden ? L("隐藏隐藏文件") : L("显示隐藏文件")) { model.current.showHidden.toggle() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                Divider()
                Button(L("克隆当前目录栏")) { model.cloneCurrentPane() }
                Button(L("交换目录栏")) { model.swap() }.disabled(model.paneCount < 2)
                Button(model.syncBrowsing ? L("关闭同步浏览") : L("开启同步浏览")) { model.toggleSyncBrowsing() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.paneCount < 2)
                Button(L("把另一栏同步到此栏路径")) { model.syncOther() }.disabled(model.paneCount < 2)
                Button(L("比较目录")) { model.compareOther() }.disabled(model.paneCount < 2)
                Button(model.splitOrientation == .vertical ? L("切换为上下分栏") : L("切换为左右分栏")) {
                    model.toggleSplitOrientation()
                }
                .disabled(model.paneCount < 2)
                Button(L("分析目录占用空间…")) { model.analyzeDiskUsage() }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                Button(L("查找重复文件…", "Find Duplicate Files…")) { model.findDuplicates() }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                Button(L("刷新目录")) { model.reloadAll() }.keyboardShortcut("r")
                Divider()
            }
        }
        CommandMenu(L("前往")) {
            if let model {
                Button(L("快速打开…")) { model.showQuickOpen = true }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button(L("编辑路径")) { model.editPath() }.keyboardShortcut("l")
                Button(L("前往文件夹")) { model.editPath() }.keyboardShortcut("g", modifiers: [.command, .shift])
                Button(L("上一级")) { model.current.goUp() }.keyboardShortcut(.upArrow)
                Button(L("后退")) { model.current.back() }.keyboardShortcut("[")
                Button(L("前进")) { model.current.forward() }.keyboardShortcut("]")
                Button(L("前往链接目标")) { model.followTarget() }.keyboardShortcut(.rightArrow)
                Divider()
                Button(L("电脑")) { model.openPlace(URL(fileURLWithPath: "/")) }
                Button(L("个人", "Home")) { model.openPlace(FileService.home) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button(L("桌面", "Desktop")) { model.openPlace(FileService.home.appendingPathComponent("Desktop")) }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button(L("应用程序", "Applications")) { model.openPlace(URL(fileURLWithPath: "/Applications")) }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Button(L("下载", "Downloads")) { model.openPlace(FileService.home.appendingPathComponent("Downloads")) }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Divider()
                ForEach(model.favorites) { place in
                    Button(L(place.name)) { model.openPlace(place.url) }
                }
            }
        }
        CommandGroup(after: .windowArrangement) {
            if let model {
                Button(L("切换下一个标签页")) { model.current.nextTab() }
                    .keyboardShortcut(.tab, modifiers: [.control])
                    .disabled(model.current.tabs.count <= 1)
                Divider()
                Button(L("添加目录栏")) { model.addPane() }.keyboardShortcut("=", modifiers: [.command, .option])
                Button(L("关闭当前目录栏")) { model.closePane() }
                    .keyboardShortcut("-", modifiers: [.command, .option])
                    .disabled(model.paneCount <= 1)
                Button(L("聚焦左侧目录栏")) { model.focus(model.active - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .control])
                    .disabled(model.active == 0)
                Button(L("聚焦右侧目录栏")) { model.focus(model.active + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .control])
                    .disabled(model.active >= model.paneCount - 1)
                Divider()
                Menu(L("工作区预设")) {
                    if !model.presetStore.presets.isEmpty {
                        ForEach(model.presetStore.presets) { preset in
                            Button(preset.name) { model.applyWorkspacePreset(preset) }
                        }
                        Divider()
                    }
                    Button(L("管理 / 保存工作区预设…")) { model.showWorkspacePresets = true }
                }
            }
        }
        CommandGroup(after: .help) {
            Button(L("xfinder 快捷键")) {
                NotificationCenter.default.post(name: .xfinderAbout, object: model)
            }
            .disabled(model == nil)
        }
    }

    private func showAboutPanel() {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? Self.fallbackVersion
        let build = info["CFBundleVersion"] as? String ?? "1"
        let creditsFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineSpacing = 2
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: creditsFont,
            .paragraphStyle: centered,
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let credits = NSMutableAttributedString(
            string: L(
                """
                macOS 原生文件工作台

                多目录栏浏览与文件管理，支持目录比较、Finder 标签和 Quick Look 空格预览。

                需要 macOS 13 或更高版本。
                项目主页：
                """,
                """
                Native macOS File Workspace

                Multi-pane file management with directory comparison, Finder tags, and Quick Look previews.

                Requires macOS 13 or later.
                Project Home:
                """
            ),
            attributes: baseAttrs
        )
        let repositoryURL = URL(string: "https://github.com/plutolujh/xfinder")!
        credits.append(NSAttributedString(
            string: repositoryURL.absoluteString,
            attributes: [.font: creditsFont, .paragraphStyle: centered, .link: repositoryURL]
        ))
        credits.append(NSAttributedString(string: L("\nMIT 许可证", "\nMIT License"), attributes: baseAttrs))

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "xfinder",
            .applicationVersion: version,
            .version: "Build \(build)",
            .credits: credits
        ])
    }

    private func checkForUpdates() async {
        await UpdateManager.shared.checkForUpdates(silent: false)
        switch UpdateManager.shared.state {
        case .upToDate(let current, let latest):
            showUpdateAlert(
                title: L("已是最新版本"),
                message: L("当前版本：\(current)\n最新正式版：\(latest)", "Current version: \(current)\nLatest release: \(latest)")
            )
        case .available(let release, let current):
            let alert = NSAlert()
            alert.messageText = L("发现新版本 \(release.tagName)", "New Version Available: \(release.tagName)")
            let hasZip = release.preferredZipAsset != nil
            alert.informativeText = hasZip
                ? L("当前版本：\(current)\n是否立即下载 \(release.tagName) 并自动重启完成更新？", "Current version: \(current)\nDownload \(release.tagName) and restart xfinder now?")
                : L("当前版本：\(current)\n是否打开 GitHub Release 页面查看更新内容并下载？", "Current version: \(current)\nOpen the GitHub Release page to view changes and download?")
            if hasZip {
                alert.addButton(withTitle: L("一键更新并重启", "Update & Restart"))
                alert.addButton(withTitle: L("打开 Release 页面"))
                alert.addButton(withTitle: L("稍后"))
                let response = alert.runModal()
                if response == .alertFirstButtonReturn {
                    await UpdateManager.shared.downloadAndInstall(release)
                    if case .failed(let msg) = UpdateManager.shared.state {
                        showUpdateAlert(title: L("更新失败", "Update Failed"), message: msg)
                    } else if case .fallbackRevealed(_, let msg) = UpdateManager.shared.state {
                        showUpdateAlert(title: L("已下载更新包", "Update Downloaded"), message: msg)
                    }
                } else if response == .alertSecondButtonReturn {
                    NSWorkspace.shared.open(release.htmlURL)
                }
            } else {
                alert.addButton(withTitle: L("打开 Release 页面"))
                alert.addButton(withTitle: L("稍后"))
                if alert.runModal() == .alertFirstButtonReturn,
                   !NSWorkspace.shared.open(release.htmlURL) {
                    showUpdateAlert(title: L("无法打开页面", "Unable to Open Page"), message: release.htmlURL.absoluteString)
                }
            }
        case .failed(let message):
            showUpdateAlert(title: L("检查更新失败"), message: message)
        default:
            break
        }
    }

    private func showUpdateAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("好"))
        alert.runModal()
    }
}
