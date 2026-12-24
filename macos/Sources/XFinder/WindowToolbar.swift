import AppKit
import SwiftUI

@MainActor
struct WindowToolbar: NSViewRepresentable {
    let model: WorkspaceModel

    func makeNSView(context: Context) -> Host { Host(model: model) }

    func updateNSView(_ host: Host, context: Context) { host.update() }

    final class Host: NSView, NSToolbarDelegate, NSToolbarItemValidation {
        private weak var model: WorkspaceModel?
        private let toolbar = NSToolbar(identifier: "xfinder.window.toolbar.v9")
        private var sharingPicker: NSSharingServicePicker?
        private static let viewOrder = ["icon", "list", "column", "gallery"]
        private static let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)

        private static func symbolImage(_ name: String, label: String) -> NSImage {
            let base = NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
            return base.withSymbolConfiguration(symbolConfig) ?? base
        }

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
                window.titleVisibility = .hidden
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
                if item.itemIdentifier == Tool.navGroup.identifier, let group = item as? NSToolbarItemGroup {
                    if group.subitems.count >= 2 {
                        group.subitems[0].isEnabled = model.current.canBack
                        group.subitems[1].isEnabled = model.current.canForward
                        group.subitems[0].toolTip = L("后退") + " (⌘[)"
                        group.subitems[1].toolTip = L("前进") + " (⌘])"
                    }
                } else if item.itemIdentifier == Tool.sidebar.identifier {
                    item.toolTip = (model.showSidebar ? L("隐藏边栏") : L("显示边栏")) + " (⌥⌘S)"
                } else if item.itemIdentifier == Tool.inspector.identifier {
                    item.toolTip = (model.showInspector ? L("隐藏检查器") : L("显示检查器")) + " (⌘I)"
                } else if item.itemIdentifier == Tool.historyGroup.identifier, let group = item as? NSToolbarItemGroup {
                    if group.subitems.count >= 2 {
                        group.subitems[0].isEnabled = model.undoStack.canUndo
                        group.subitems[1].isEnabled = model.undoStack.canRedo
                        group.subitems[0].toolTip = "\(model.undoStack.undoTitle) (⌘Z)"
                        group.subitems[1].toolTip = "\(model.undoStack.redoTitle) (⇧⌘Z)"
                    }
                } else if item.itemIdentifier == Tool.viewModes.identifier, let group = item as? NSToolbarItemGroup {
                    let idx = Self.viewOrder.firstIndex(of: model.current.view) ?? 1
                    if group.selectedIndex != idx { group.selectedIndex = idx }
                } else if item.itemIdentifier == Tool.iconSize.identifier, let slider = item.view as? NSSlider {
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
                } else if item.itemIdentifier == Tool.showHidden.identifier {
                    let showing = model.current.showHidden
                    item.image = Self.symbolImage(
                        showing ? "eye" : "eye.slash",
                        label: showing ? L("隐藏隐藏文件") : L("显示隐藏文件")
                    )
                    item.toolTip = (showing ? L("隐藏隐藏文件") : L("显示隐藏文件")) + " (⇧⌘.)"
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
            if tool == .showHidden {
                let showing = model.current.showHidden
                item.image = Self.symbolImage(
                    showing ? "eye" : "eye.slash",
                    label: showing ? L("隐藏隐藏文件") : L("显示隐藏文件")
                )
                item.toolTip = (showing ? L("隐藏隐藏文件") : L("显示隐藏文件")) + " (⇧⌘.)"
                return true
            }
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
            [
                // Far left: Sidebar toggle + fixed Back/Forward navigation
                Tool.sidebar.identifier,
                Tool.navGroup.identifier,
                .flexibleSpace,
                // Right: View Modes + Undo/Redo + Actions + Pane/Inspector
                Tool.viewModes.identifier,
                Tool.historyGroup.identifier,
                Tool.showHidden.identifier,
                Tool.tags.identifier,
                Tool.share.identifier,
                Tool.actions.identifier,
                .space,
                Tool.addPane.identifier,
                Tool.inspector.identifier,
            ]
        }

