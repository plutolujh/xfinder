import AppKit
@preconcurrency import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct WorkspaceView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @State private var about = false
    @State private var didSetInitialSidebarDivider = false

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                if model.showSidebar {
                    SidebarView()
                        .frame(minWidth: 140, idealWidth: 256, maxWidth: 400, maxHeight: .infinity)
                        .background {
                            InitialSidebarDivider(didSetInitialPosition: $didSetInitialSidebarDivider)
                                .frame(width: 0, height: 0)
                        }
                }
                directoryPanes
                if model.showInspector {
                    InspectorView(pane: model.current)
                        .frame(minWidth: 180, idealWidth: 235, maxWidth: 360, maxHeight: .infinity)
                }
            }
            if let transfer = model.transferLabel {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(transfer).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .padding(8)
                .background(.bar)
            }
            if model.showStatus { StatusBar(pane: model.current) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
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
        .sheet(item: $model.comparison) { DirectoryComparison(request: $0) }
        .sheet(item: $model.conflict) { ConflictSheet(request: $0) }
        .sheet(item: $model.transferTarget) { TransferTargetSheet(request: $0) }
        .sheet(isPresented: $model.showPaths) { PathsSheet(pane: model.current) }
        .alert("xfinder 快捷键", isPresented: $about) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("⌘N 新建窗口，⌥⌘= 添加目录栏，⌥⌘− 关闭当前栏，⌃⌘←/→ 切换目录栏。⌘L 编辑路径，⇧⌘C 复制路径，空格预览。")
        }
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

    private var directoryPanes: some View {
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

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard model.conflict == nil, model.transferTarget == nil, model.comparison == nil, model.tagEdit == nil, !model.showPaths, !model.showViewOptions else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let editing = NSApp.keyWindow?.firstResponder is NSTextView
        if event.keyCode == 53 {
            model.cancelCut()
            if editing { return event }
            model.current.editingPath = false
            model.current.renaming = nil
            if model.current.searchHits != nil { model.current.clearSearch() }
            else { model.current.filter = "" }
            return nil
        }
        guard !editing else { return event }
        if flags.contains(.command), !flags.contains(.option), !flags.contains(.control), !flags.contains(.shift) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "x": model.cutSelection(); return nil
            case "c": model.copySelection(); return nil
            case "v": model.paste(); return nil
            case "a": model.current.selection = Set(model.current.visible.map(\.url)); return nil
            default: break
            }
            if event.keyCode == 125 { model.openSelected(); return nil }
        }
        if flags.contains(.command) { return event }
        switch event.keyCode {
        case 49:
            let urls = model.current.selectedEntries.map(\.url)
            guard !urls.isEmpty else { return event }
            model.preview(urls)
        case 36, 76, 120:
            let pane = model.current
            guard pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first else { return event }
            pane.renameText = entry.name
            pane.renaming = entry.url
        case 51, 117:
            model.trashSelection()
        default:
            return event
        }
        return nil
    }
}

@MainActor
private struct QuickLookPreviewHost: NSViewRepresentable {
    @Binding var item: URL?
    let items: [URL]

    func makeNSView(context: Context) -> PreviewPanelView {
        PreviewPanelView()
    }

    func updateNSView(_ view: PreviewPanelView, context: Context) {
        let changed = view.items != items || view.presentedItem != item
        view.items = items
        view.onClose = { item = nil }
        guard let item else {
            view.presentedItem = nil
            return
        }
        view.presentedItem = item

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.updateController()
        panel.dataSource = view
        panel.delegate = view
        if changed { panel.reloadData() }
        panel.currentPreviewItemIndex = max(0, view.items.firstIndex(of: item) ?? 0)
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
        } else if changed {
            panel.refreshCurrentPreviewItem()
        }
    }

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

        func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
            items.count
        }

        func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
            items[index] as NSURL
        }

        func windowWillClose(_ notification: Notification) {
            guard notification.object as? QLPreviewPanel != nil else { return }
            onClose?()
        }
    }
}

@MainActor
private struct WindowKeys: NSViewRepresentable {
    let handler: (NSEvent) -> NSEvent?
    let onResign: () -> Void

    func makeNSView(context: Context) -> EventView { EventView() }

    func updateNSView(_ view: EventView, context: Context) {
        view.handler = handler
        view.onResign = onResign
    }

    final class EventView: NSView {
        var handler: ((NSEvent) -> NSEvent?)?
        var onResign: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window, let handler = self.handler else { return event }
                return handler(event)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(rememberLayout(_:)), name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(rememberAtQuit(_:)), name: NSApplication.willTerminateNotification, object: nil)
        }

        @objc private func rememberLayout(_ notification: Notification) { onResign?() }
        @objc private func rememberAtQuit(_ notification: Notification) { if window?.isKeyWindow == true { onResign?() } }
    }
}

@MainActor
private struct InitialSidebarDivider: NSViewRepresentable {
    @Binding var didSetInitialPosition: Bool

    func makeNSView(context: Context) -> DividerPositionView {
        DividerPositionView()
    }

    func updateNSView(_ view: DividerPositionView, context: Context) {
        view.shouldSetInitialPosition = !didSetInitialPosition
        view.onSetInitialPosition = { didSetInitialPosition = true }
        view.needsLayout = true
    }

    final class DividerPositionView: NSView {
        var shouldSetInitialPosition = false
        var onSetInitialPosition: (() -> Void)?
        private var positionUpdateScheduled = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleInitialPosition()
        }

        override func layout() {
            super.layout()
            scheduleInitialPosition()
        }

