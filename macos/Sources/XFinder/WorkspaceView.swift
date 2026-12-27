import AppKit
import SwiftTerm
import SwiftUI

@MainActor
struct WorkspaceView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var about = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var drawerMaximized = false
    @AppStorage("xfinder.bottomDrawerHeight") private var drawerHeight: Double = 220
    @State private var savedDrawerHeight: Double = 220
    @State private var dragStartDrawerHeight: Double? = nil
    @State private var workspaceAreaHeight: Double = 640
    @State private var isHoveringResizeHandle = false

    private var maxDrawerHeight: Double {
        let chrome = (model.showStatus ? 26.0 : 0.0)
            + (model.showDropStack ? 36.0 : 0.0)
            + (model.transferLabel != nil ? 34.0 : 0.0)
        let available = max(360.0, workspaceAreaHeight - chrome)
        return max(130.0, min(available - 240.0, available * 0.68))
    }

    private var clampedDrawerHeight: Double {
        min(max(130.0, drawerHeight), maxDrawerHeight)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 160, ideal: 240, max: 380)
        } detail: {
            detailContent
        }
        .onAppear {
            columnVisibility = model.showSidebar ? .all : .detailOnly
        }
        .onDisappear {
            model.terminalStore.terminateAll()
        }
        .onChange(of: model.showSidebar) { show in
            let desired: NavigationSplitViewVisibility = show ? .all : .detailOnly
            if columnVisibility != desired {
                columnVisibility = desired
            }
        }
        .onChange(of: columnVisibility) { vis in
            let isShown = vis != .detailOnly
            if model.showSidebar != isShown {
                model.showSidebar = isShown
            }
        }
        .toolbar(id: "xfinder.main.toolbar") {
            ToolbarItem(id: "navigation", placement: .navigation) {
                HStack(spacing: 2) {
                    Button {
                        model.current.back()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.current.canBack)
                    .help(L("后退") + " (⌘[)")
                    .accessibilityLabel(L("后退"))

                    Button {
                        model.current.forward()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.current.canForward)
                    .help(L("前进") + " (⌘])")
                    .accessibilityLabel(L("前进"))
                }
            }

            ToolbarItem(id: "spacer", placement: .automatic) {
                Spacer()
            }

            ToolbarItem(id: "viewModes", placement: .primaryAction) {
                Picker(L("视图"), selection: Binding(
                    get: { model.current.view },
                    set: { model.current.view = $0 }
                )) {
                    Label(L("作为图标"), systemImage: "square.grid.2x2")
                        .help(L("作为图标") + " (⌘1)")
                        .tag("icon")
                    Label(L("作为列表"), systemImage: "list.bullet")
                        .help(L("作为列表") + " (⌘2)")
                        .tag("list")
                    Label(L("作为分栏"), systemImage: "rectangle.split.3x1")
                        .help(L("作为分栏") + " (⌘3)")
                        .tag("column")
                    Label(L("作为画廊"), systemImage: "squares.below.rectangle")
                        .help(L("作为画廊") + " (⌘4)")
                        .tag("gallery")
                }
                .pickerStyle(.segmented)
            }

            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }

            ToolbarItem(id: "history", placement: .primaryAction) {
                HStack(spacing: 2) {
                    Button {
                        model.undoLastAction()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.undoStack.canUndo)
                    .help("\(model.undoStack.undoTitle) (⌘Z)")
                    .accessibilityLabel(L("撤销"))

                    Button {
                        model.redoLastAction()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.undoStack.canRedo)
                    .help("\(model.undoStack.redoTitle) (⇧⌘Z)")
                    .accessibilityLabel(L("重做"))
                }
            }

            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }

            ToolbarItem(id: "showHidden", placement: .primaryAction) {
                Button {
                    model.current.showHidden.toggle()
                } label: {
                    Label(
                        L("隐藏文件", "Hidden"),
                        systemImage: model.current.showHidden ? "eye" : "eye.slash"
                    )
                }
                .help((model.current.showHidden ? L("隐藏隐藏文件") : L("显示隐藏文件")) + " (⇧⌘.)")
            }

            ToolbarItem(id: "tags", placement: .primaryAction) {
                Button {
                    model.editTags()
                } label: {
                    Label(L("标签"), systemImage: "tag")
                }
                .help(L("标签"))
            }

            ToolbarItem(id: "share", placement: .primaryAction) {
                Button {
                    WindowToolbar.shareSelection(for: model)
                } label: {
                    Label(L("共享"), systemImage: "square.and.arrow.up")
                }
                .help(L("共享"))
            }

            ToolbarItem(id: "actions", placement: .primaryAction) {
                Menu {
                    Button(L("复制到另一栏")) { model.sendToOther(.copy) }
                        .disabled(model.paneCount <= 1)
                    Button(L("移动到另一栏")) { model.sendToOther(.move) }
                        .disabled(model.paneCount <= 1)
                    Button(L("比较目录")) { model.compareOther() }
                        .disabled(model.paneCount <= 1)
                    Toggle(L("同步浏览"), isOn: Binding(
                        get: { model.syncBrowsing },
                        set: { _ in model.toggleSyncBrowsing() }
                    ))
                    .disabled(model.paneCount <= 1)
                    Button(model.splitOrientation == .vertical ? L("切换为上下分栏") : L("切换为左右分栏")) {
                        model.toggleSplitOrientation()
                    }
                    .disabled(model.paneCount <= 1)
                    Button(L("克隆当前栏")) { model.cloneCurrentPane() }
                    Divider()
                    Button(L("分析目录占用空间…")) { model.analyzeDiskUsage() }
                    Button(L("查找重复文件…", "Find Duplicate Files…")) { model.findDuplicates() }
                    Button(L("工作区预设…")) { model.showWorkspacePresets = true }
                    Button(model.showDropStack ? L("隐藏暂存篮") : L("显示暂存篮")) {
                        model.showDropStack.toggle()
                        model.save()
                    }
                    Button(L("活动日志…")) { model.showActivityLog = true }
                    Divider()
                    Button(L("刷新目录")) { model.reloadAll() }
                } label: {
                    Label(L("操作"), systemImage: "ellipsis.circle")
                }
                .help(L("操作"))
            }

            ToolbarItem(id: "addPane", placement: .primaryAction) {
                Button {
                    model.addPane()
                } label: {
                    Label(L("新增栏", "New Pane"), systemImage: "rectangle.split.2x1")
                }
                .help(L("新增目录栏"))
            }

            ToolbarItem(id: "bottomDrawer", placement: .primaryAction) {
                Button {
                    if !model.showBottomDrawer {
                        model.bottomDrawerModule = AppPreferences.shared.defaultBottomDrawerModule
                    }
                    model.showBottomDrawer.toggle()
                    model.save()
                } label: {
                    Label(
                        L("底部终端", "Bottom Drawer"),
                        systemImage: model.showBottomDrawer ? "rectangle.bottomhalf.inset.filled" : "dock.rectangle"
                    )
                    .foregroundStyle(model.showBottomDrawer ? Color.accentColor : Color.primary)
                }
                .help((model.showBottomDrawer ? L("隐藏底部抽屉", "Hide Bottom Drawer") : L("显示底部抽屉（终端）", "Show Bottom Drawer (Terminal)")) + " (⌃`)")
            }

            ToolbarItem(id: "inspector", placement: .primaryAction) {
                Button {
                    model.showInspector.toggle()
                    model.save()
                } label: {
                    Label(
                        L("检查器", "Inspector"),
                        systemImage: model.showInspector ? "rectangle.righthalf.inset.filled" : "sidebar.right"
                    )
                    .foregroundStyle(model.showInspector ? Color.accentColor : Color.primary)
                }
                .help((model.showInspector ? L("隐藏检查器") : L("显示检查器")) + " (⌘I)")
            }
        }
        .modifier(HideToolbarTitleModifier())
        .background {
            QuickLookPreviewHost(item: $model.previewItem, items: model.previewURLs)
                .frame(width: 0, height: 0)
        }
        .background(WindowKeys(handler: handleKey, onResign: model.rememberLastWindow).frame(width: 0, height: 0))
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.82), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.bottom, 36)
                    .allowsHitTesting(false)
            }
        }
        .background(WindowToolbar(model: model).frame(width: 0, height: 0))
        .sheet(isPresented: $model.showViewOptions) { ViewOptions(pane: model.current) }
        .sheet(item: $model.tagEdit) { TagsSheet(request: $0) }
        .sheet(item: $model.batchRename) { BatchRenameSheet(request: $0) }
        .sheet(item: $model.comparison) { DirectoryComparison(request: $0) }
        .sheet(item: $model.conflict) { ConflictSheet(request: $0) }
        .sheet(item: $model.transferTarget) { TransferTargetSheet(request: $0) }
        .sheet(isPresented: $model.showPaths) { PathsSheet(pane: model.current) }
        .sheet(isPresented: $model.showQuickOpen) { QuickOpenSheet() }
        .sheet(isPresented: $model.showActivityLog) { ActivityLogSheet() }
        .sheet(isPresented: $model.showWorkspacePresets) { WorkspacePresetsSheet() }
        .sheet(item: $model.diskUsageRequest) { DiskUsageSheet(initialRoot: $0.root) }
        .sheet(item: $model.duplicateRequest) { DuplicateFinderSheet(root: $0.root) }
        .sheet(item: $model.archiveBrowseRequest) { ArchiveBrowserSheet(archiveURL: $0.url) }
        .sheet(item: $model.encryptedZipRequest) { EncryptedZipSheet(request: $0) }
        .sheet(isPresented: $about) { ShortcutsSheet() }
        .onReceive(NotificationCenter.default.publisher(for: .xfinderAbout)) { note in
            if note.object as? WorkspaceModel === model { about = true }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            model.refreshPlaces()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            model.reloadAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xfinderFilesChanged)) { note in
            if let folders = note.userInfo?["folders"] as? [URL] { model.reloadAffected(folders) }
        }
    }

    private var detailContent: some View {
        let maxAllowed = maxDrawerHeight
        let clampedHeight = clampedDrawerHeight
        let isFullDrawer = model.showBottomDrawer && drawerMaximized

        return VStack(spacing: 0) {
            HSplitView {
                VStack(spacing: 0) {
                    if !isFullDrawer {
                        directoryPanes
                            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    }

                    if model.showBottomDrawer {
                        if !drawerMaximized {
                            Rectangle()
                                .fill(Color.clear)
                                .frame(height: 5)
                                .contentShape(Rectangle())
                                .onHover { hovering in
                                    if hovering, !isHoveringResizeHandle {
                                        isHoveringResizeHandle = true
                                        NSCursor.resizeUpDown.push()
                                    } else if !hovering, isHoveringResizeHandle {
                                        isHoveringResizeHandle = false
                                        NSCursor.pop()
                                    }
                                }
                                .onDisappear {
                                    if isHoveringResizeHandle {
                                        isHoveringResizeHandle = false
                                        NSCursor.pop()
                                    }
                                }
                                .gesture(
                                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                        .onChanged { value in
                                            if dragStartDrawerHeight == nil {
                                                dragStartDrawerHeight = clampedHeight
                                            }
                                            let base = dragStartDrawerHeight ?? clampedHeight
                                            let next = base - Double(value.translation.height)
                                            drawerHeight = min(max(130.0, next), maxAllowed)
                                        }
                                        .onEnded { _ in
                                            dragStartDrawerHeight = nil
                                        }
                                )
                        }

                        BottomDrawerView(
                            activePane: model.current,
                            terminalStore: model.terminalStore,
                            isMaximized: $drawerMaximized
                        )
                        .frame(height: drawerMaximized ? nil : CGFloat(clampedHeight))
                        .frame(maxWidth: .infinity, maxHeight: drawerMaximized ? .infinity : nil)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

                if model.showInspector {
                    RightPanelView(pane: model.current)
                        .frame(minWidth: 220, idealWidth: 270, maxWidth: 420, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .onChange(of: drawerMaximized) { maximized in
                if maximized {
                    savedDrawerHeight = drawerHeight
                } else {
                    drawerHeight = savedDrawerHeight
                }
            }
            .onChange(of: model.showBottomDrawer) { shown in
                if !shown, drawerMaximized {
                    drawerMaximized = false
                }
            }
            if let transfer = model.transferLabel {
                HStack(spacing: 8) {
                    if let progress = model.transferProgress, progress.total > 1 {
                        ProgressView(value: Double(progress.completed), total: Double(progress.total))
                            .frame(width: 110)
                            .controlSize(.small)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(transfer).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button(L("取消")) { model.cancelTransfer() }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
                .padding(8)
                .background(.bar)
            }
            if model.showDropStack {
                DropStackBar(store: model.dropStack)
            }
            if model.showStatus { StatusBar(pane: model.current) }
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { workspaceAreaHeight = Double(geo.size.height) }
                    .onChange(of: geo.size.height) { workspaceAreaHeight = Double($0) }
            }
        )
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .windowBackgroundColor))
        .tint(prefs.theme.accentOverride)
    }

    @ViewBuilder
    private var directoryPanes: some View {
        if model.splitOrientation == .horizontal && model.paneCount > 1 {
            VSplitView {
                ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                    PaneView(pane: pane, index: index)
                        .frame(maxWidth: .infinity, minHeight: 180, idealHeight: 320, maxHeight: .infinity)
                }
            }
        } else {
            horizontalPanes
        }
    }

    @ViewBuilder
    private var horizontalPanes: some View {
        if model.paneCount == 1, let onlyPane = model.visiblePanes.first {
            PaneView(pane: onlyPane, index: 0)
                .frame(minWidth: 265, maxWidth: .infinity, maxHeight: .infinity)
        } else if model.paneCount <= 3 {
            // Native HSplitView without GeometryReader/ScrollView wrapper:
            // avoids per-frame SwiftUI subtree rebuilds during window zoom/resize.
            HSplitView {
                ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                    PaneView(pane: pane, index: index)
                        .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            GeometryReader { geometry in
                let minimum = CGFloat(model.paneCount * 265 + max(0, model.paneCount - 1))
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        HSplitView {
                            ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                                PaneView(pane: pane, index: index)
                                    .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(width: max(minimum, geometry.size.width), height: geometry.size.height)
                        .overlay {
                            if minimum > geometry.size.width {
                                HStack(spacing: 1) {
                                    ForEach(model.panes) { pane in
                                        Color.clear.frame(width: 265).id(pane.id)
                                    }
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                    }
                    .onChange(of: model.current.id) { id in
                        if minimum > geometry.size.width { scroll.scrollTo(id) }
                    }
                }
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard model.conflict == nil, model.transferTarget == nil, model.comparison == nil, model.tagEdit == nil, model.batchRename == nil, !model.showPaths, !model.showViewOptions, !model.showQuickOpen, !model.showActivityLog,
              !model.showWorkspacePresets, !about, model.diskUsageRequest == nil, model.duplicateRequest == nil, model.archiveBrowseRequest == nil else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .control, event.charactersIgnoringModifiers == "`" {
            if !model.showBottomDrawer {
                model.bottomDrawerModule = AppPreferences.shared.defaultBottomDrawerModule
            }
            model.showBottomDrawer.toggle()
            model.save()
            return nil
        }
        // ⌃⌘V: Open right panel on Clipboard History and focus search box.
        if flags == [.command, .control], event.charactersIgnoringModifiers?.lowercased() == "v" {
            model.showInspector = true
            model.rightPanelModule = .clipboard
            model.save()
            ClipboardHistoryStore.shared.focusSearchTrigger += 1
            return nil
        }
        // ⌥⌘1 ~ ⌥⌘9: Jump directly to terminal tab 1..9 (works from both file panes and terminal).
        let digitKeyCodes: [UInt16: Int] = [
            18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8
        ]
        if flags == [.command, .option], let tabIndex = digitKeyCodes[event.keyCode] {
            if !model.showBottomDrawer {
                model.showBottomDrawer = true
                model.save()
            }
            if model.bottomDrawerModule != .terminal {
                model.bottomDrawerModule = .terminal
                model.save()
            }
            model.terminalStore.ensureInitialSession(at: model.current.url)
            if model.terminalStore.sessions.indices.contains(tabIndex) {
                model.terminalStore.selectSession(model.terminalStore.sessions[tabIndex].id)
            }
            return nil
        }
        if let terminal = NSApp.keyWindow?.firstResponder as? LocalProcessTerminalView {
            if event.keyCode == 48 {
                if flags.isEmpty {
                    terminal.send(txt: "\t")
                    return nil
                }
                if flags == .shift {
                    terminal.send(txt: "\u{1B}[Z")
                    return nil
                }
            }
            if flags == .command {
                let key = event.charactersIgnoringModifiers?.lowercased()
                switch key {
                case "v":
                    let pb = NSPasteboard.general
                    let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
                        .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
                    if !fileURLs.isEmpty {
                        terminal.send(txt: TerminalSession.formattedPathsForPaste(fileURLs))
                        return nil
                    }
                case "k":
                    model.terminalStore.focusedSession?.clearScreen()
                    return nil
                case "f":
                    model.terminalStore.isSearchVisible = true
                    return nil
                case "=", "+":
                    AppPreferences.shared.zoomInTerminalFont()
                    return nil
                case "-":
                    AppPreferences.shared.zoomOutTerminalFont()
                    return nil
                case "0":
                    AppPreferences.shared.resetTerminalFontSize()
                    return nil
                default:
                    break
                }
            }
            if flags == [.command, .shift] {
                let key = event.charactersIgnoringModifiers?.lowercased()
                if key == "i" {
                    let selected = model.current.selectedEntries.map(\.url)
                    let urls = selected.isEmpty ? [model.current.url] : selected
                    terminal.send(txt: TerminalSession.formattedPathsForPaste(urls) + " ")
                    return nil
                }
                if key == "+" || key == "=" {
                    AppPreferences.shared.zoomInTerminalFont()
                    return nil
                }
            }
            return event
        }
        if NSApp.keyWindow?.firstResponder is TerminalView {
            return event
        }
        if NSApp.keyWindow?.firstResponder is ClipboardFocusHostView {
            return event
        }
        let editing = NSApp.keyWindow?.firstResponder is NSTextView
        if event.keyCode == 53 {
            model.cancelCut()
            if editing { return event }
            model.current.editingPath = false
            model.current.renaming = nil
            if model.current.searchHits != nil { model.current.clearSearch() }
            else {
                model.current.filter = ""
                model.current.activeFilters.removeAll()
            }
            return nil
        }
        guard !editing else { return event }
        if flags.contains(.command), flags.contains(.option), !flags.contains(.control), !flags.contains(.shift) {
            if event.charactersIgnoringModifiers?.lowercased() == "v" {
                model.pasteMove()
                return nil
            }
        }
        if flags.contains(.command), !flags.contains(.option), !flags.contains(.control) {
            let key = event.charactersIgnoringModifiers?.lowercased()
            if flags.contains(.shift), key == "z" {
                model.redoLastAction()
                return nil
            }
            if !flags.contains(.shift) {
                switch key {
                case "z": model.undoLastAction(); return nil
                case "k": model.showQuickOpen = true; return nil
                case "x": model.cutSelection(); return nil
                case "c": model.copySelection(); return nil
                case "v": model.paste(); return nil
                case "a": model.current.selection = Set(model.current.visible.map(\.url)); return nil
                case "w":
                    if model.current.tabs.count > 1 {
                        model.current.closeTab(model.current.activeTabID)
                        return nil
                    }
                    return event
                default: break
                }
                if event.keyCode == 125 { model.openSelected(); return nil }
                if event.keyCode == 51 { model.trashSelection(); return nil }
            }
        }
        if flags.contains(.command) || flags.contains(.option) || flags.contains(.control) { return event }

        let extend = flags.contains(.shift)
        let pane = model.current
        let isIconGrid = pane.view == "icon" && pane.searchHits == nil
        let isGallery = pane.view == "gallery" && pane.searchHits == nil
        let isColumn = pane.view == "column" && pane.searchHits == nil
        let isList = pane.view == "list" && pane.searchHits == nil
        switch event.keyCode {
        case 126: // Up arrow
            pane.moveSelection(by: isIconGrid ? -max(1, pane.iconGridColumns) : -1, extend: extend)
        case 125: // Down arrow
            pane.moveSelection(by: isIconGrid ? max(1, pane.iconGridColumns) : 1, extend: extend)
        case 123 where isIconGrid || isGallery: // Left arrow
            pane.moveSelection(by: -1, extend: extend)
        case 124 where isIconGrid || isGallery: // Right arrow
            pane.moveSelection(by: 1, extend: extend)
        case 123 where isList && !extend:
            pane.requestOutlineExpand(.collapse)
        case 124 where isList && !extend:
            pane.requestOutlineExpand(.expand)
        case 123 where isColumn:
            pane.goUp()
        case 124 where isColumn:
            if pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first, entry.isDirectory {
                pane.navigate(entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url)
            }
        case 49:
            let urls = pane.selectedEntries.map(\.url)
            guard !urls.isEmpty else { return event }
            model.preview(urls)
        case 36, 76, 120:
            if pane.selectedEntries.count >= 2 {
                model.startBatchRename()
                return nil
            }
            guard pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first else { return event }
            pane.renameText = entry.name
            pane.renaming = entry.url
        default:
            if let chars = event.characters,
               chars.count == 1,
               let scalar = chars.unicodeScalars.first,
               !CharacterSet.controlCharacters.contains(scalar),
               !CharacterSet.whitespacesAndNewlines.contains(scalar),
               pane.typeAhead(chars) != nil {
                return nil
            }
            return event
        }
        return nil
    }
}

private struct HideToolbarTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

extension Notification.Name {
    static let xfinderAbout = Notification.Name("xfinderAbout")
    static let xfinderFilesChanged = Notification.Name("xfinderFilesChanged")
}
