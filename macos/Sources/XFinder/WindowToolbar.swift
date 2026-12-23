import AppKit
import SwiftUI

@MainActor
struct WindowToolbar: NSViewRepresentable {
    let model: WorkspaceModel

    func makeNSView(context: Context) -> Host { Host(model: model) }

    func updateNSView(_ host: Host, context: Context) { host.update() }

    final class Host: NSView, NSToolbarDelegate, NSToolbarItemValidation {
        private weak var model: WorkspaceModel?
        private let toolbar = NSToolbar(identifier: "xfinder.window.toolbar.v2")
        private var sharingPicker: NSSharingServicePicker?

        init(model: WorkspaceModel) {
            self.model = model
            super.init(frame: .zero)
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            toolbar.allowsUserCustomization = true
            toolbar.autosavesConfiguration = true
        }

        required init?(coder: NSCoder) { return nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            XFinderAppDelegate.registerWorkspaceWindow(window)
            if window.toolbar !== toolbar {
                window.toolbar = toolbar
                window.toolbarStyle = .unified
            }
            update()
        }

        func update() {
            guard let model, window != nil else { return }
            if toolbar.isVisible != model.showToolbar { toolbar.isVisible = model.showToolbar }
            for item in toolbar.items {
                if let tool = Tool(rawValue: item.itemIdentifier.rawValue) {
                    let (label, _) = tool.presentation
                    if item.label != label { item.label = label }
                    if item.paletteLabel != label { item.paletteLabel = label }
                    if item.toolTip != label { item.toolTip = label }
                }
                if item.itemIdentifier == Tool.iconSize.identifier, let slider = item.view as? NSSlider {
                    let minVal: Double = model.current.view == "icon" ? 24 : 14
                    let maxVal: Double = model.current.view == "icon" ? 256 : 48
                    if slider.minValue != minVal { slider.minValue = minVal }
                    if slider.maxValue != maxVal { slider.maxValue = maxVal }
                    let clamped = min(max(model.iconSize, minVal), maxVal)
                    if slider.doubleValue != clamped { slider.doubleValue = clamped }
                } else if item.itemIdentifier == Tool.undo.identifier {
                    item.toolTip = "\(model.undoStack.undoTitle) (⌘Z)"
                    item.isEnabled = model.undoStack.canUndo
                } else if item.itemIdentifier == Tool.redo.identifier {
                    item.toolTip = "\(model.undoStack.redoTitle) (⇧⌘Z)"
                    item.isEnabled = model.undoStack.canRedo
                } else if item.itemIdentifier == Tool.syncBrowse.identifier {
                    item.toolTip = model.syncBrowsing ? "\(L("关闭同步浏览")) (⇧⌘S)" : "\(L("开启同步浏览")) (⇧⌘S)"
                    item.isEnabled = model.paneCount >= 2
                } else if item.itemIdentifier == Tool.dropStack.identifier {
                    item.toolTip = model.showDropStack ? "\(L("隐藏暂存篮")) (⌥⌘D)" : "\(L("显示暂存篮")) (⌥⌘D)"
                }
            }
            toolbar.validateVisibleItems()
        }