        private func scheduleInitialPosition() {
            guard shouldSetInitialPosition, !positionUpdateScheduled else { return }
            positionUpdateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.contentView?.layoutSubtreeIfNeeded()
                self.positionUpdateScheduled = false
                self.setInitialPositionIfNeeded()
            }
        }

        private func setInitialPositionIfNeeded() {
            guard shouldSetInitialPosition, let window else { return }

            var ancestor = superview
            while let view = ancestor {
                if let splitView = view as? NSSplitView {
                    guard splitView.window === window,
                          splitView.isVertical,
                          splitView.subviews.count > 1,
                          splitView.bounds.width >= 256 else { return }
                    splitView.setPosition(256, ofDividerAt: 0)
                    shouldSetInitialPosition = false
                    let onSetInitialPosition = onSetInitialPosition
                    DispatchQueue.main.async { onSetInitialPosition?() }
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

extension Notification.Name {
    static let xfinderAbout = Notification.Name("xfinderAbout")
    static let xfinderFilesChanged = Notification.Name("xfinderFilesChanged")
}

@MainActor
private enum FinderSidebarIcons {
    private static let resourceDirectory = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources"
    private static var cache: [String: NSImage] = [:]

    static func image(named name: String) -> NSImage {
        if let image = cache[name] { return image }
        let path = "\(resourceDirectory)/\(name).icns"
        let image = NSImage(contentsOfFile: path) ?? NSWorkspace.shared.icon(forFile: "/")
        cache[name] = image
        return image
    }
}

@MainActor
struct SidebarView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @State private var editingFavorite: SidebarFavorite?
    @State private var showingGroupPrompt = false
    @State private var groupName = ""
    @State private var groupToRename: String?
    @State private var dropTargetSection: SidebarSection?
    @State private var dropTargetFavorite: UUID?
    @State private var dropAfterFavorite = false

    private let favoriteDropTypes: [UTType] = [
        .fileURL,
        WorkspaceModel.fileDrag,
        WorkspaceModel.directoryProxy,
        WorkspaceModel.sidebarFavoriteDrag,
    ]
    private var groupDropTypes: [UTType] { favoriteDropTypes + [WorkspaceModel.sidebarSectionDrag] }

    var body: some View {
        List {
            ForEach(model.sidebarSectionOrder) { section in
                sidebarSection(section)
            }
            Text("拖到此处放在末尾")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .onDrop(of: [WorkspaceModel.sidebarSectionDrag], isTargeted: nil) {
                    acceptSectionDrop($0, before: nil)
                }
        }
        .listStyle(.sidebar)
        .sheet(item: $editingFavorite) { favorite in
            SidebarFavoriteEditor(favorite: favorite, groups: model.sidebarFavoriteGroups) {
                model.updateSidebarFavorite($0)
            }
        }
        .alert(groupToRename == nil ? "新建收藏夹组" : "重命名收藏夹组", isPresented: $showingGroupPrompt) {
            TextField("组名称", text: $groupName)
            Button("取消", role: .cancel) { groupToRename = nil }
            Button("保存") {
                if let groupToRename {
                    model.renameSidebarFavoriteGroup(groupToRename, to: groupName)
                } else {
                    model.addSidebarFavoriteGroup(groupName)
                }
                groupToRename = nil
            }
        } message: {
            Text("收藏夹组会保存在此 Mac 上。")
        }
    }

    @ViewBuilder
    private func sidebarSection(_ section: SidebarSection) -> some View {
        switch section {
        case .favoriteGroup(let group):
            let favorites = model.sidebarFavorites.filter { $0.groupName == group }
            if group == "iCloud 云盘", favorites.isEmpty {
                EmptyView()
            } else {
                Section {
                    if favorites.isEmpty {
                        Text("拖入文件夹以添加收藏")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(favorites) { favorite in
                        favoriteRow(favorite, in: group)
                    }
                    .onMove { offsets, destination in
                        model.moveSidebarFavorites(in: group, from: offsets, to: destination)
                    }
                } header: {
                    favoriteGroupHeader(group)
                }
            }
        case .recents:
            Section {
                if model.recents.isEmpty {
                    Text("无最近访问")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(model.recents) { place in
                        Button {
                            model.openPlace(place.url, inOther: NSEvent.modifierFlags.contains(.command))
                        } label: {
                            HStack(spacing: 7) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: place.url.path))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                Text(place.name).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(place.url.path)
                    }
                }
            } header: {
                reorderableHeader("最近使用", section: section)
            }
        case .locations:
            Section {
                ForEach(SidebarLocation.allCases) { location in
                    if location == .disk,
                       let disk = model.volumes.first(where: { $0.url.path == "/" }) {
                        VolumeSidebarRow(volume: disk, finderIconName: location.finderIconName)
                    } else {
                        sidebarLocationRow(location)
                    }
                }
                ForEach(model.volumes.filter { !$0.isNetwork && $0.url.path != "/" }) { volume in
                    VolumeSidebarRow(volume: volume)
                }
            } header: {
                reorderableHeader("位置", section: section)
            }
        case .network:
            if model.volumes.contains(where: \.isNetwork) {
                Section {
                    ForEach(model.volumes.filter(\.isNetwork)) { volume in
                        VolumeSidebarRow(volume: volume)
                    }
                } header: {
                    reorderableHeader("网络与已连接服务器", section: section)
                }
            } else {
                EmptyView()
            }
        case .tags:
            Section {
                if model.tagGroups.isEmpty {
                    Text("无标签")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(model.tagGroups) { tag in
                        Button {
                            model.openTag(tag)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(tagColor(tag.color))
                                    .frame(width: 10, height: 10)
                                Text(tag.name)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("显示标签“\(tag.name)”的项目")
                    }
                }
            } header: {
                reorderableHeader("标签", section: section)
            }
        }
    }

    private func reorderableHeader(_ title: String, section: SidebarSection) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            Text(title)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .background(
            dropTargetSection == section ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
        .onDrag { model.sidebarSectionProvider(for: section) }
        .onDrop(
            of: [WorkspaceModel.sidebarSectionDrag],
            isTargeted: Binding(
                get: { dropTargetSection == section },
                set: { dropTargetSection = $0 ? section : nil }
            )
        ) { acceptSectionDrop($0, before: section) }
    }

    private func sidebarLocationRow(_ location: SidebarLocation) -> some View {
        Button {
            model.openSidebarLocation(location, inOther: NSEvent.modifierFlags.contains(.command))
        } label: {
            HStack(spacing: 7) {
                Image(nsImage: FinderSidebarIcons.image(named: location.finderIconName))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(location.title).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .help(location.url?.path ?? location.title)
    }

    private func favoriteGroupHeader(_ group: String) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            Text(group)
            Spacer(minLength: 0)
            Menu {
                Button("添加当前文件夹") { model.addSidebarFavorite(model.current.url, groupName: group) }
                Button("新建收藏夹组") {
                    groupToRename = nil
                    groupName = ""
                    showingGroupPrompt = true
                }
                if group != "个人收藏" {
                    Divider()
                    Button("重命名组") {
                        groupToRename = group
                        groupName = group
                        showingGroupPrompt = true
                    }
                    Button("删除组") { model.removeSidebarFavoriteGroup(group) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .background(
            dropTargetSection == .favoriteGroup(group) ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
        .onDrag { model.sidebarSectionProvider(for: .favoriteGroup(group)) }
        .onDrop(
            of: groupDropTypes,
            isTargeted: Binding(
                get: { dropTargetSection == .favoriteGroup(group) },
                set: { dropTargetSection = $0 ? .favoriteGroup(group) : nil }
            )
        ) { acceptDrop($0, in: group, beforeSection: .favoriteGroup(group)) }
    }

    private func favoriteRow(_ favorite: SidebarFavorite, in group: String) -> some View {
        let exists = FileManager.default.fileExists(atPath: favorite.url.path)
        return HStack(spacing: 4) {
            Button {
                model.openSidebarFavorite(favorite, inOther: NSEvent.modifierFlags.contains(.command))
            } label: {
                HStack(spacing: 7) {
                    if favorite.symbol.hasPrefix("finder:") {
                        Image(nsImage: FinderSidebarIcons.image(named: String(favorite.symbol.dropFirst("finder:".count))))
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else if exists {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: favorite.url.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: favorite.symbol)
                            .frame(width: 16, height: 16)
                            .foregroundStyle(.secondary)
                    }
                    Text(favorite.name)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !exists {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .imageScale(.small)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(favorite.url.path)

            Image(systemName: "line.3.horizontal")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .contentShape(Rectangle())
                .help("拖移以重新排序")
        }
        .contextMenu {
            Button("编辑或修复收藏…") { editingFavorite = favorite }
            Button("移除收藏", role: .destructive) { model.removeSidebarFavorite(favorite.id) }
        }
        .onDrag { model.sidebarFavoriteProvider(for: favorite) }
        .onDrop(
            of: favoriteDropTypes,
            delegate: SidebarFavoriteRowDropDelegate(
                acceptedTypes: favoriteDropTypes,
                moveTypes: [WorkspaceModel.sidebarFavoriteDrag],
                rowHeight: 28,
                updateTarget: { isTargeted, isAfter in
                    dropTargetFavorite = isTargeted ? favorite.id : nil
                    dropAfterFavorite = isAfter
                },
                handleDrop: { providers, isAfter in
                    acceptDrop(
                        providers,
                        in: group,
                        before: isAfter ? nil : favorite.id,
                        after: isAfter ? favorite.id : nil
                    )
                }
            )
        )
        .overlay(alignment: dropAfterFavorite ? .bottom : .top) {
            if dropTargetFavorite == favorite.id {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func acceptDrop(
        _ providers: [NSItemProvider],
        in group: String,
        before favoriteID: UUID? = nil,
        after afterFavoriteID: UUID? = nil,
        beforeSection: SidebarSection? = nil
    ) -> Bool {
        let validProviders = providers.filter { provider in
            groupDropTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
        }
        for provider in validProviders {
            if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarSectionDrag.identifier) {
                _ = acceptSectionDrop([provider], before: beforeSection)
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarFavoriteDrag.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarFavoriteDrag.identifier) { data, error in
                    guard let data,
                          let value = String(data: data, encoding: .utf8),
                          let id = UUID(uuidString: value) else {
                        DispatchQueue.main.async {
                            model.show(error?.localizedDescription ?? "无法读取收藏拖放项目")
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        model.moveSidebarFavorite(
                            id,
                            toGroup: group,
                            before: favoriteID,
                            after: afterFavoriteID
                        )
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier) {
                receiveInternalDrop(
                    provider,
                    type: WorkspaceModel.fileDrag,
                    in: group,
                    before: favoriteID,
                    after: afterFavoriteID
                )
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.directoryProxy.identifier) {
                receiveInternalDrop(
                    provider,
                    type: WorkspaceModel.directoryProxy,
                    in: group,
                    before: favoriteID,
                    after: afterFavoriteID
                )
            } else {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, error in
                    guard let data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          url.isFileURL else {
                        DispatchQueue.main.async {
                            model.show(error?.localizedDescription ?? "无法读取拖放的文件位置")
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        model.moveSidebarFavorite(
                            url,
                            toGroup: group,
                            before: favoriteID,
                            after: afterFavoriteID
                        )
                    }
                }
            }
        }
        return !validProviders.isEmpty
    }

    private func acceptSectionDrop(_ providers: [NSItemProvider], before target: SidebarSection?) -> Bool {
        let validProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarSectionDrag.identifier)
        }
        for provider in validProviders {
            provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarSectionDrag.identifier) { data, error in
                guard let data, let section = try? JSONDecoder().decode(SidebarSection.self, from: data) else {
                    DispatchQueue.main.async {
                        model.show(error?.localizedDescription ?? "无法读取侧栏分组")
                    }
                    return
                }
                DispatchQueue.main.async {
                    model.moveSidebarSection(section, before: target)
                }
            }
        }
        return !validProviders.isEmpty
    }

    private func receiveInternalDrop(
        _ provider: NSItemProvider,
        type: UTType,
        in group: String,
        before favoriteID: UUID?,
        after afterFavoriteID: UUID?
    ) {
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
            guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data), !urls.isEmpty else {
                DispatchQueue.main.async {
                    model.show(error?.localizedDescription ?? "无法读取窗口中的拖放项目")
                }
                return
            }
            DispatchQueue.main.async {
                for url in urls where url.isFileURL {
                    model.moveSidebarFavorite(
                        url,
                        toGroup: group,
                        before: favoriteID,
                        after: afterFavoriteID
                    )
                }
            }
        }
    }
}

private struct SidebarFavoriteRowDropDelegate: DropDelegate {
    let acceptedTypes: [UTType]
    let moveTypes: [UTType]
    let rowHeight: CGFloat
    let updateTarget: (Bool, Bool) -> Void
    let handleDrop: ([NSItemProvider], Bool) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: acceptedTypes)
    }

    func dropEntered(info: DropInfo) {
        updateTarget(true, info.location.y >= rowHeight / 2)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let isAfter = info.location.y >= rowHeight / 2
        updateTarget(true, isAfter)
        let operation: DropOperation = info.hasItemsConforming(to: moveTypes) ? .move : .copy
        return DropProposal(operation: operation)
    }

    func dropExited(info: DropInfo) {
        updateTarget(false, false)
    }

    func performDrop(info: DropInfo) -> Bool {
        let isAfter = info.location.y >= rowHeight / 2
        updateTarget(false, false)
        return handleDrop(info.itemProviders(for: acceptedTypes), isAfter)
    }
}

@MainActor
private struct VolumeSidebarRow: View {
    @EnvironmentObject private var model: WorkspaceModel
    let volume: VolumeInfo
    let finderIconName: String?

    init(volume: VolumeInfo, finderIconName: String? = nil) {
        self.volume = volume
        self.finderIconName = finderIconName
    }

    private var capacity: Double { Double(max(volume.total, 1)) }
    private var used: Double { Double(max(0, volume.total - volume.free)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Button {
                    model.openPlace(volume.url, inOther: NSEvent.modifierFlags.contains(.command))
                } label: {
                    HStack(spacing: 7) {
                        if let finderIconName {
                            Image(nsImage: FinderSidebarIcons.image(named: finderIconName))
                                .resizable()
                                .frame(width: 16, height: 16)
                        } else {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: volume.url.path))
                                .resizable()
                                .frame(width: 16, height: 16)
                        }
                        Text(volume.name).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help(volume.url.path)
                Spacer(minLength: 0)
                if volume.readOnly {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .help("唯讀卷")
                }
                if volume.ejectable {
                    Button {
                        eject()
                    } label: {
                        Image(systemName: "eject").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("推出 " + volume.name)
                }
            }
            HStack(spacing: 6) {
                Text("\(FileService.formatBytes(volume.free)) 可用")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                ProgressView(value: min(used, capacity), total: capacity)
                    .controlSize(.mini)
                    .help("已用 \(FileService.formatBytes(volume.total - volume.free))，共 \(FileService.formatBytes(volume.total))")
            }
            .padding(.leading, 23)
        }
        .padding(.vertical, 2)
    }

    private func eject() {
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
                }.value
                model.refreshPlaces()
                model.reloadAffected([volume.url])
            } catch {
                model.show(error.localizedDescription)
            }
        }
    }
}

@MainActor
private struct SidebarFavoriteEditor: View {
    let favorite: SidebarFavorite
    let groups: [String]
    let onSave: (SidebarFavorite) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var path: String
    @State private var groupName: String
    @State private var symbol: String
    @State private var error: String?

    init(favorite: SidebarFavorite, groups: [String], onSave: @escaping (SidebarFavorite) -> Void) {
        self.favorite = favorite
        self.groups = groups
        self.onSave = onSave
        _name = State(initialValue: favorite.name)
        _path = State(initialValue: favorite.url.path)
        _groupName = State(initialValue: favorite.groupName)
        _symbol = State(initialValue: favorite.symbol)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编辑侧栏收藏").font(.headline)
            TextField("显示名称", text: $name)
            TextField("本地路径", text: $path)
                .font(.system(.body, design: .monospaced))
            TextField("收藏夹组", text: $groupName)
            TextField("SF Symbol / Finder 图标标识", text: $symbol)
            if !groups.isEmpty {
                Text("已有分组：" + groups.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
    }

    private func save() {
        let normalizedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = normalizedPath.hasPrefix("file:")
            ? URL(string: normalizedPath)
            : URL(fileURLWithPath: normalizedPath)
        guard let url, url.isFileURL, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "请输入有效的名称、分组和本地路径"
            return
        }
        var updated = favorite
        updated.name = name
        updated.url = url
        updated.groupName = groupName
        updated.symbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "folder" : symbol
        onSave(updated)
        dismiss()
    }
}

func tagColor(_ color: TagColor) -> Color {
    switch color {
    case .red: return .red
    case .orange: return .orange
    case .yellow: return .yellow
    case .green: return .green
    case .blue: return .blue
    case .purple: return .purple
    case .gray: return .gray
    }
}

@MainActor
struct PaneView: View {
    @ObservedObject var pane: PaneModel
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @State private var dropTarget = false
    @FocusState private var filterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.showPathBar || pane.editingPath { PathBar(pane: pane, index: index) }
            HStack(spacing: 6) {
                TextField("筛选此目录", text: $pane.filter)
                    .textFieldStyle(.roundedBorder)
                    .focused($filterFocused)
                    .onChange(of: pane.filterFocus) { _ in filterFocused = true }
                    .onChange(of: filterFocused) { focused in
                        if focused { model.focus(index) }
                    }
                    .onChange(of: pane.filter) { _ in pane.clearSearch() }
                Button("搜索") { model.focus(index); model.searchCurrent() }
                if pane.searchHits != nil { Button("清除搜索") { pane.clearSearch() } }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            Group {
                if let error = pane.error {
                    VStack(spacing: 8) {
                        Text(error).font(.headline)
                        Text("可以返回上一级，或重新输入路径。")
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("返回上一级") { pane.goUp() }
                            Button("编辑路径") {
                                model.editPath(in: pane)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else if pane.loading && pane.visible.isEmpty {
                    ProgressView("正在读取目录").controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                } else if pane.visible.isEmpty {
                    VStack(spacing: 6) {
                        Text(pane.filter.isEmpty ? "此文件夹是空的" : "没有符合筛选的项目")
                            .font(.headline)
                        Text(pane.filter.isEmpty ? "可以从另一栏复制文件过来。" : "地址栏路径没有改变。")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else if pane.view == "icon" && pane.searchHits == nil {
                    iconGrid
                        .contentShape(Rectangle())
                } else {
                    listBody
                        .contentShape(Rectangle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .background(
            (model.active == index ? Color.accentColor.opacity(0.04) : Color(nsColor: .controlBackgroundColor))
                .contentShape(Rectangle())
        )
        .overlay {
            if dropTarget {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(4)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { model.focus(index) })
        .onDrop(of: [.fileURL, WorkspaceModel.directoryProxy, WorkspaceModel.fileDrag], isTargeted: $dropTarget) { providers in
            model.acceptDrop(providers, pane: pane)
            return true
        }
    }

    private var listBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sortButton("名称", "name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                if pane.searchHits != nil {
                    Text("路径")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                } else {
                    ResizableColumnDivider(width: $pane.dateColumnWidth, minWidth: 70, maxWidth: 200, reversed: true)
                    ResizableColumnHeader(
                        title: "修改日期",
                        width: $pane.dateColumnWidth,
                        minWidth: 70,
                        maxWidth: 200,
                        trailingAlignment: false,
                        isSorted: pane.sortKey == "mtime",
                        ascending: pane.sortAscending,
                        onSort: { sort("mtime") }
                    )
                    ResizableColumnHeader(
                        title: "大小",
                        width: $pane.sizeColumnWidth,
                        minWidth: 45,
                        maxWidth: 100,
                        trailingAlignment: true,
                        isSorted: pane.sortKey == "size",
                        ascending: pane.sortAscending,
                        onSort: { sort("size") }
                    )
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .frame(height: 26)
            Divider()
            List(selection: $pane.selection) {
                ForEach(pane.visible) { entry in
                    FileRow(entry: entry, pane: pane, iconSize: pane.iconSize)
                        .tag(entry.url)
                        .opacity(model.cut.contains(entry.url) ? 0.4 : 1)
                        .onDrag { model.fileProvider(for: entry, in: pane) }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private var iconGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(80, pane.iconSize + 34)))], spacing: 12) {
                ForEach(pane.visible) { entry in
                    VStack(spacing: 6) {
                        Image(nsImage: fileIcon(for: entry))
                            .resizable()
                            .frame(width: pane.iconSize, height: pane.iconSize)
                        if pane.renaming == entry.url {
                            let length = (entry.name as NSString).length
                            let ext = (entry.name as NSString).pathExtension
                            let suffix = entry.isDirectory || ext.isEmpty ? 0 : (ext as NSString).length + 1
                            EditableField(text: $pane.renameText, selectLength: length - suffix, onSubmit: {
                                model.focus(pane)
                                model.commitRename()
                            }, onCancel: { pane.renaming = nil })
                                .frame(height: 22)
                        } else {
                            Text(entry.name)
                                .font(.caption)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(6)
                    .background(pane.selection.contains(entry.url) ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .opacity(model.cut.contains(entry.url) ? 0.4 : 1)
                    .onTapGesture {
                        model.focus(index)
                        if pane.isDoubleClick(on: entry.url) {
                            model.open(entry, in: pane)
                            return
                        }
                        if NSEvent.modifierFlags.contains(.command) {
                            if pane.selection.contains(entry.url) { pane.selection.remove(entry.url) }
                            else { pane.selection.insert(entry.url) }
                        } else {
                            pane.selection = [entry.url]
                        }
                    }
                    .onDrag { model.fileProvider(for: entry, in: pane) }
                    .contextMenu {
                        Button("打开") { model.open(entry, in: pane) }
                        Button("复制路径") { model.copyPaths([entry.url]) }
                        Button("快速查看") { model.preview([entry.url]) }
                        Button("重新命名") {
                            model.focus(pane)
                            pane.selection = [entry.url]
                            pane.renameText = entry.name
                            pane.renaming = entry.url
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private func sortButton(_ title: String, _ key: String) -> some View {
        Button {
            sort(key)
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if pane.sortKey == key {
                    Image(systemName: pane.sortAscending ? "arrow.up" : "arrow.down")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func sort(_ key: String) {
        if pane.sortKey == key {
            pane.sortAscending.toggle()
        } else {
            pane.sortKey = key
            pane.sortAscending = true
        }
    }
}

@MainActor
private struct ResizableColumnHeader: View {
    let title: String
    @Binding var width: Double
    let minWidth: Double
    let maxWidth: Double
    let trailingAlignment: Bool
    let isSorted: Bool
    let ascending: Bool
    let onSort: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSort) {
                HStack(spacing: 4) {
                    if trailingAlignment { Spacer(minLength: 0) }
                    Text(title)
                    if isSorted {
                        Image(systemName: ascending ? "arrow.up" : "arrow.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                }
                .padding(.horizontal, 8)
                .frame(width: width, alignment: trailingAlignment ? .trailing : .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ResizableColumnDivider(width: $width, minWidth: minWidth, maxWidth: maxWidth)
        }
        .frame(height: 26)
        .help("点击排序，拖动分隔符调整列宽")
    }
}

@MainActor
private struct ResizableColumnDivider: View {
    @Binding var width: Double
    let minWidth: Double
    let maxWidth: Double
    var reversed = false
    @State private var isDragging = false
    @State private var dragStartX: CGFloat = 0
    @State private var startWidth: Double = 0

    var body: some View {
        Text("|")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .frame(width: 12, height: 26)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartX = value.startLocation.x
                            startWidth = width
                        }
                        let delta = value.location.x - dragStartX
                        let adjustment = reversed ? -delta : delta
                        let nextWidth = max(minWidth, min(maxWidth, startWidth + adjustment))
                        if width != nextWidth {
                            width = nextWidth
                        }
                    }
                    .onEnded { _ in isDragging = false }
            )
            .background(isDragging ? Color.accentColor.opacity(0.1) : Color.clear)
    }
}

@MainActor
struct FileRow: View {
    let entry: FileEntry
    @ObservedObject var pane: PaneModel
    let iconSize: Double
    @EnvironmentObject private var model: WorkspaceModel
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: fileIcon(for: entry))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
            if pane.renaming == entry.url {
                let length = (entry.name as NSString).length
                let ext = (entry.name as NSString).pathExtension
                let suffix = entry.isDirectory || ext.isEmpty ? 0 : (ext as NSString).length + 1
                EditableField(text: $pane.renameText, selectLength: length - suffix, onSubmit: {
                    model.focus(pane)
                    model.commitRename()
                }, onCancel: { pane.renaming = nil })
                    .frame(height: 23)
            } else {
                Text(entry.name)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.url.path)
            }
            Button { model.copyPaths([entry.url]) } label: {
                Image(systemName: "doc.on.doc").imageScale(.small)
            }
            .buttonStyle(.borderless)
            .help("复制此项路径")
            .opacity(hovered ? 1 : 0)
            .allowsHitTesting(hovered)
            .accessibilityHidden(!hovered)
            if pane.searchHits != nil {
                Button(entry.url.path) {
                    model.focus(pane)
                    model.reveal(entry.url)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(entry.url.path)
            } else {
                Text(entry.modified.formatted(date: .abbreviated, time: .omitted))
                    .frame(width: pane.dateColumnWidth, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(entry.isDirectory && entry.targetPath == nil ? "目录" : FileService.formatBytes(entry.size))
                    .frame(width: pane.sizeColumnWidth, alignment: .trailing)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .font(.system(size: 13))
        .padding(.vertical, pane.compactRows ? 0 : 3)
        .contentShape(Rectangle())
        .onTapGesture {
            model.focus(pane)
            if pane.isDoubleClick(on: entry.url) {
                model.open(entry, in: pane)
                return
            }
            if NSEvent.modifierFlags.contains(.command) {
                if pane.selection.contains(entry.url) { pane.selection.remove(entry.url) }
                else { pane.selection.insert(entry.url) }
            } else {
                pane.selection = [entry.url]
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("打开") { model.open(entry, in: pane) }
            Button("复制路径") { model.copyPaths([entry.url]) }
            Button("复制为 URL") { model.copyPaths([entry.url], asURL: true) }
            if model.paneCount > 1 {
                Button("复制到另一栏") { select(); model.sendToOther(.copy) }
                Button("移动到另一栏") { select(); model.sendToOther(.move) }
            }
            Divider()
            Button("快速查看") { model.preview([entry.url]) }
            Button("重新命名") { select(); pane.renameText = entry.name; pane.renaming = entry.url }
            Button("新建文件") { model.focus(pane); model.create(folder: false) }
            Button("在终端中打开") { model.openTerminal(at: entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent()) }
            Button("移到废纸篓") { select(); model.trashSelection() }
        }
    }

    private func select() {
        model.focus(pane)
        if !pane.selection.contains(entry.url) { pane.selection = [entry.url] }
    }
}

@MainActor
private enum FileIconCache {
    static let images = NSCache<NSString, NSImage>()
}

@MainActor
private func fileIcon(for entry: FileEntry) -> NSImage {
    if entry.isDirectory {
        let key = "folder" as NSString
        if let image = FileIconCache.images.object(forKey: key) { return image }
        let image = NSWorkspace.shared.icon(for: .folder)
        FileIconCache.images.setObject(image, forKey: key)
        return image
    }

    let type = UTType(filenameExtension: entry.url.pathExtension) ?? .data
    let key = type.identifier as NSString
    if let image = FileIconCache.images.object(forKey: key) { return image }
    let image = NSWorkspace.shared.icon(for: type)
    FileIconCache.images.setObject(image, forKey: key)
    return image
}

@MainActor
private struct SiblingMenu: View {
    let url: URL
    let navigate: (URL) -> Void
    @State private var items: [Place]?
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 20)
        }
        .buttonStyle(.plain)
        .help("显示同级文件夹")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            Group {
                if let items, !items.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(items) { item in
                                Button(item.name) { showing = false; navigate(item.url) }
                                    .help(item.url.path)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.padding(10)
                    }.frame(width: 240, height: min(270, CGFloat(items.count * 28 + 16)))
                } else if items == nil {
                    ProgressView().controlSize(.small).padding()
                } else {
                    Text("没有可用的同级文件夹").foregroundStyle(.secondary).padding()
                }
            }
            .task(id: url) {
                let target = url
                let task = Task.detached(priority: .userInitiated) { FileService.siblings(of: target) }
                let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
                if !Task.isCancelled { items = result }
            }
        }
    }
}

@MainActor
struct PathBar: View {
    @ObservedObject var pane: PaneModel
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @State private var suggestions: [URL] = []

    var body: some View {
        let picks = pane.selectedEntries
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(model.active == index ? Color.accentColor : Color.secondary)
                    .onDrag { model.proxyProvider(for: pane.url) }
                    .help(pane.url.path)
                crumbTrail
                Spacer(minLength: 4)
                if model.paneCount > 1 {
                    Button { model.focus(pane); model.closePane() } label: {
                        Image(systemName: "xmark").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("关闭此目录栏")
                }
            }
            HStack(spacing: 6) {
                if pane.editingPath {
                    EditableField(text: $pane.editText, onSubmit: {
                        model.go(raw: pane.editText, pane: pane)
                    }, onCancel: { pane.editingPath = false }, onComplete: {
                        guard let first = suggestions.first else { return false }
                        pane.editText = first.path
                        return true
                    })
                    .frame(height: 23)
                } else {
                    Button { model.editPath(in: pane) } label: {
                        Text(pane.url.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("编辑路径，⌘L · " + pane.url.path)
                }
                Button("复制路径") { model.copyPaths([pane.url]) }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help("复制当前目录的完整 POSIX 路径")
            }
            // 固定这一行的高度：编辑态的输入框比只读文本高，切换时不应推动下方内容
            .frame(height: 23)
            .overlay(alignment: .topLeading) {
                // 补全建议浮在内容之上，不占用布局高度，避免输入时下方列表上下跳动
                if pane.editingPath && !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(suggestions.prefix(5), id: \.self) { url in
                            Button {
                                pane.editText = url.path
                                model.go(raw: url.path, pane: pane)
                            } label: {
                                Text(url.path).lineLimit(1).truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                            .help(url.path)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .padding(6)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                    .fixedSize()
                    .offset(y: 28)
                    .zIndex(1)
                }
            }
            // 选中信息区：始终占位且高度固定，选中/取消选中时下方列表不会上下跳动
            HStack(spacing: 6) {
                if let entry = picks.first {
                    Image(systemName: picks.count > 1 ? "doc.on.doc" : (entry.isDirectory ? "folder" : "doc"))
                        .foregroundStyle(.secondary)
                    Text(picks.count == 1 ? entry.name : "\(picks.count) 项已选")
                        .lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    if picks.count == 1 {
                        if let target = entry.targetPath {
                            Text("→ " + target)
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(Color.accentColor)
                                .help("链接目标 · " + target)
                        } else {
                            FullPath(text: entry.url.path)
                        }
                    }
                    if picks.count > 1 {
                        Button("查看路径") { model.focus(pane); model.showPaths = true }.buttonStyle(.borderless)
                    }
                    Button(picks.count == 1 ? "复制" : "复制全部路径") { model.copyPaths(picks.map(\.url)) }
                        .buttonStyle(.borderless)
                } else {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text(pane.leafName).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    Spacer(minLength: 2)
                    Text("\(pane.visible.count) 项").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.78), in: RoundedRectangle(cornerRadius: 5))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(model.active == index ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle().fill(model.active == index ? Color.accentColor : .clear).frame(width: 2)
        }
        .overlay(alignment: .bottom) { Divider() }
        .task(id: pane.editingPath ? pane.editText : nil) {
            suggestions = []
            guard pane.editingPath, pane.editText != pane.url.path else { return }
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            let text = pane.editText
            let base = pane.url
            let task = Task.detached(priority: .utility) { FileService.complete(prefix: text, base: base) }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled, pane.editingPath, pane.editText == text { suggestions = result }
        }
    }

    private var crumbTrail: some View {
        let crumbs = pane.breadcrumb.isEmpty ? [Place(name: pane.leafName, url: pane.url)] : pane.breadcrumb
        return ViewThatFits(in: .horizontal) {
            if crumbs.count <= 4 { crumbLine(crumbs) }
            if crumbs.count > 2 {
                HStack(spacing: 3) {
                    Menu("…") {
                        ForEach(Array(crumbs.dropLast(2)), id: \.url) { place in
                            Button(place.name) { open(place.url) }.help(place.url.path)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    crumbLine(Array(crumbs.suffix(2)))
                }
            }
            HStack(spacing: 3) {
                if crumbs.count > 1 {
                    Menu("…") {
                        ForEach(Array(crumbs.dropLast()), id: \.url) { place in
                            Button(place.name) { open(place.url) }.help(place.url.path)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if model.colliding(index), !pane.parentName.isEmpty {
                    Text(pane.parentName).foregroundStyle(.secondary).lineLimit(1)
                    Text("›").foregroundStyle(.secondary)
                }
                crumbButton(Place(name: pane.leafName, url: pane.url), last: true)
            }
        }
    }

    private func crumbLine(_ crumbs: [Place]) -> some View {
        HStack(spacing: 2) {
            ForEach(crumbs) { place in
                crumbButton(place, last: place.id == crumbs.last?.id)
            }
        }
    }

    private func crumbButton(_ place: Place, last: Bool) -> some View {
        HStack(spacing: 1) {
            Button { open(place.url) } label: {
                Text(place.name)
                    .font(.system(size: 13, weight: last ? .semibold : .regular))
                    .foregroundStyle(last ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .help(place.url.path)
            if place.url.path != "/" {
                SiblingMenu(url: place.url, navigate: open)
            }
        }
    }

    private func open(_ url: URL) {
        model.focus(pane)
        if url.path != pane.url.path { pane.navigate(url) }
        else { model.editPath(in: pane) }
    }
}

@MainActor
private struct EditableField: NSViewRepresentable {
    @Binding var text: String
    var selectLength: Int? = nil
    let onSubmit: () -> Void
    let onCancel: () -> Void
    var onComplete: () -> Bool = { false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(selectLength == nil ? "编辑完整路径" : "重新命名")
        let length = selectLength
        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            field.selectText(nil)
            if let length, let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: length)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != text {
            field.stringValue = text
            if let editor = field.currentEditor() {
                editor.string = text
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: EditableField
        init(_ owner: EditableField) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { owner.text = field.stringValue }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            if owner.selectLength != nil { owner.onCancel() }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.insertNewline(_:)) {
                owner.text = textView.string
                owner.onSubmit()
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                owner.onCancel()
                return true
            }
            if command == #selector(NSResponder.insertTab(_:)) { return owner.onComplete() }
            return false
        }
    }
}

@MainActor
private struct FullPath: View {
    let text: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 17)
        .help(text)
    }
}

@MainActor
struct StatusBar: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        let picked = pane.selectedEntries
        let bytes = picked.reduce(Int64(0)) { $0 + ($1.isDirectory ? 0 : $1.size) }
        HStack(spacing: 10) {
            Text("\(pane.visible.count) 项")
            if !picked.isEmpty {
                Text("\(picked.count) 项已选 · \(FileService.formatBytes(bytes))")
            }
            if !model.cut.isEmpty {
                Text("待移动 \(model.cut.count) 项 · Esc 取消").foregroundStyle(Color.accentColor)
            }
            if picked.count > 1 {
                Button("查看全部路径") { model.showPaths = true }.buttonStyle(.borderless)
            }
            FullPath(text: picked.count == 1 ? picked[0].url.path : pane.url.path)
            Button("复制路径") {
                model.copyPaths(picked.isEmpty ? [pane.url] : picked.map(\.url))
            }
            .buttonStyle(.borderless)
            if let freeSpace = pane.freeSpace {
                Text("可用 \(FileService.formatBytes(freeSpace))").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

@MainActor
private struct PathsSheet: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let urls = pane.selectedEntries.map(\.url)
        VStack(alignment: .leading, spacing: 12) {
            Text("已选项目的路径").font(.headline)
            List(urls, id: \.self) { url in FullPath(text: url.path) }
            HStack {
                Button("复制全部路径") { model.copyPaths(urls) }.disabled(urls.isEmpty)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(minWidth: 510, minHeight: 240)
    }
}

@MainActor
private struct InspectorView: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("检查器").font(.headline)
            if let entry = pane.selectedEntries.first {
                Text(entry.name).font(.body.weight(.semibold)).textSelection(.enabled)
                Divider()
                Text("位置").foregroundStyle(.secondary)
                FullPath(text: entry.url.path)
                Button("复制路径") { model.copyPaths([entry.url]) }.buttonStyle(.borderless)
                if let target = entry.targetPath {
                    Text("目标").foregroundStyle(.secondary)
                    FullPath(text: target)
                }
                if !entry.isDirectory { Text("大小  " + FileService.formatBytes(entry.size)) }
                Text("种类  " + entry.kind)
                Text("修改  " + entry.modified.formatted(date: .abbreviated, time: .shortened))
                Button("快速查看") { model.preview([entry.url]) }
            } else {
                Text("选择一个文件或文件夹，查看它的完整位置和属性。").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

@MainActor
private struct TransferTargetSheet: View {
    let request: TransferTarget
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var target: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.op == .copy ? "复制到目录栏" : "移动到目录栏").font(.headline)
            Picker("目标", selection: $target) {
                ForEach(Array(model.panes.enumerated()), id: \.element.id) { index, pane in
                    if index != model.active {
                        Text("第 \(index + 1) 栏 · \(pane.url.path)").tag(Optional(pane.id))
                    }
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(request.op == .copy ? "复制" : "移动") {
                    guard let destination = model.panes.first(where: { $0.id == target }) else { return }
                    model.transferTarget = nil
                    model.transfer(op: request.op, sources: request.sources, dest: destination.url)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(target == nil)
            }
        }
        .padding(16)
        .frame(minWidth: 420)
        .onAppear { target = request.defaultPane }
    }
}

@MainActor
struct ConflictSheet: View {
    let request: ConflictRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已有同名项目").font(.title3.weight(.semibold))
            Text("确认前不会写入。保留两者时，新名字会加上空格和数字。")
                .foregroundStyle(.secondary)
            List(request.items) { item in
                Text(item.name + (item.isDirectory ? " · 文件夹" : ""))
                    .font(.system(.body, design: .monospaced))
            }
            .frame(height: 140)
            HStack {
                Button("替换") { apply(.replace) }
                Button("跳过") { apply(.skip) }
                Button("保留两者") { apply(.keep) }
                Button("合并文件夹") { apply(.merge) }.disabled(!request.items.allSatisfy(\.isDirectory))
                Button("取消") { dismiss() }
            }
        }
        .padding(16)
        .frame(width: 460)
    }

    private func apply(_ policy: ConflictPolicy) {
        model.conflict = nil
        model.transfer(op: request.op, sources: request.sources, dest: request.dest, policy: policy)
    }
}

extension WorkspaceModel {
    static let directoryProxy = UTType(exportedAs: "app.xfinder.directory-proxy")
    static let fileDrag = UTType(exportedAs: "app.xfinder.file-drag")
    static let sidebarFavoriteDrag = UTType(exportedAs: "app.xfinder.sidebar-favorite")
    static let sidebarSectionDrag = UTType(exportedAs: "app.xfinder.sidebar-section")

    func sidebarFavoriteProvider(for favorite: SidebarFavorite) -> NSItemProvider {
        let provider = NSItemProvider()
        let payload = Data(favorite.id.uuidString.utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.sidebarFavoriteDrag.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(payload, nil)
            return nil
        }
        return provider
    }

    func sidebarSectionProvider(for section: SidebarSection) -> NSItemProvider {
        let provider = NSItemProvider()
        do {
            let payload = try JSONEncoder().encode(section)
            provider.registerDataRepresentation(
                forTypeIdentifier: Self.sidebarSectionDrag.identifier,
                visibility: .ownProcess
            ) { completion in
                completion(payload, nil)
                return nil
            }
        } catch {
            show("无法拖动侧栏分组：" + error.localizedDescription)
        }
        return provider
    }

    func open(_ entry: FileEntry, in pane: PaneModel) {
        focus(pane)
        let url = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
        if entry.isDirectory {
            pane.navigate(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func openSelected() {
        guard let entry = current.selectedEntries.first else { return }
        open(entry, in: current)
    }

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

    func fileProvider(for entry: FileEntry, in pane: PaneModel) -> NSItemProvider {
        let urls = pane.selection.contains(entry.url) ? pane.selectedEntries.map(\.url) : [entry.url]
        return dragProvider(urls, type: Self.fileDrag)
    }

    func proxyProvider(for url: URL) -> NSItemProvider {
        dragProvider([url], type: Self.directoryProxy)
    }

    private func dragProvider(_ urls: [URL], type: UTType) -> NSItemProvider {
        guard let first = urls.first else { return NSItemProvider() }
        let provider = NSItemProvider(object: first as NSURL)
        if let data = try? JSONEncoder().encode(urls) {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
                completion(data, nil)
                return nil
            }
        }
        return provider
    }

    func acceptDrop(_ providers: [NSItemProvider], pane: PaneModel) {
        guard let provider = providers.first else { return }
        let isProxy = provider.hasItemConformingToTypeIdentifier(Self.directoryProxy.identifier)
        let isInternal = provider.hasItemConformingToTypeIdentifier(Self.fileDrag.identifier)
        let dest = pane.url
        if isProxy || isInternal {
            let type = isProxy ? Self.directoryProxy : Self.fileDrag
            let op: TransferOp = NSEvent.modifierFlags.contains(.option) ? .copy : .move
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { [weak self, weak pane] data, _ in
                guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data) else { return }
                Task { @MainActor in
                    guard let self, let pane, self.panes.contains(where: { $0.id == pane.id }) else { return }
                    if isProxy, let first = urls.first {
                        self.focus(pane)
                        pane.navigate(first)
                    } else {
                        self.transfer(op: op, sources: urls, dest: dest)
                    }
                }
            }
            return
        }

        let group = DispatchGroup()
        let results = DroppedURLs()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                defer { group.leave() }
                guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                results.append(url)
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.transfer(op: .copy, sources: results.urls, dest: dest)
        }
    }
}

private final class DroppedURLs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        values.append(url)
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
