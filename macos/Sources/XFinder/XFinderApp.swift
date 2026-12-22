import AppKit
import SwiftUI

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

@MainActor
struct XFinderCommands: Commands {
    private static let fallbackVersion = "0.4.0"
    @FocusedObject private var model: WorkspaceModel?

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 xfinder") { showAboutPanel() }
            Button("检查更新…") {
                Task { await checkForUpdates() }
            }
        }
        CommandGroup(after: .newItem) {
            Button("新建标签页") { model?.current.addTab() }
                .keyboardShortcut("t")
                .disabled(model == nil)
            Button("关闭标签页") {
                if let pane = model?.current { pane.closeTab(pane.activeTabID) }
            }
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .disabled((model?.current.tabs.count ?? 0) <= 1)
            Button("新建文件夹") { model?.create(folder: true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button("新建文件") { model?.create(folder: false) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(model == nil)
            Divider()
            Button("打开") { model?.openSelected() }
                .keyboardShortcut("o")
                .disabled(model == nil)
            Button("复制副本") { model?.duplicateSelection() }
                .keyboardShortcut("d")
                .disabled(model == nil)
            Button("制作替身") { model?.makeSymlinkSelection() }
                .disabled(model == nil)
            Button("压缩为 ZIP") { model?.compressSelection() }
                .disabled(model == nil)
            Button("批量重命名…") { model?.startBatchRename() }
                .disabled((model?.current.selection.count ?? 0) < 2)
            Button("复制路径") { model?.copyPaths() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button("复制为 URL") { model?.copyPaths(asURL: true) }
                .disabled(model == nil)
            Button("移到废纸篓") { model?.trashSelection() }
                .keyboardShortcut(.delete)
                .disabled(model == nil)
            Button("在终端中打开") {
                if let model { model.openTerminal(at: model.current.url) }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(model == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(model?.undoStack.undoTitle ?? "撤销") { model?.undoLastAction() }
                .keyboardShortcut("z")
                .disabled(!(model?.undoStack.canUndo ?? false))
            Button(model?.undoStack.redoTitle ?? "重做") { model?.redoLastAction() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(model?.undoStack.canRedo ?? false))
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("复制到另一栏") { model?.sendToOther(.copy) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                .disabled((model?.paneCount ?? 0) < 2)
            Button("移动到另一栏") { model?.sendToOther(.move) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift, .option])
                .disabled((model?.paneCount ?? 0) < 2)
        }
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
                    .keyboardShortcut("i")
                Button(model.current.showHidden ? "隐藏隐藏文件" : "显示隐藏文件") { model.current.showHidden.toggle() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                Divider()
                Button("交换目录栏") { model.swap() }.disabled(model.paneCount < 2)
                Button("把另一栏同步到此栏路径") { model.syncOther() }.disabled(model.paneCount < 2)
                Button("比较目录") { model.compareOther() }.disabled(model.paneCount < 2)
                Button("刷新目录") { model.reloadAll() }.keyboardShortcut("r")
            }
        }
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
        CommandGroup(after: .windowArrangement) {
            if let model {
                Button("切换下一个标签页") { model.current.nextTab() }
                    .keyboardShortcut(.tab, modifiers: [.control])
                    .disabled(model.current.tabs.count <= 1)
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
        CommandGroup(after: .help) {
            Button("xfinder 快捷键") {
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
        let credits = NSMutableAttributedString(
            string: """
            macOS 原生文件工作台

            多目录栏浏览与文件管理，支持目录比较、Finder 标签和 Quick Look 空格预览。

            需要 macOS 13 或更高版本。
            项目主页：
            """,
            attributes: [.font: creditsFont]
        )
        let repositoryURL = URL(string: "https://github.com/plutolujh/xfinder")!
        credits.append(NSAttributedString(
            string: repositoryURL.absoluteString,
            attributes: [.font: creditsFont, .link: repositoryURL]
        ))
        credits.append(NSAttributedString(string: "\nMIT 许可证", attributes: [.font: creditsFont]))

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "xfinder",
            .applicationVersion: version,
            .version: "Build \(build)",
            .credits: credits
        ])
    }

    private func checkForUpdates() async {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? Self.fallbackVersion

        do {
            let release = try await UpdateChecker.latestRelease()
            guard UpdateChecker.isNewerVersion(release.tagName, than: currentVersion) else {
                showUpdateAlert(
                    title: "已是最新版本",
                    message: "当前版本：\(currentVersion)\n最新正式版：\(release.tagName)"
                )
                return
            }

            let alert = NSAlert()
            alert.messageText = "发现新版本 \(release.tagName)"
            alert.informativeText = "当前版本：\(currentVersion)\n是否打开 GitHub Release 页面查看更新内容并下载？"
            alert.addButton(withTitle: "打开 Release 页面")
            alert.addButton(withTitle: "稍后")
            if alert.runModal() == .alertFirstButtonReturn,
               !NSWorkspace.shared.open(release.htmlURL) {
                showUpdateAlert(title: "无法打开页面", message: release.htmlURL.absoluteString)
            }
        } catch {
            showUpdateAlert(title: "检查更新失败", message: error.localizedDescription)
        }
    }

    private func showUpdateAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