        func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
            guard let model, let tool = Tool(rawValue: item.itemIdentifier.rawValue) else { return true }
            switch tool {
            case .undo: return model.undoStack.canUndo
            case .redo: return model.undoStack.canRedo
            case .back: return model.current.canBack
            case .forward: return model.current.canForward
            case .closePane: return model.paneCount > 1
            case .syncBrowse: return model.paneCount >= 2
            default: return true
            }
        }

        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
            Tool.allCases.map(\.identifier) + [.space, .flexibleSpace]
        }

        func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
            [Tool.back, .forward, .up, .undo, .redo, .view, .iconSize].map(\.identifier) + [.flexibleSpace] +
            [Tool.share, .tags, .actions, .filter, .addPane].map(\.identifier)
        }

        func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                     willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
            guard let tool = Tool(rawValue: identifier.rawValue) else { return nil }
            let (label, symbol) = tool.presentation
            let item: NSToolbarItem
            switch tool {
            case .back, .forward, .view, .actions:
                let menu = NSMenuToolbarItem(itemIdentifier: identifier)
                menu.menu = NSMenu(title: tool.rawValue)
                menu.menu.delegate = self
                if tool == .back || tool == .forward {
                    menu.showsIndicator = true
                    menu.target = self
                    menu.action = #selector(performTool(_:))
                }
                item = menu
            case .iconSize:
                item = NSToolbarItem(itemIdentifier: identifier)
                let isIconView = model?.current.view == "icon"
                let slider = NSSlider(
                    value: model?.iconSize ?? 18,
                    minValue: isIconView ? 24 : 14,
                    maxValue: isIconView ? 256 : 48,
                    target: self,
                    action: #selector(changeIconSize(_:))
                )
                slider.controlSize = .small
                slider.setAccessibilityLabel(label)
                // 使用 constraints 代替废弃的 minSize/maxSize
                slider.translatesAutoresizingMaskIntoConstraints = false
                slider.widthAnchor.constraint(equalToConstant: 96).isActive = true
                item.view = slider
                item.menuFormRepresentation = makeMenuItem("视图选项", action: #selector(viewOptions))
            default:
                item = NSToolbarItem(itemIdentifier: identifier)
                item.target = self
                item.action = #selector(performTool(_:))
            }
            item.label = label
            item.paletteLabel = label
            item.toolTip = label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            return item
        }

        @objc private func performTool(_ sender: NSToolbarItem) {
            guard let model, let tool = Tool(rawValue: sender.itemIdentifier.rawValue) else { return }
            switch tool {
            case .back: model.current.back()
            case .forward: model.current.forward()
            case .up: model.current.goUp()
            case .undo: model.undoLastAction()
            case .redo: model.redoLastAction()
            case .syncBrowse: model.toggleSyncBrowsing()
            case .dropStack: model.showDropStack.toggle(); model.save()
            case .quickOpen: model.showQuickOpen = true
            case .activity: model.showActivityLog = true
            case .copyPath: model.copyPaths()
            case .share: share()
            case .tags: model.editTags()
            case .filter: model.current.filterFocus += 1
            case .addPane: model.addPane()
            case .closePane: model.closePane()
            case .inspector: model.showInspector.toggle(); model.save()
            case .newFolder: model.create(folder: true)
            case .newFile: model.create(folder: false)
            case .quickLook:
                let urls = model.current.selectedEntries.map(\.url)
                if !urls.isEmpty { model.preview(urls) }
            default: break
            }
        }

        @objc private func changeIconSize(_ slider: NSSlider) {
            model?.iconSize = slider.doubleValue
            }

        private func share() {
            guard let model, let view = window?.contentView else { return }
            let selected = model.current.selectedEntries.map(\.url)
            let urls = selected.isEmpty ? [model.current.url] : selected
            let picker = NSSharingServicePicker(items: urls.map { $0 as NSURL })
            sharingPicker = picker
            picker.show(relativeTo: CGRect(x: view.bounds.midX, y: view.isFlipped ? 0 : view.bounds.maxY, width: 1, height: 1),
                        of: view, preferredEdge: .minY)
        }

        private func makeMenuItem(_ title: String, action: Selector, value: Any? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            return item
        }

        @objc private func goHistory(_ item: NSMenuItem) {
            if let index = item.representedObject as? Int { model?.current.goHistory(index) }
        }
        @objc private func changeView(_ item: NSMenuItem) {
            if let view = item.representedObject as? String { model?.current.view = view }
        }
        @objc private func viewOptions() { model?.showViewOptions = true }
        @objc private func copyToPane() { model?.sendToOther(.copy) }
        @objc private func moveToPane() { model?.sendToOther(.move) }
        @objc private func compare() { model?.compareOther() }
        @objc private func toggleSyncBrowse() { model?.toggleSyncBrowsing() }
        @objc private func clonePane() { model?.cloneCurrentPane() }
        @objc private func toggleDropStack() { model?.showDropStack.toggle(); model?.save() }
        @objc private func showActivityLog() { model?.showActivityLog = true }
        @objc private func analyzeDiskUsage() { model?.analyzeDiskUsage() }
        @objc private func findDuplicates() { model?.findDuplicates() }
        @objc private func toggleSplitOrientation() { model?.toggleSplitOrientation() }
        @objc private func showWorkspacePresets() { model?.showWorkspacePresets = true }
        @objc private func refresh() { model?.reloadAll() }
    }
}

