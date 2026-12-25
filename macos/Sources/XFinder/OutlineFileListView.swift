import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct OutlineFileListView: NSViewRepresentable {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    let index: Int
    let model: WorkspaceModel

    func makeCoordinator() -> Coordinator {
        Coordinator(pane: pane, index: index, model: model)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        if let themedBG = prefs.resolvedPaneNSColor {
            scrollView.drawsBackground = true
            scrollView.backgroundColor = themedBG
        } else {
            scrollView.drawsBackground = false
        }

        let outline = FileOutlineView()
        outline.style = .inset
        outline.backgroundColor = prefs.resolvedPaneNSColor ?? .controlBackgroundColor
        outline.usesAlternatingRowBackgroundColors = prefs.theme == .system ? prefs.alternatingRows : false
        outline.allowsMultipleSelection = true
        outline.allowsColumnReordering = true
        outline.allowsColumnResizing = true
        outline.allowsEmptySelection = true
        outline.autosaveTableColumns = false
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.focusRingType = .none
        outline.intercellSpacing = NSSize(width: 6, height: 2)
        outline.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        outline.setDraggingSourceOperationMask([.copy, .link, .generic], forLocal: false)
        let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        outline.registerForDraggedTypes([
            .fileURL,
            NSPasteboard.PasteboardType(WorkspaceModel.fileDrag.identifier),
            NSPasteboard.PasteboardType(WorkspaceModel.directoryProxy.identifier),
        ] + promiseTypes)

        let coordinator = context.coordinator
        coordinator.outlineView = outline
        outline.dataSource = coordinator
        outline.delegate = coordinator
        outline.target = coordinator
        outline.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        outline.onFocus = { [weak coordinator] in
            coordinator?.focusPane()
        }

        let contextMenu = NSMenu()
        contextMenu.delegate = coordinator
        outline.menu = contextMenu

        let headerMenu = NSMenu(title: "columns")
        headerMenu.delegate = coordinator
        outline.headerView?.menu = headerMenu

        coordinator.configureColumns(outline: outline, isSearchMode: pane.searchHits != nil)
        coordinator.reloadData(from: pane, cutSet: Set(model.cut))

        scrollView.documentView = outline
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.pane = pane
        coordinator.index = index
        coordinator.model = model
        guard let outline = coordinator.outlineView else { return }
        let useSystemAlternating = prefs.theme == .system ? prefs.alternatingRows : false
        if outline.usesAlternatingRowBackgroundColors != useSystemAlternating {
            outline.usesAlternatingRowBackgroundColors = useSystemAlternating
        }
        let desiredBG = prefs.resolvedPaneNSColor ?? .controlBackgroundColor
        let themeKey = "\(prefs.theme.rawValue)-\(Int(round(prefs.themeIntensity * 100)))-\(prefs.alternatingRows)"
        if outline.backgroundColor != desiredBG || coordinator.lastThemeKey != themeKey {
            coordinator.lastThemeKey = themeKey
            outline.backgroundColor = desiredBG
            if let themedBG = prefs.resolvedPaneNSColor {
                scrollView.drawsBackground = true
                scrollView.backgroundColor = themedBG
            } else {
                scrollView.drawsBackground = false
            }
            outline.enumerateAvailableRowViews { rowView, _ in
                rowView.needsDisplay = true
            }
            outline.needsDisplay = true
        }

        let isSearchMode = pane.searchHits != nil
        coordinator.configureColumns(outline: outline, isSearchMode: isSearchMode)
        coordinator.syncRowHeight(outline: outline)
        coordinator.reloadIfNeeded(from: pane, cutSet: Set(model.cut))
        coordinator.syncSortIndicator(outline: outline)
        coordinator.syncSelectionFromModel(outline: outline)
        coordinator.syncScrollTarget(outline: outline)
        coordinator.syncOutlineExpandRequest(outline: outline)
        coordinator.syncInlineRenameIfNeeded(outline: outline)
    }

    @MainActor
    final class OutlineNode: NSObject {
        var entry: FileEntry
        var children: [OutlineNode]?
        var isLoading = false

        init(entry: FileEntry) {
            self.entry = entry
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
        var pane: PaneModel
        var index: Int
        var model: WorkspaceModel
        weak var outlineView: FileOutlineView?

        private var rootNodes: [OutlineNode] = []
        private var nodesByURL: [URL: OutlineNode] = [:]
        private var lastRootSignature: [FileEntry] = []
        private var lastCutSet: Set<URL> = []
        private var lastSearchMode: Bool?
        private var lastVisibleColumns: Set<ListColumn> = []
        private var lastSortKey: String?
        private var lastSortAscending: Bool?
        private var lastIconSize: CGFloat = -1
        private var lastSyncedSelection: Set<URL>?
        private var lastScrollRequestCount = 0
        private var lastOutlineExpandRequestID = 0
        private var activeRenamingURL: URL?
        var lastThemeKey = ""
        private var isSyncingSelection = false
        private var isUpdatingColumns = false
        private var springLoadURL: URL?
        private var springLoadWork: DispatchWorkItem?
        private var filesChangedObserver: NSObjectProtocol?

        private static let colName = NSUserInterfaceItemIdentifier("name")
        private static let colPath = NSUserInterfaceItemIdentifier("path")
        private static let colModified = NSUserInterfaceItemIdentifier(ListColumn.modified.rawValue)
        private static let colCreated = NSUserInterfaceItemIdentifier(ListColumn.created.rawValue)
        private static let colSize = NSUserInterfaceItemIdentifier(ListColumn.size.rawValue)
        private static let colKind = NSUserInterfaceItemIdentifier(ListColumn.kind.rawValue)

        private static let dateFormatter: DateFormatter = {
            let f = DateFormatter()
            f.dateStyle = .medium
            f.timeStyle = .short
            return f
        }()

        init(pane: PaneModel, index: Int, model: WorkspaceModel) {
            self.pane = pane
            self.index = index
            self.model = model
            super.init()
            filesChangedObserver = NotificationCenter.default.addObserver(
                forName: .xfinderFilesChanged,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let folders = (note.userInfo?["folders"] as? [URL]) ?? []
                Task { @MainActor [weak self] in
                    self?.reloadExpandedFolders(matching: folders)
                }
            }
        }

        deinit {
            if let filesChangedObserver {
                NotificationCenter.default.removeObserver(filesChangedObserver)
            }
        }

        private func reloadExpandedFolders(matching folders: [URL]) {
            guard !folders.isEmpty, let outline = outlineView else { return }
            let changedPaths = Set(folders.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
            for row in 0..<outline.numberOfRows {
                guard let node = outline.item(atRow: row) as? OutlineNode,
                      node.entry.isDirectory,
                      outline.isItemExpanded(node) else { continue }
                let nodePath = (node.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? node.entry.url)
                    .resolvingSymlinksInPath().standardizedFileURL.path
                if changedPaths.contains(nodePath) {
                    loadChildren(for: node, in: outline)
                }
            }
        }

        func focusPane() {
            model.focus(index)
        }

        func syncRowHeight(outline: NSOutlineView) {
            let currentIconSize = CGFloat(pane.iconSize)
            let desired = max(pane.compactRows ? 20 : 24, currentIconSize + (pane.compactRows ? 4 : 8))
            if abs(outline.rowHeight - desired) > 0.5 {
                outline.rowHeight = desired
            }
            if abs(lastIconSize - currentIconSize) > 0.25 {
                lastIconSize = currentIconSize
                let nameColIdx = outline.column(withIdentifier: Self.colName)
                if nameColIdx >= 0 {
                    outline.enumerateAvailableRowViews { rowView, _ in
                        guard nameColIdx < rowView.numberOfColumns,
                              let cell = rowView.view(atColumn: nameColIdx) as? FileNameCellView else { return }
                        cell.updateIconSize(currentIconSize)
                    }
                }
            }
        }

        func configureColumns(outline: NSOutlineView, isSearchMode: Bool) {
            let cols = pane.visibleColumns
            guard lastSearchMode != isSearchMode || lastVisibleColumns != cols || outline.tableColumns.isEmpty else {
                return
            }
            isUpdatingColumns = true
            defer { isUpdatingColumns = false }
            lastSearchMode = isSearchMode
            lastVisibleColumns = cols
            lastSortKey = nil
            lastSortAscending = nil

            // NSOutlineView refuses to remove `outlineTableColumn` via `removeTableColumn(_:)`.
            // Keep the existing Name column in place (preserving its width) and only swap secondary columns.
            for col in outline.tableColumns.reversed() where col.identifier != Self.colName {
                outline.removeTableColumn(col)
            }

            if let existingName = outline.tableColumn(withIdentifier: Self.colName) {
                existingName.title = L("名称")
                outline.outlineTableColumn = existingName
            } else {
                let nameCol = NSTableColumn(identifier: Self.colName)
                nameCol.title = L("名称")
                nameCol.minWidth = 140
                nameCol.width = 240
                nameCol.resizingMask = [.autoresizingMask, .userResizingMask]
                nameCol.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)
                outline.addTableColumn(nameCol)
                outline.outlineTableColumn = nameCol
            }

            if isSearchMode {
                let pathCol = NSTableColumn(identifier: Self.colPath)
                pathCol.title = L("路径")
                pathCol.minWidth = 120
                pathCol.width = 240
                pathCol.resizingMask = [.autoresizingMask, .userResizingMask]
                outline.addTableColumn(pathCol)
            } else {
                if cols.contains(.modified) {
                    let c = NSTableColumn(identifier: Self.colModified)
                    c.title = ListColumn.modified.title
                    c.minWidth = 110
                    c.maxWidth = 260
                    c.width = max(148, CGFloat(pane.dateColumnWidth))
                    c.resizingMask = .userResizingMask
                    c.sortDescriptorPrototype = NSSortDescriptor(key: "mtime", ascending: true)
                    outline.addTableColumn(c)
                }
                if cols.contains(.created) {
                    let c = NSTableColumn(identifier: Self.colCreated)
                    c.title = ListColumn.created.title
                    c.minWidth = 110
                    c.maxWidth = 260
                    c.width = 148
                    c.resizingMask = .userResizingMask
                    c.sortDescriptorPrototype = NSSortDescriptor(key: "ctime", ascending: true)
                    outline.addTableColumn(c)
                }
                if cols.contains(.size) {
                    let c = NSTableColumn(identifier: Self.colSize)
                    c.title = ListColumn.size.title
                    c.minWidth = 50
                    c.maxWidth = 140
                    c.width = max(55, CGFloat(pane.sizeColumnWidth))
                    c.resizingMask = .userResizingMask
                    c.headerCell.alignment = .right
                    c.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: true)
                    outline.addTableColumn(c)
                }
                if cols.contains(.kind) {
                    let c = NSTableColumn(identifier: Self.colKind)
                    c.title = ListColumn.kind.title
                    c.minWidth = 70
                    c.maxWidth = 200
                    c.width = 110
                    c.resizingMask = .userResizingMask
                    c.sortDescriptorPrototype = NSSortDescriptor(key: "kind", ascending: true)
                    outline.addTableColumn(c)
                }
            }
            outline.reloadData()
        }

        func reloadIfNeeded(from pane: PaneModel, cutSet: Set<URL>) {
            let entriesChanged = pane.visible != lastRootSignature
            let cutChanged = cutSet != lastCutSet
            guard entriesChanged || cutChanged else { return }
            reloadData(from: pane, cutSet: cutSet)
        }

        func reloadData(from pane: PaneModel, cutSet: Set<URL>) {
            lastRootSignature = pane.visible
            lastCutSet = cutSet

            var nextNodes: [OutlineNode] = []
            nextNodes.reserveCapacity(pane.visible.count)
            var nextMap: [URL: OutlineNode] = [:]
            nextMap.reserveCapacity(pane.visible.count)

            for entry in pane.visible {
                let node: OutlineNode
                if let existing = nodesByURL[entry.url] {
                    existing.entry = entry
                    node = existing
                } else {
                    node = OutlineNode(entry: entry)
                }
                nextNodes.append(node)
                nextMap[entry.url] = node
            }
            rootNodes = nextNodes
            nodesByURL = nextMap
            outlineView?.reloadData()
            lastSyncedSelection = nil
            syncSelectionFromModel(outline: outlineView)
        }

        func syncSortIndicator(outline: NSOutlineView) {
            let sortKey = pane.sortKey
            let ascending = pane.sortAscending
            guard lastSortKey != sortKey || lastSortAscending != ascending else { return }
            lastSortKey = sortKey
            lastSortAscending = ascending
            for col in outline.tableColumns {
                if col.sortDescriptorPrototype?.key == sortKey {
                    let indicator = NSImage(
                        systemSymbolName: ascending ? "chevron.up" : "chevron.down",
                        accessibilityDescription: nil
                    )
                    outline.setIndicatorImage(indicator, in: col)
                } else {
                    outline.setIndicatorImage(nil, in: col)
                }
            }
        }

        func syncSelectionFromModel(outline: NSOutlineView?) {
            guard let outline else { return }
            let desired = pane.selection
            guard lastSyncedSelection != desired else { return }
            lastSyncedSelection = desired
            isSyncingSelection = true
            defer { isSyncingSelection = false }

            var indexSet = IndexSet()
            for row in 0..<outline.numberOfRows {
                if let node = outline.item(atRow: row) as? OutlineNode,
                   desired.contains(node.entry.url) {
                    indexSet.insert(row)
                }
            }
            if outline.selectedRowIndexes != indexSet {
                outline.selectRowIndexes(indexSet, byExtendingSelection: false)
            }
        }

        func syncScrollTarget(outline: NSOutlineView) {
            guard pane.scrollRequestCount != lastScrollRequestCount,
                  let target = pane.scrollTarget else { return }
            lastScrollRequestCount = pane.scrollRequestCount
            for row in 0..<outline.numberOfRows {
                if let node = outline.item(atRow: row) as? OutlineNode,
                   node.entry.url == target {
                    outline.scrollRowToVisible(row)
                    break
                }
            }
        }

        func syncOutlineExpandRequest(outline: NSOutlineView) {
            guard pane.outlineExpandRequestID != lastOutlineExpandRequestID,
                  let action = pane.outlineExpandAction else { return }
            lastOutlineExpandRequestID = pane.outlineExpandRequestID

            let selectedRows = outline.selectedRowIndexes
            guard !selectedRows.isEmpty else { return }

            switch action {
            case .expand:
                for row in selectedRows {
                    guard let node = outline.item(atRow: row) as? OutlineNode,
                          node.entry.isDirectory else { continue }
                    if !outline.isItemExpanded(node) {
                        if node.children == nil && !node.isLoading {
                            loadChildren(for: node, in: outline)
                        }
                        outline.expandItem(node)
                    }
                }
            case .collapse:
                var collapsedAny = false
                for row in selectedRows {
                    guard let node = outline.item(atRow: row) as? OutlineNode,
                          node.entry.isDirectory,
                          outline.isItemExpanded(node) else { continue }
                    outline.collapseItem(node)
                    collapsedAny = true
                }
                if !collapsedAny,
                   let firstRow = selectedRows.first,
                   let node = outline.item(atRow: firstRow) as? OutlineNode,
                   let parent = outline.parent(forItem: node) as? OutlineNode {
                    let parentRow = outline.row(forItem: parent)
                    if parentRow >= 0 {
                        outline.selectRowIndexes(IndexSet(integer: parentRow), byExtendingSelection: false)
                        outline.scrollRowToVisible(parentRow)
                        pane.selection = [parent.entry.url]
                    }
                }
            }
        }

        func syncInlineRenameIfNeeded(outline: NSOutlineView) {
            guard let target = pane.renaming else {
                activeRenamingURL = nil
                return
            }
            guard activeRenamingURL != target else { return }
            for row in 0..<outline.numberOfRows {
                guard let node = outline.item(atRow: row) as? OutlineNode,
                      node.entry.url == target else { continue }
                activeRenamingURL = target
                outline.scrollRowToVisible(row)
                DispatchQueue.main.async { [weak self, weak outline] in
                    guard let self, let outline else { return }
                    let currentRow = outline.row(forItem: node)
                    guard currentRow >= 0,
                          let cell = outline.view(atColumn: 0, row: currentRow, makeIfNecessary: false) as? FileNameCellView else {
                        return
                    }
                    cell.textField?.isEditable = true
                    cell.textField?.delegate = self
                    cell.textField?.stringValue = self.pane.renameText
                    outline.window?.makeFirstResponder(cell.textField)
                    if let editor = cell.textField?.currentEditor() {
                        let name = node.entry.name as NSString
                        let ext = name.pathExtension
                        let suffix = node.entry.isDirectory || ext.isEmpty ? 0 : (ext as NSString).length + 1
                        editor.selectedRange = NSRange(location: 0, length: max(0, name.length - suffix))
                    }
                }
                break
            }
        }

        // MARK: - NSOutlineViewDataSource

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let node = item as? OutlineNode else { return rootNodes.count }
            return node.children?.count ?? 0
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let node = item as? OutlineNode else { return rootNodes[index] }
            return node.children![index]
        }

        private func isCircularSymlink(_ node: OutlineNode, in outlineView: NSOutlineView) -> Bool {
            guard node.entry.isSymlink, node.entry.isDirectory else { return false }
            let target = (node.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? node.entry.url)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            let rootResolved = pane.url.resolvingSymlinksInPath().standardizedFileURL
            if FileService.sameDirectory(target, rootResolved) || FileService.isInside(rootResolved, of: target) {
                return true
            }
            var ancestor = outlineView.parent(forItem: node) as? OutlineNode
            while let currentAncestor = ancestor {
                let ancestorURL = (currentAncestor.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? currentAncestor.entry.url)
                    .resolvingSymlinksInPath()
                    .standardizedFileURL
                if FileService.sameDirectory(target, ancestorURL) || FileService.isInside(ancestorURL, of: target) {
                    return true
                }
                ancestor = outlineView.parent(forItem: currentAncestor) as? OutlineNode
            }
            return false
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            guard pane.searchHits == nil, let node = item as? OutlineNode else { return false }
            guard node.entry.isDirectory else { return false }
            return !isCircularSymlink(node, in: outlineView)
        }

        func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
            guard let node = item as? OutlineNode, node.entry.isDirectory else { return false }
            guard !isCircularSymlink(node, in: outlineView) else { return false }
            if node.children == nil && !node.isLoading {
                loadChildren(for: node, in: outlineView)
            }
            return true
        }

        private func loadChildren(for node: OutlineNode, in outlineView: NSOutlineView) {
            node.isLoading = true
            let folderURL = node.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? node.entry.url
            let showHidden = pane.showHidden
            let sortKey = pane.sortKey
            let ascending = pane.sortAscending
            Task { [weak self, weak outlineView] in
                let loaded: [FileEntry] = await Task.detached(priority: .userInitiated) {
                    let raw = (try? FileService.list(folderURL)) ?? []
                    let filtered = showHidden ? raw : raw.filter { !$0.hidden }
                    return PaneModel.ordered(filtered, foldersFirst: true, key: sortKey, ascending: ascending).0
                }.value
                guard let self, let outlineView else { return }
                node.isLoading = false
                let childNodes = loaded.map { OutlineNode(entry: $0) }
                node.children = childNodes
                for child in childNodes {
                    self.nodesByURL[child.entry.url] = child
                }
                self.pane.registerNestedEntries(loaded)
                outlineView.reloadItem(node, reloadChildren: true)
                self.computeNestedPackageSizes(for: childNodes, in: outlineView)
            }
        }

        private func computeNestedPackageSizes(for nodes: [OutlineNode], in outlineView: NSOutlineView) {
            let pending = nodes.filter { $0.entry.isPackage && $0.entry.size < 0 }
            guard !pending.isEmpty else { return }
            Task { [weak self, weak outlineView] in
                for child in pending {
                    if Task.isCancelled { return }
                    let entry = child.entry
                    let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                    let size = await Task.detached(priority: .utility) {
                        (try? FileService.packageSize(at: target, modified: entry.modified)) ?? 0
                    }.value
                    guard let self, let outlineView, !Task.isCancelled else { return }
                    let updated = FileEntry(
                        url: entry.url,
                        name: entry.name,
                        displayName: entry.displayName,
                        isDirectory: entry.isDirectory,
                        isPackage: entry.isPackage,
                        isSymlink: entry.isSymlink,
                        targetPath: entry.targetPath,
                        size: size,
                        modified: entry.modified,
                        created: entry.created,
                        kind: entry.kind,
                        hidden: entry.hidden,
                        tags: entry.tags
                    )
                    child.entry = updated
                    self.pane.registerNestedEntries([updated])
                    outlineView.reloadItem(child)
                }
            }
        }

        // MARK: - Drag & Drop

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let node = item as? OutlineNode else { return nil }
            let urls: [URL]
            if pane.selection.contains(node.entry.url) {
                urls = pane.selectedEntries.map(\.url)
            } else {
                urls = [node.entry.url]
            }
            return FileDragPasteboardWriter(url: node.entry.url, allURLs: urls)
        }

        private func resolveDropTarget(for item: Any?, in outlineView: NSOutlineView) -> (node: OutlineNode?, folder: URL) {
            if let node = item as? OutlineNode {
                if node.entry.isDirectory {
                    let url = node.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? node.entry.url
                    return (node, url)
                }
                if let parent = outlineView.parent(forItem: node) as? OutlineNode {
                    let url = parent.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? parent.entry.url
                    return (parent, url)
                }
            }
            return (nil, pane.url)
        }

        /// Resolves the drop target directly from the row under the mouse cursor so hovering near
        /// the top/bottom edge of a folder row (where NSOutlineView proposes between-row insertion
        /// with `item == nil`) still accurately targets that folder instead of falling back to root.
        private func resolveDropTarget(from info: NSDraggingInfo, proposedItem item: Any?, in outlineView: NSOutlineView) -> (hoveredNode: OutlineNode?, dropNode: OutlineNode?, folder: URL) {
            let point = outlineView.convert(info.draggingLocation, from: nil)
            let row = outlineView.row(at: point)
            let effectiveItem: Any? = row >= 0 ? outlineView.item(atRow: row) : item
            let hoveredNode = effectiveItem as? OutlineNode
            let (dropNode, folder) = resolveDropTarget(for: effectiveItem, in: outlineView)
            return (hoveredNode, dropNode, folder)
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            validateDrop info: NSDraggingInfo,
            proposedItem item: Any?,
            proposedChildIndex index: Int
        ) -> NSDragOperation {
            let pb = info.draggingPasteboard
            let fileDragType = NSPasteboard.PasteboardType(WorkspaceModel.fileDrag.identifier)
            let proxyType = NSPasteboard.PasteboardType(WorkspaceModel.directoryProxy.identifier)
            let hasInternal = pb.types?.contains(fileDragType) == true
            let hasProxy = pb.types?.contains(proxyType) == true
            let hasFileURL = pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            let hasFilePromise = pb.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
            guard hasInternal || hasProxy || hasFileURL || hasFilePromise else { return [] }

            let (hoveredNode, dropNode, targetFolder) = resolveDropTarget(from: info, proposedItem: item, in: outlineView)

            if hasInternal, let items = pb.pasteboardItems {
                var draggedURLs: [URL] = []
                for pbItem in items {
                    if let data = pbItem.data(forType: fileDragType),
                       let decoded = try? JSONDecoder().decode([URL].self, from: data) {
                        draggedURLs.append(contentsOf: decoded)
                    }
                }
                if !draggedURLs.isEmpty {
                    let isCopy = NSEvent.modifierFlags.contains(.option)
                    if draggedURLs.contains(where: { FileService.sameDirectory($0, targetFolder) }) {
                        cancelSpringLoad()
                        return []
                    }
                    if !isCopy && draggedURLs.allSatisfy({ FileService.sameDirectory($0.deletingLastPathComponent(), targetFolder) }) {
                        cancelSpringLoad()
                        return []
                    }
                }
            }

            if let dropNode {
                outlineView.setDropItem(dropNode, dropChildIndex: NSOutlineViewDropOnItemIndex)
                if let hoveredNode, hoveredNode === dropNode {
                    scheduleSpringLoad(for: dropNode, in: outlineView)
                } else {
                    cancelSpringLoad()
                }
            } else {
                cancelSpringLoad()
                outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
            }

            if hasProxy { return .link }
            if hasInternal {
                return NSEvent.modifierFlags.contains(.option) ? .copy : .move
            }
            return .copy
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            acceptDrop info: NSDraggingInfo,
            item: Any?,
            childIndex index: Int
        ) -> Bool {
            cancelSpringLoad()
            let pb = info.draggingPasteboard
            let fileDragType = NSPasteboard.PasteboardType(WorkspaceModel.fileDrag.identifier)
            let proxyType = NSPasteboard.PasteboardType(WorkspaceModel.directoryProxy.identifier)

            let (_, targetFolder) = resolveDropTarget(for: item, in: outlineView)

            if let data = pb.data(forType: proxyType),
               let urls = try? JSONDecoder().decode([URL].self, from: data),
               let first = urls.first {
                model.focus(pane)
                pane.navigate(first)
                return true
            }

            if let items = pb.pasteboardItems {
                var internalURLs: [URL] = []
                for pbItem in items {
                    if let data = pbItem.data(forType: fileDragType),
                       let decoded = try? JSONDecoder().decode([URL].self, from: data) {
                        internalURLs.append(contentsOf: decoded)
                    }
                }
                if !internalURLs.isEmpty {
                    var seen = Set<URL>()
                    let unique = internalURLs.filter { seen.insert($0.standardizedFileURL).inserted }
                    let op: TransferOp = NSEvent.modifierFlags.contains(.option) ? .copy : .move
                    model.transfer(op: op, sources: unique, dest: targetFolder)
                    return true
                }
            }

            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
               !urls.isEmpty {
                model.transfer(op: .copy, sources: urls, dest: targetFolder)
                return true
            }
            if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
               !receivers.isEmpty {
                model.receiveFilePromises(receivers, into: targetFolder)
                return true
            }
            return false
        }

        func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            cancelSpringLoad()
        }

        private func scheduleSpringLoad(for node: OutlineNode, in outlineView: NSOutlineView) {
            let targetURL = node.entry.targetPath.map { URL(fileURLWithPath: $0) } ?? node.entry.url
            guard springLoadURL != targetURL else { return }
            cancelSpringLoad()
            springLoadURL = targetURL
            let work = DispatchWorkItem { [weak self, weak outlineView] in
                guard let self, let outlineView, self.springLoadURL == targetURL else { return }
                self.springLoadURL = nil
                self.springLoadWork = nil
                if !outlineView.isItemExpanded(node) {
                    if node.children == nil && !node.isLoading {
                        self.loadChildren(for: node, in: outlineView)
                    }
                    outlineView.expandItem(node)
                }
            }
            springLoadWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
        }

        private func cancelSpringLoad() {
            springLoadWork?.cancel()
            springLoadWork = nil
            springLoadURL = nil
        }

        // MARK: - NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let tableColumn, let node = item as? OutlineNode else { return nil }
            let entry = node.entry
            let isCut = lastCutSet.contains(entry.url)

            if tableColumn.identifier == Self.colName {
                let cellID = NSUserInterfaceItemIdentifier("FileNameCell")
                let cell = (outlineView.makeView(withIdentifier: cellID, owner: self) as? FileNameCellView)
                    ?? FileNameCellView(identifier: cellID)
                cell.configure(entry: entry, iconSize: CGFloat(pane.iconSize), isCut: isCut)
                return cell
            }

            let cellID = NSUserInterfaceItemIdentifier("FileTextCell")
            let cell = (outlineView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
                let v = NSTableCellView()
                v.identifier = cellID
                let tf = NSTextField(labelWithString: "")
                tf.lineBreakMode = .byTruncatingMiddle
                tf.translatesAutoresizingMaskIntoConstraints = false
                v.addSubview(tf)
                v.textField = tf
                NSLayoutConstraint.activate([
                    tf.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 4),
                    tf.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -4),
                    tf.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                ])
                return v
            }()

            guard let tf = cell.textField else { return cell }
            tf.alphaValue = isCut ? 0.4 : 1.0

            switch tableColumn.identifier {
            case Self.colPath:
                tf.stringValue = entry.url.path
                tf.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                tf.textColor = .controlAccentColor
                tf.alignment = .left
            case Self.colModified:
                tf.stringValue = entry.modified == .distantPast ? "—" : Self.dateFormatter.string(from: entry.modified)
                tf.font = .systemFont(ofSize: 12)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .left
            case Self.colCreated:
                tf.stringValue = entry.created == .distantPast ? "—" : Self.dateFormatter.string(from: entry.created)
                tf.font = .systemFont(ofSize: 12)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .left
            case Self.colSize:
                if entry.isDirectory && entry.targetPath == nil {
                    tf.stringValue = (pane.calculateFolderSizes && entry.size >= 0)
                        ? FileService.formatBytes(entry.size)
                        : L("目录")
                } else if (entry.isPackage || entry.isDirectory) && entry.size < 0 {
                    tf.stringValue = "—"
                } else {
                    tf.stringValue = FileService.formatBytes(entry.size)
                }
                tf.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .right
            case Self.colKind:
                tf.stringValue = entry.kind
                tf.font = .systemFont(ofSize: 12)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .left
            default:
                tf.stringValue = ""
            }
            return cell
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let outline = outlineView else { return }
            model.focus(index)
            var nextSelection: Set<URL> = []
            for row in outline.selectedRowIndexes {
                if let node = outline.item(atRow: row) as? OutlineNode {
                    nextSelection.insert(node.entry.url)
                }
            }
            if pane.selection != nextSelection {
                pane.selection = nextSelection
            }
        }

        func outlineView(_ outlineView: NSOutlineView, didClick tableColumn: NSTableColumn) {
            guard let key = tableColumn.sortDescriptorPrototype?.key else { return }
            model.focus(index)
            if pane.sortKey == key {
                pane.sortAscending.toggle()
            } else {
                pane.sortKey = key
                pane.sortAscending = true
            }
        }

        func outlineViewColumnDidResize(_ notification: Notification) {
            guard !isUpdatingColumns,
                  let col = notification.userInfo?["NSTableColumn"] as? NSTableColumn else { return }
            if col.identifier == Self.colModified {
                pane.dateColumnWidth = Double(col.width)
            } else if col.identifier == Self.colSize {
                pane.sizeColumnWidth = Double(col.width)
            }
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let outline = outlineView else { return }
            if pane.renaming != nil {
                activeRenamingURL = nil
                pane.renaming = nil
            }
            let row = outline.clickedRow
            guard row >= 0, let node = outline.item(atRow: row) as? OutlineNode else { return }
            model.open(node.entry, in: pane)
        }

        // MARK: - Inline Rename (NSTextFieldDelegate)

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                pane.renameText = textView.string
                activeRenamingURL = nil
                (control as? NSTextField)?.isEditable = false
                model.focus(pane)
                model.commitRename()
                outlineView?.window?.makeFirstResponder(outlineView)
                return true
            }
            if commandSelector == #selector(NSResponder.insertTab(_:)) || commandSelector == #selector(NSResponder.insertBacktab(_:)) {
                let delta = commandSelector == #selector(NSResponder.insertBacktab(_:)) ? -1 : 1
                pane.renameText = textView.string
                activeRenamingURL = nil
                (control as? NSTextField)?.isEditable = false
                model.focus(pane)
                model.commitRenameAndAdvance(by: delta)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                activeRenamingURL = nil
                (control as? NSTextField)?.isEditable = false
                pane.renaming = nil
                outlineView?.reloadData()
                outlineView?.window?.makeFirstResponder(outlineView)
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            tf.isEditable = false
            if pane.renaming != nil {
                activeRenamingURL = nil
                pane.renaming = nil
                outlineView?.reloadData()
            }
        }

        // MARK: - Context Menus (Row + Column Header)

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            if menu.title == "columns" {
                for column in ListColumn.allCases {
                    let item = NSMenuItem(title: column.title, action: #selector(toggleColumn(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = column.rawValue
                    item.state = pane.visibleColumns.contains(column) ? .on : .off
                    menu.addItem(item)
                }
                return
            }

            guard let outline = outlineView else { return }
            if pane.renaming != nil {
                activeRenamingURL = nil
                pane.renaming = nil
            }
            let row = outline.clickedRow
            guard row >= 0, let node = outline.item(atRow: row) as? OutlineNode else {
                menu.addItem(makeItem(L("新建文件夹"), action: #selector(ctxNewFolder)))
                menu.addItem(makeItem(L("新建文件"), action: #selector(ctxNewFile)))
                let templateMenuItem = NSMenuItem(title: L("从模板新建", "New From Template"), action: nil, keyEquivalent: "")
                let templateSub = NSMenu()
                for template in FileService.FileTemplate.allCases {
                    templateSub.addItem(makeItem(template.title, action: #selector(ctxNewFromTemplate(_:)), object: template))
                }
                templateMenuItem.submenu = templateSub
                menu.addItem(templateMenuItem)
                menu.addItem(.separator())
                let pasteItem = makeItem(L("粘贴项目", "Paste Item"), action: #selector(ctxPaste))
                pasteItem.isEnabled = model.hasClipboardPasteableContent
                menu.addItem(pasteItem)
                let moveItem = makeItem(L("将项目移动到此处", "Move Item Here"), action: #selector(ctxPasteMove))
                moveItem.isEnabled = model.hasClipboardFiles
                menu.addItem(moveItem)
                menu.addItem(.separator())
                menu.addItem(makeItem(L("显示视图选项"), action: #selector(ctxViewOptions)))
                menu.addItem(makeItem(L("在终端中打开"), action: #selector(ctxOpenTerminalHere)))
                return
            }

            let entry = node.entry
            if !pane.selection.contains(entry.url) {
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                pane.selection = [entry.url]
            }
            model.focus(index)

            menu.addItem(makeItem(L("打开"), action: #selector(ctxOpen(_:)), object: entry))
            if entry.isDirectory {
                menu.addItem(makeItem(L("在新标签页中打开"), action: #selector(ctxOpenInNewTab(_:)), object: entry))
            }
            if entry.isPackage {
                menu.addItem(makeItem(L("显示包内容"), action: #selector(ctxShowPackageContents(_:)), object: entry))
            }
            if !entry.isDirectory && !entry.isPackage {
                let apps = model.applications(for: entry.url)
                if !apps.isEmpty {
                    let openWithItem = NSMenuItem(title: L("打开方式"), action: nil, keyEquivalent: "")
                    let sub = NSMenu()
                    for appURL in apps {
                        sub.addItem(makeItem(appURL.deletingPathExtension().lastPathComponent, action: #selector(ctxOpenWith(_:)), object: appURL))
                    }
                    openWithItem.submenu = sub
                    menu.addItem(openWithItem)
                }
            }
            if pane.searchHits != nil {
                menu.addItem(makeItem(L("在所在文件夹中显示"), action: #selector(ctxReveal(_:)), object: entry.url))
            }
            menu.addItem(makeItem(L("拷贝", "Copy"), action: #selector(ctxCopy)))
            menu.addItem(makeItem(L("复制副本"), action: #selector(ctxDuplicate)))
            menu.addItem(makeItem(L("制作替身"), action: #selector(ctxMakeSymlink)))
            menu.addItem(makeItem(L("压缩为 ZIP"), action: #selector(ctxCompress)))
            menu.addItem(makeItem(L("加密压缩为 ZIP…", "Compress with Password…"), action: #selector(ctxCompressEncrypted)))
            if FileService.isExtractableArchive(entry.url) {
                menu.addItem(makeItem(L("浏览归档内容…"), action: #selector(ctxBrowseArchive(_:)), object: entry.url))
                menu.addItem(makeItem(L("解压到此位置"), action: #selector(ctxExtract(_:)), object: entry.url))
            }

            let targetURLs = pane.selection.contains(entry.url) && !pane.selection.isEmpty
                ? Array(pane.selection)
                : [entry.url]
            menu.addItem(.separator())
            let tagMenuItem = NSMenuItem(title: L("标签"), action: nil, keyEquivalent: "")
            let tagSub = NSMenu()
            for color in TagColor.allCases {
                let title = L(color.displayName)
                let item = makeItem(
                    title,
                    action: #selector(ctxToggleTag(_:)),
                    object: (color, targetURLs)
                )
                item.attributedTitle = TagColorSwatch.attributedMenuTitle(for: color, title: title)
                if entry.tags.contains(where: { $0.matchesStandardColor(color) }) {
                    item.state = .on
                }
                tagSub.addItem(item)
            }
            tagSub.addItem(.separator())
            tagSub.addItem(makeItem(L("编辑标签…"), action: #selector(ctxEditTags(_:)), object: targetURLs))
            tagMenuItem.submenu = tagSub
            menu.addItem(tagMenuItem)

            menu.addItem(makeItem(L("复制路径"), action: #selector(ctxCopyPaths)))
            menu.addItem(makeItem(L("复制为 URL"), action: #selector(ctxCopyURLs)))
            menu.addItem(makeItem(L("加入暂存篮"), action: #selector(ctxAddToDropStack(_:)), object: targetURLs))
            if model.paneCount > 1 {
                menu.addItem(makeItem(L("复制到另一栏"), action: #selector(ctxCopyToOther)))
                menu.addItem(makeItem(L("移动到另一栏"), action: #selector(ctxMoveToOther)))
            }

            menu.addItem(.separator())
            menu.addItem(makeItem(L("快速查看"), action: #selector(ctxQuickLook)))
            menu.addItem(makeItem(L("显示简介", "Get Info"), action: #selector(ctxShowInspector)))
            if pane.selection.count >= 2 {
                menu.addItem(makeItem(L("批量重命名…"), action: #selector(ctxBatchRename)))
            } else {
                menu.addItem(makeItem(L("重新命名"), action: #selector(ctxRename(_:)), object: entry))
            }
            menu.addItem(makeItem(L("新建文件"), action: #selector(ctxNewFile)))
            let editorName = AppPreferences.shared.preferredEditor.displayName
            menu.addItem(makeItem(L("用 \(editorName) 打开", "Open in \(editorName)"), action: #selector(ctxOpenInEditor(_:)), object: entry))
            menu.addItem(makeItem(L("在终端中打开"), action: #selector(ctxOpenTerminal(_:)), object: entry))
            menu.addItem(makeItem(L("移到废纸篓"), action: #selector(ctxTrash)))
        }

        private func makeItem(_ title: String, action: Selector, object: Any? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = object
            return item
        }

        @objc private func toggleColumn(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String, let col = ListColumn(rawValue: raw) else { return }
            if pane.visibleColumns.contains(col) {
                pane.visibleColumns.remove(col)
            } else {
                pane.visibleColumns.insert(col)
            }
        }

        @objc private func ctxOpen(_ sender: NSMenuItem) {
            if let entry = sender.representedObject as? FileEntry { model.open(entry, in: pane) }
        }
        @objc private func ctxOpenInNewTab(_ sender: NSMenuItem) {
            if let entry = sender.representedObject as? FileEntry {
                let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                model.openInNewTab(target, in: pane)
            }
        }
        @objc private func ctxShowPackageContents(_ sender: NSMenuItem) {
            if let entry = sender.representedObject as? FileEntry {
                let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                model.focus(pane)
                pane.navigate(target)
            }
        }
        @objc private func ctxOpenWith(_ sender: NSMenuItem) {
            if let appURL = sender.representedObject as? URL {
                model.open(pane.selectedEntries.map(\.url), withApplication: appURL)
            }
        }
        @objc private func ctxReveal(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { model.reveal(url) }
        }
        @objc private func ctxCopy() { model.copySelection() }
        @objc private func ctxPaste() { model.focus(pane); model.paste() }
        @objc private func ctxPasteMove() { model.focus(pane); model.pasteMove() }
        @objc private func ctxViewOptions() { model.focus(pane); model.showViewOptions = true }
        @objc private func ctxShowInspector() { model.focus(pane); model.showInspector = true; model.save() }
        @objc private func ctxDuplicate() { model.duplicateSelection() }
        @objc private func ctxMakeSymlink() { model.makeSymlinkSelection() }
        @objc private func ctxCompress() { model.compressSelection() }
        @objc private func ctxCompressEncrypted() { model.requestEncryptedCompressSelection() }
        @objc private func ctxNewFromTemplate(_ sender: NSMenuItem) {
            if let template = sender.representedObject as? FileService.FileTemplate {
                model.focus(pane)
                model.createFromTemplate(template)
            }
        }
        @objc private func ctxBrowseArchive(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { model.browseArchive(url) }
        }
        @objc private func ctxExtract(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { model.extractArchive(url) }
        }
        @objc private func ctxToggleTag(_ sender: NSMenuItem) {
            if let (color, urls) = sender.representedObject as? (TagColor, [URL]) {
                model.toggleQuickTag(color, on: urls)
            }
        }
        @objc private func ctxEditTags(_ sender: NSMenuItem) {
            let urls = sender.representedObject as? [URL]
            model.editTags(for: urls)
        }
        @objc private func ctxCopyPaths() { model.copyPaths() }
        @objc private func ctxCopyURLs() { model.copyPaths(asURL: true) }
        @objc private func ctxAddToDropStack(_ sender: NSMenuItem) {
            if let urls = sender.representedObject as? [URL] {
                model.addToDropStack(urls)
            }
        }
        @objc private func ctxCopyToOther() { model.sendToOther(.copy) }
        @objc private func ctxMoveToOther() { model.sendToOther(.move) }
        @objc private func ctxQuickLook() {
            let urls = pane.selectedEntries.map(\.url)
            if !urls.isEmpty { model.preview(urls) }
        }
        @objc private func ctxBatchRename() { model.startBatchRename() }
        @objc private func ctxRename(_ sender: NSMenuItem) {
            guard let entry = sender.representedObject as? FileEntry else { return }
            pane.renameText = entry.name
            pane.renaming = entry.url
        }
        @objc private func ctxNewFolder() { model.create(folder: true) }
        @objc private func ctxNewFile() { model.create(folder: false) }
        @objc private func ctxOpenInEditor(_ sender: NSMenuItem) {
            if let entry = sender.representedObject as? FileEntry {
                let urls = pane.selection.contains(entry.url) && pane.selection.count > 1
                    ? pane.selectedEntries.map(\.url)
                    : [entry.url]
                model.openInPreferredEditor(urls)
            }
        }
        @objc private func ctxOpenTerminal(_ sender: NSMenuItem) {
            if let entry = sender.representedObject as? FileEntry {
                model.openTerminal(at: entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent())
            }
        }
        @objc private func ctxOpenTerminalHere() { model.openTerminal(at: pane.url) }
        @objc private func ctxTrash() { model.trashSelection() }

        func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
            ThemedTableRowView()
        }
    }
}

final class ThemedTableRowView: NSTableRowView {
    override func drawBackground(in dirtyRect: NSRect) {
        let prefs = AppPreferences.shared
        guard let baseColor = prefs.resolvedPaneNSColor else {
            super.drawBackground(in: dirtyRect)
            return
        }
        let rowColor: NSColor
        if prefs.alternatingRows,
           let outline = superview as? NSOutlineView,
           outline.row(for: self) % 2 == 1,
           let altColor = prefs.resolvedAlternatingRowNSColor {
            rowColor = altColor
        } else {
            rowColor = baseColor
        }
        rowColor.setFill()
        dirtyRect.fill()
    }
}

final class FileOutlineView: NSOutlineView {
    var onFocus: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onFocus?()
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onFocus?()
        super.rightMouseDown(with: event)
    }
}

@MainActor
private final class FileNameCellView: NSTableCellView {
    private let iconImageView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let tagsStack = NSStackView()
    private var iconWidthConstraint: NSLayoutConstraint!
    private var iconHeightConstraint: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier

        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.translatesAutoresizingMaskIntoConstraints = false

        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.font = .systemFont(ofSize: 13)
        nameField.isEditable = false
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        tagsStack.orientation = .horizontal
        tagsStack.spacing = 3
        tagsStack.alignment = .centerY
        tagsStack.translatesAutoresizingMaskIntoConstraints = false
        tagsStack.setContentHuggingPriority(.required, for: .horizontal)
        tagsStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconImageView)
        addSubview(nameField)
        addSubview(tagsStack)
        self.imageView = iconImageView
        self.textField = nameField

        iconWidthConstraint = iconImageView.widthAnchor.constraint(equalToConstant: 18)
        iconHeightConstraint = iconImageView.heightAnchor.constraint(equalToConstant: 18)

        NSLayoutConstraint.activate([
            iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWidthConstraint,
            iconHeightConstraint,

            nameField.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 6),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),

            tagsStack.leadingAnchor.constraint(greaterThanOrEqualTo: nameField.trailingAnchor, constant: 6),
            tagsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            tagsStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func updateIconSize(_ iconSize: CGFloat) {
        iconWidthConstraint.constant = iconSize
        iconHeightConstraint.constant = iconSize
    }

    func configure(entry: FileEntry, iconSize: CGFloat, isCut: Bool) {
        iconWidthConstraint.constant = iconSize
        iconHeightConstraint.constant = iconSize
        iconImageView.image = fileIcon(for: entry)
        if !nameField.isEditable {
            nameField.stringValue = entry.displayName
        }
        toolTip = entry.url.path
        alphaValue = isCut ? 0.4 : 1.0

        for view in tagsStack.arrangedSubviews {
            tagsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if entry.iCloudStatus == .notDownloaded,
           let cloudSymbol = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "iCloud") {
            let cloudView = NSImageView(image: cloudSymbol)
            cloudView.contentTintColor = .secondaryLabelColor
            cloudView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                cloudView.widthAnchor.constraint(equalToConstant: 14),
                cloudView.heightAnchor.constraint(equalToConstant: 12),
            ])
            cloudView.toolTip = L("仅保存在 iCloud（打开以下载）", "Stored in iCloud (open to download)")
            tagsStack.addArrangedSubview(cloudView)
        }
        for tag in entry.tags.prefix(3) {
            let dot = NSImageView(image: TagColorSwatch.image(for: tag.color, diameter: 10))
            dot.imageScaling = .scaleProportionallyDown
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 10),
                dot.heightAnchor.constraint(equalToConstant: 10),
            ])
            dot.toolTip = tag.name
            tagsStack.addArrangedSubview(dot)
        }
    }
}

private final class FileDragPasteboardWriter: NSObject, NSPasteboardWriting {
    private static let legacyFilenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    private static let internalDragType = NSPasteboard.PasteboardType("app.xfinder.file-drag")

    private let url: NSURL
    private let allURLs: [URL]

    init(url: URL, allURLs: [URL]) {
        self.url = url as NSURL
        self.allURLs = allURLs
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        var types = url.writableTypes(for: pasteboard)
        if !types.contains(Self.legacyFilenamesType) {
            types.append(Self.legacyFilenamesType)
        }
        if !types.contains(Self.internalDragType) {
            types.append(Self.internalDragType)
        }
        return types
    }

    func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        if type == Self.legacyFilenamesType || type == Self.internalDragType {
            return []
        }
        return url.writingOptions(forType: type, pasteboard: pasteboard)
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if type == Self.internalDragType {
            return try? JSONEncoder().encode(allURLs)
        }
        if type == Self.legacyFilenamesType {
            return allURLs.map(\.path)
        }
        return url.pasteboardPropertyList(forType: type)
    }
}