        func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                     willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
            guard let tool = Tool(rawValue: identifier.rawValue) else { return nil }
            let (label, symbol) = tool.presentation
            let item: NSToolbarItem
            switch tool {
            case .navGroup:
                let images = [
                    Self.symbolImage("chevron.left", label: L("后退")),
                    Self.symbolImage("chevron.right", label: L("前进")),
                ]
                let labels = [L("后退"), L("前进")]
                let group = NSToolbarItemGroup(
                    itemIdentifier: identifier,
                    images: images,
                    selectionMode: .momentary,
                    labels: labels,
                    target: self,
                    action: #selector(handleNavGroup(_:))
                )
                group.isBordered = true
                group.isNavigational = true
                group.visibilityPriority = .high
                item = group
            case .historyGroup:
                let images = [
                    Self.symbolImage("arrow.uturn.backward", label: L("撤销")),
                    Self.symbolImage("arrow.uturn.forward", label: L("重做")),
                ]
                let labels = [L("撤销"), L("重做")]
                let group = NSToolbarItemGroup(
                    itemIdentifier: identifier,
                    images: images,
                    selectionMode: .momentary,
                    labels: labels,
                    target: self,
                    action: #selector(handleHistoryGroup(_:))
                )
                group.isBordered = true
                group.visibilityPriority = .low
                item = group
            case .viewModes:
                let images = [
                    Self.symbolImage("square.grid.2x2", label: L("作为图标")),
                    Self.symbolImage("list.bullet", label: L("作为列表")),
                    Self.symbolImage("rectangle.split.3x1", label: L("作为分栏")),
                    Self.symbolImage("squares.below.rectangle", label: L("作为画廊")),
                ]
                let labels = [L("作为图标"), L("作为列表"), L("作为分栏"), L("作为画廊")]
                let group = NSToolbarItemGroup(
                    itemIdentifier: identifier,
                    images: images,
                    selectionMode: .selectOne,
                    labels: labels,
                    target: self,
                    action: #selector(handleViewModeGroup(_:))
                )
                group.isBordered = true
                group.controlRepresentation = .automatic
                group.visibilityPriority = .high
                group.selectedIndex = Self.viewOrder.firstIndex(of: model?.current.view ?? "list") ?? 1
                item = group
            case .back, .forward, .view, .actions:
                let menu = NSMenuToolbarItem(itemIdentifier: identifier)
                menu.menu = NSMenu(title: tool.rawValue)
                menu.menu.delegate = self
                menu.isBordered = true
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
                slider.widthAnchor.constraint(equalToConstant: 74).isActive = true
                item.view = slider
                item.visibilityPriority = .low
                item.menuFormRepresentation = makeMenuItem("视图选项", action: #selector(viewOptions))
            default:
                item = NSToolbarItem(itemIdentifier: identifier)
                item.isBordered = true
                if tool == .sidebar {
                    item.isNavigational = true
                    item.visibilityPriority = .high
                } else if tool == .share || tool == .tags {
                    item.visibilityPriority = .low
                }
                item.target = self
                item.action = #selector(performTool(_:))
            }
            item.label = label
            item.paletteLabel = label
            item.toolTip = label
            if !(item is NSToolbarItemGroup) && tool != .iconSize {
                item.image = Self.symbolImage(symbol, label: label)
            }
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
            case .showHidden:
                model.current.showHidden.toggle()
                update()
            case .filter: model.current.filterFocus += 1
            case .addPane: model.addPane()
            case .closePane: model.closePane()
            case .sidebar:
                model.showSidebar.toggle()
                model.save()
                update()
            case .inspector:
                model.showInspector.toggle()
                model.save()
                update()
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

        @objc private func handleNavGroup(_ group: NSToolbarItemGroup) {
            guard let model else { return }
            switch group.selectedIndex {
            case 0: model.current.back()
            case 1: model.current.forward()
            case 2: model.current.goUp()
            default: break
            }
        }

        @objc private func handleHistoryGroup(_ group: NSToolbarItemGroup) {
            guard let model else { return }
            switch group.selectedIndex {
            case 0: model.undoLastAction()
            case 1: model.redoLastAction()
            default: break
            }
        }

        @objc private func handleViewModeGroup(_ group: NSToolbarItemGroup) {
            guard let model, Self.viewOrder.indices.contains(group.selectedIndex) else { return }
            model.current.view = Self.viewOrder[group.selectedIndex]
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
    case sidebar, navGroup, historyGroup, viewModes
    case back, forward, up, undo, redo, view, iconSize, share, tags, showHidden, actions, filter
    case syncBrowse, dropStack, quickOpen, activity
    case addPane, closePane, copyPath, inspector, newFolder, newFile, quickLook

    var identifier: NSToolbarItem.Identifier { NSToolbarItem.Identifier(rawValue: rawValue) }

    var presentation: (String, String) {
        switch self {
        case .sidebar: return (L("边栏", "Sidebar"), "sidebar.left")
        case .navGroup: return (L("导航", "Navigation"), "chevron.left")
        case .historyGroup: return (L("撤销 / 重做", "Undo / Redo"), "arrow.uturn.backward")
        case .viewModes: return (L("视图模式", "View Modes"), "square.grid.2x2")
        case .back: return (L("后退"), "chevron.left")
        case .forward: return (L("前进"), "chevron.right")
        case .up: return (L("上一级"), "arrow.up")
        case .undo: return (L("撤销"), "arrow.uturn.backward")
        case .redo: return (L("重做"), "arrow.uturn.forward")
        case .view: return (L("视图"), "square.grid.2x2")
        case .iconSize: return (L("图标大小"), "textformat.size")
        case .share: return (L("共享"), "square.and.arrow.up")
        case .tags: return (L("标签"), "tag")
        case .showHidden: return (L("显示隐藏文件"), "eye.slash")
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
