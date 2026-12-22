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
                if item.itemIdentifier == Tool.iconSize.identifier, let slider = item.view as? NSSlider {
                    slider.minValue = model.current.view == "icon" ? 20 : 14
                    slider.maxValue = model.current.view == "icon" ? 120 : 24
                    if slider.doubleValue != model.iconSize { slider.doubleValue = model.iconSize }
                } else if item.itemIdentifier == Tool.undo.identifier {
                    item.toolTip = "\(model.undoStack.undoTitle) (⌘Z)"
                    item.isEnabled = model.undoStack.canUndo
                } else if item.itemIdentifier == Tool.redo.identifier {
                    item.toolTip = "\(model.undoStack.redoTitle) (⇧⌘Z)"
                    item.isEnabled = model.undoStack.canRedo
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
                let slider = NSSlider(value: model?.iconSize ?? 18, minValue: 14, maxValue: 48,
                                      target: self, action: #selector(changeIconSize(_:)))
                slider.controlSize = .small
                slider.setAccessibilityLabel(label)
                // 使用 constraints 代替废弃的 minSize/maxSize
                slider.translatesAutoresizingMaskIntoConstraints = false
                slider.widthAnchor.constraint(equalToConstant: 82).isActive = true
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
            menu.addItem(makeMenuItem("作为图标", action: #selector(changeView(_:)), value: "icon"))
            menu.addItem(makeMenuItem("作为列表", action: #selector(changeView(_:)), value: "list"))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem("视图选项", action: #selector(viewOptions)))
        case .actions:
            menu.autoenablesItems = false
            for (title, action) in [("复制到另一栏", #selector(copyToPane)), ("移动到另一栏", #selector(moveToPane)), ("比较目录", #selector(compare))] {
                let item = makeMenuItem(title, action: action)
                item.isEnabled = model.paneCount > 1
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(makeMenuItem("刷新目录", action: #selector(refresh)))
        default: break
        }
    }
}

private enum Tool: String, CaseIterable {
    case back, forward, up, undo, redo, view, iconSize, share, tags, actions, filter
    case addPane, closePane, copyPath, inspector, newFolder, newFile, quickLook

    var identifier: NSToolbarItem.Identifier { NSToolbarItem.Identifier(rawValue: rawValue) }

    var presentation: (String, String) {
        switch self {
        case .back: return ("后退", "chevron.left")
        case .forward: return ("前进", "chevron.right")
        case .up: return ("上一级", "arrow.up")
        case .undo: return ("撤销", "arrow.uturn.backward")
        case .redo: return ("重做", "arrow.uturn.forward")
        case .view: return ("视图", "square.grid.2x2")
        case .iconSize: return ("图标大小", "textformat.size")
        case .share: return ("共享", "square.and.arrow.up")
        case .tags: return ("标签", "tag")
        case .actions: return ("动作", "ellipsis.circle")
        case .filter: return ("搜索", "magnifyingglass")
        case .addPane: return ("添加目录栏", "plus.rectangle")
        case .closePane: return ("关闭目录栏", "minus.rectangle")
        case .copyPath: return ("复制路径", "doc.on.doc")
        case .inspector: return ("检查器", "sidebar.right")
        case .newFolder: return ("新建文件夹", "folder.badge.plus")
        case .newFile: return ("新建文件", "doc.badge.plus")
        case .quickLook: return ("快速查看", "eye")
        }
    }
}