extension WindowToolbar.Host: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let model, let tool = Tool(rawValue: menu.title) else { return }
        menu.removeAllItems()
        switch tool {
        case .back, .forward:
            for (index, url) in model.current.historyItems(backward: tool == .back) {
                menu.addItem(makeMenuItem(url.path, action: #selector(goHistory(_:)), value: index))
            }
        case .view:
            for (title, value) in [(L("作为图标"), "icon"), (L("作为列表"), "list"), (L("作为分栏"), "column"), (L("作为画廊"), "gallery")] {
                let item = makeMenuItem(title, action: #selector(changeView(_:)), value: value)
                item.state = model.current.view == value ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(makeMenuItem(L("视图选项"), action: #selector(viewOptions)))
        case .actions:
            menu.autoenablesItems = false
            for (title, action) in [(L("复制到另一栏"), #selector(copyToPane)), (L("移动到另一栏"), #selector(moveToPane)), (L("比较目录"), #selector(compare))] {
                let item = makeMenuItem(title, action: action)
                item.isEnabled = model.paneCount > 1
                menu.addItem(item)
            }
            let syncItem = makeMenuItem(L("同步浏览"), action: #selector(toggleSyncBrowse))
            syncItem.isEnabled = model.paneCount > 1
            syncItem.state = model.syncBrowsing ? .on : .off
            menu.addItem(syncItem)
            let splitItem = makeMenuItem(model.splitOrientation == .vertical ? L("切换为上下分栏") : L("切换为左右分栏"), action: #selector(toggleSplitOrientation))
            splitItem.isEnabled = model.paneCount > 1
            menu.addItem(splitItem)
            menu.addItem(makeMenuItem(L("克隆当前栏"), action: #selector(clonePane)))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem(L("分析目录占用空间…"), action: #selector(analyzeDiskUsage)))
            menu.addItem(makeMenuItem(L("查找重复文件…", "Find Duplicate Files…"), action: #selector(findDuplicates)))
            menu.addItem(makeMenuItem(L("工作区预设…"), action: #selector(showWorkspacePresets)))
            menu.addItem(makeMenuItem(model.showDropStack ? L("隐藏暂存篮") : L("显示暂存篮"), action: #selector(toggleDropStack)))
            menu.addItem(makeMenuItem(L("活动日志…"), action: #selector(showActivityLog)))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem(L("刷新目录"), action: #selector(refresh)))
        default: break
        }
    }
}

private enum Tool: String, CaseIterable {
    case back, forward, up, undo, redo, view, iconSize, share, tags, actions, filter
    case syncBrowse, dropStack, quickOpen, activity
    case addPane, closePane, copyPath, inspector, newFolder, newFile, quickLook

    var identifier: NSToolbarItem.Identifier { NSToolbarItem.Identifier(rawValue: rawValue) }

    var presentation: (String, String) {
        switch self {
        case .back: return (L("后退"), "chevron.left")
        case .forward: return (L("前进"), "chevron.right")
        case .up: return (L("上一级"), "arrow.up")
        case .undo: return (L("撤销"), "arrow.uturn.backward")
        case .redo: return (L("重做"), "arrow.uturn.forward")
        case .view: return (L("视图"), "square.grid.2x2")
        case .iconSize: return (L("图标大小"), "textformat.size")
        case .share: return (L("共享"), "square.and.arrow.up")
        case .tags: return (L("标签"), "tag")
        case .actions: return (L("动作"), "ellipsis.circle")
        case .filter: return (L("搜索"), "magnifyingglass")
        case .syncBrowse: return (L("同步浏览"), "arrow.triangle.2.circlepath")
        case .dropStack: return (L("暂存篮"), "tray.and.arrow.down")
        case .quickOpen: return (L("快速打开"), "command.square")
        case .activity: return (L("活动日志"), "list.bullet.rectangle")
        case .addPane: return (L("添加目录栏"), "plus.rectangle")
        case .closePane: return (L("关闭目录栏"), "minus.rectangle")
        case .copyPath: return (L("复制路径"), "doc.on.doc")
        case .inspector: return (L("检查器"), "sidebar.right")
        case .newFolder: return (L("新建文件夹"), "folder.badge.plus")
        case .newFile: return (L("新建文件"), "doc.badge.plus")
        case .quickLook: return (L("快速查看"), "eye")
        }
    }
}
