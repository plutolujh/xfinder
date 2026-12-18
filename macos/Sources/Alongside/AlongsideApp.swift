import AppKit
import QuickLookUI
import SwiftUI

@main
struct AlongsideApp: App {
    @StateObject private var model = WorkspaceModel()

    var body: some Scene {
        WindowGroup {
            WorkspaceView()
                .environmentObject(model)
                .frame(minWidth: 960, minHeight: 580)
        }
        .commands { AlongsideCommands(model: model) }
        .defaultSize(width: 1180, height: 720)
    }
}

struct AlongsideCommands: Commands {
    @ObservedObject var model: WorkspaceModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 Alongside") {
                NotificationCenter.default.post(name: .alongsideAbout, object: nil)
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("新建文件夹") { model.create(folder: true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("新建文件") { model.create(folder: false) }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .pasteboard) {
            Button("剪切") { model.cutSelection() }
                .keyboardShortcut("x", modifiers: .command)
            Button("拷贝") { model.copySelection() }
                .keyboardShortcut("c", modifiers: .command)
            Button("粘贴") { model.paste() }
                .keyboardShortcut("v", modifiers: .command)
            Button("复制路径") { model.copyPaths() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("复制到另一栏") { model.sendToOther(.copy) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            Button("移动到另一栏") { model.sendToOther(.move) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift, .option])
        }
        CommandMenu("显示") {
            Button("作为图标") { model.current.view = "icon" }
                .keyboardShortcut("1", modifiers: .command)
            Button("作为列表") { model.current.view = "list" }
                .keyboardShortcut("2", modifiers: .command)
            Button("作为分栏") { model.show("分栏视图下一版再做。现在先用列表。") }
                .keyboardShortcut("3", modifiers: .command)
            Button("作为画廊") { model.show("画廊视图下一版再做。") }
                .keyboardShortcut("4", modifiers: .command)
            Divider()
            Button(model.showSidebar ? "隐藏边栏" : "显示边栏") { model.showSidebar.toggle(); model.save() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Button(model.showPathBar ? "隐藏路径栏" : "显示路径栏") { model.showPathBar.toggle(); model.save() }
                .keyboardShortcut("p", modifiers: [.command, .option])
            Button(model.showStatus ? "隐藏状态栏" : "显示状态栏") { model.showStatus.toggle(); model.save() }
            Button(model.current.showHidden ? "隐藏隐藏文件" : "显示隐藏文件") {
                model.current.showHidden.toggle()
                model.save()
            }
        }
        CommandMenu("前往") {
            Button("编辑路径") { model.current.editingPath = true; model.current.editText = model.current.url.path }
                .keyboardShortcut("l", modifiers: .command)
            Button("前往文件夹") { model.current.editingPath = true; model.current.editText = model.current.url.path }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Button("上一级") { model.current.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("后退") { model.current.back() }
                .keyboardShortcut("[", modifiers: .command)
            Button("前进") { model.current.forward() }
                .keyboardShortcut("]", modifiers: .command)
            Divider()
            ForEach(model.favorites) { place in
                Button(place.name) { model.openPlace(place.url) }
            }
        }
        CommandMenu("帮助") {
            Button("快捷键") {
                NotificationCenter.default.post(name: .alongsideAbout, object: nil)
            }
        }
        CommandMenu("窗口") {
            Button("一栏") { model.setPaneCount(1) }
            Button("两栏") { model.setPaneCount(2) }
            Button("三栏") { model.setPaneCount(3) }
            Divider()
            Button("交换两栏") { model.swap() }
            Button("把另一栏同步到这里") {
                if let other = model.otherIndex() {
                    model.panes[other].navigate(model.current.url)
                }
            }
            Button("恢复默认布局") { model.resetSession() }
            Divider()
            Button("聚焦左栏") { model.focus(0) }
                .keyboardShortcut("1", modifiers: .option)
            Button("聚焦右栏") { model.focus(1) }
                .keyboardShortcut("2", modifiers: .option)
        }
    }
}

final class PreviewHost: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = QuickLookBridge.shared
        panel.delegate = QuickLookBridge.shared
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {}
}

struct PreviewAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> PreviewHost { PreviewHost() }
    func updateNSView(_ nsView: PreviewHost, context: Context) {}
}

final class QuickLookBridge: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookBridge()
    var urls: [URL] = []

    func show(_ urls: [URL]) {
        self.urls = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
        panel.reloadData()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }
}
