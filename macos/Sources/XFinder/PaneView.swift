import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PaneView: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var dropTarget = false
    @State private var hoveredDropFolder: URL?
    @State private var confirmEmptyTrash = false
    @State private var showQuickFilters = false
    @FocusState private var filterFocused: Bool

    private var folderDropTypes: [UTType] { WorkspaceModel.acceptedDropTypes }

    var body: some View {
        VStack(spacing: 0) {
            if pane.tabs.count > 1 {
                paneTabStrip
            }
            if model.showPathBar || pane.editingPath {
                PathBar(pane: pane, index: index)
                    .zIndex(50)
            }
            HStack(spacing: 6) {
                TextField(
                    L("筛选或搜索", "Filter or search"),
                    text: $pane.filter
                )
                    .textFieldStyle(.roundedBorder)
                    .help(L(
                        "支持通配符（不区分大小写）：\n• * 匹配任意字符：*.mp3、老梁*.mp3、*2026*\n• ? 匹配单个字符：img_0?.png、v1.?.zip\n• 直接输入关键字默认模糊包含匹配，按回车全目录 Spotlight 搜索",
                        "Supports case-insensitive wildcards:\n• * matches any characters: *.mp3, report*.pdf, *2026*\n• ? matches a single character: img_0?.png, v1.?.zip\n• Plain text matches anywhere in the name; press Return for Spotlight search"
                    ))
                    .focused($filterFocused)
                    .onChange(of: pane.filterFocus) { _ in filterFocused = true }
                    .onChange(of: filterFocused) { focused in
                        if focused { model.focus(index) }
                    }
                    .onChange(of: pane.filter) { newValue in
                        if !newValue.isEmpty || pane.activeTag == nil {
                            pane.clearSearch()
                        }
                    }
                    .onSubmit {
                        if !pane.filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            model.focus(index)
                            model.searchCurrent()
                        }
                    }
                Toggle(L("含内容"), isOn: $pane.searchIncludeContent)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help(L("使用 Spotlight 搜索文件内容"))
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        showQuickFilters.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: pane.activeFilters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        if !pane.activeFilters.isEmpty {
                            Text("\(pane.activeFilters.count)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                        }
                    }
                    .foregroundStyle(pane.activeFilters.isEmpty ? Color.secondary : Color.accentColor)
                }
                .buttonStyle(.borderless)
                .help(L("按类型、大小或修改时间快捷筛选", "Quick filter by kind, size, or recency"))
                Button(L("搜索")) { model.focus(index); model.searchCurrent() }
                if pane.searchHits != nil { Button(L("清除搜索")) { pane.clearSearch() } }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            if showQuickFilters || !pane.activeFilters.isEmpty {
                QuickFilterBar(activeFilters: $pane.activeFilters)
            }
            if let activeTag = pane.activeTag {
                HStack(spacing: 8) {
                    if pane.openedTagFromAllTags {
                        Button {
                            model.openAllTags(in: pane)
                        } label: {
                            Label(L("所有标签", "All Tags"), systemImage: "chevron.left")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                    Circle()
                        .fill(tagColor(activeTag.color))
                        .frame(width: 9, height: 9)
                    Text(L("标签：\(activeTag.name)", "Tag: \(activeTag.name)"))
                        .font(.caption.weight(.semibold))
                    if pane.tagLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(L("共 \(pane.visible.count) 项", "\(pane.visible.count) item(s)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button(L("清除标签", "Clear Tag")) {
                        pane.clearSearch()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.bar)
            }
            if pane.url.standardizedFileURL == FileService.home.appendingPathComponent(".Trash").standardizedFileURL {
                HStack(spacing: 8) {
                    Text(L("废纸篓")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    let selectedURLs = pane.selectedEntries.map(\.url)
                    if selectedURLs.contains(where: { model.trashedOriginals[$0.standardizedFileURL] != nil }) {
                        Button(L("放回原处")) {
                            model.putBackFromTrash(selectedURLs)
                        }
                        .controlSize(.small)
                    }
                    Button(L("清倒废纸篓…")) { confirmEmptyTrash = true }
                        .controlSize(.small)
                        .disabled(pane.visible.isEmpty)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.bar)
                .alert(L("确认清倒废纸篓？"), isPresented: $confirmEmptyTrash) {
                    Button(L("取消"), role: .cancel) {}
                    Button(L("清倒"), role: .destructive) { model.emptyTrash() }
                } message: {
                    Text(L("废纸篓中的项目将被永久删除，无法撤销。"))
                }
            }
            Group {
                if pane.showingAllTags {
                    AllTagsManagerView(pane: pane)
                } else if let error = pane.error {
                    VStack(spacing: 8) {
                        Text(error).font(.headline)
                        Text(L("可以返回上一级，或重新输入路径。"))
                            .foregroundStyle(.secondary)
                        HStack {
                            Button(L("返回上一级")) { pane.goUp() }
                            Button(L("编辑路径")) {
                                model.editPath(in: pane)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else if (pane.loading || pane.tagLoading) && pane.visible.isEmpty {
                    ProgressView(pane.tagLoading ? L("正在查找标签项目…", "Finding tagged items…") : L("正在读取目录")).controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                } else if pane.visible.isEmpty {
                    let hasFilter = !pane.filter.isEmpty || !pane.activeFilters.isEmpty
                    VStack(spacing: 8) {
                        if let activeTag = pane.activeTag {
                            Text(L("没有标记为“\(activeTag.name)”的项目", "No items tagged \"\(activeTag.name)\""))
                                .font(.headline)
                            Text(L("可以先右键文件为其添加此标签。", "Right-click any file and choose Tags to apply this tag."))
                                .foregroundStyle(.secondary)
                            Button(L("返回文件夹", "Back to Folder")) {
                                pane.clearSearch()
                            }
                            .controlSize(.small)
                        } else {
                            Text(hasFilter ? L("没有符合筛选的项目") : L("此文件夹是空的"))
                                .font(.headline)
                            Text(hasFilter ? L("地址栏路径没有改变。") : L("可以从另一栏复制文件过来。"))
                                .foregroundStyle(.secondary)
                            if hasFilter {
                                Button(L("清除筛选", "Clear Filters")) {
                                    pane.filter = ""
                                    pane.activeFilters.removeAll()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else if pane.view == "icon" && pane.searchHits == nil {
                    iconGrid
                        .contentShape(Rectangle())
                } else if pane.view == "column" && pane.searchHits == nil {
                    ColumnBrowserView(pane: pane, index: index)
                } else if pane.view == "gallery" && pane.searchHits == nil {
                    GalleryBrowserView(pane: pane, index: index)
                } else {
                    listBody
                        .contentShape(Rectangle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .background(
            ZStack {
                if let themeBg = prefs.resolvedPaneColor {
                    themeBg
                } else {
                    Color(nsColor: .controlBackgroundColor)
                }
                if model.paneCount > 1 && controlActiveState == .key && model.active == index {
                    Color.accentColor.opacity(0.045)
                }
            }
            .contentShape(Rectangle())
        )
        .overlay {
            if dropTarget && hoveredDropFolder == nil {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(4)
            }
        }
        .overlay(alignment: .top) {
            if model.paneCount > 1 && controlActiveState == .key && model.active == index {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { model.focus(index) })
        .onDrop(of: folderDropTypes, isTargeted: $dropTarget) { providers in
            model.acceptDrop(providers, pane: pane)
            return true
        }
    }

    private var paneTabStrip: some View {
        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(pane.tabs) { tab in
                        let isActive = tab.id == pane.activeTabID
                        HStack(spacing: 4) {
                            Button {
                                model.focus(index)
                                pane.selectTab(tab.id)
                            } label: {
                                Text(tab.title)
                                    .font(.caption)
                                    .fontWeight(isActive ? .semibold : .regular)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 140)
                            }
                            .buttonStyle(.plain)
                            .help(tab.url.path)

                            Button {
                                model.focus(index)
                                pane.closeTab(tab.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(L("关闭标签页"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isActive ? Color(nsColor: .controlBackgroundColor) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                        .overlay {
                            if isActive {
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            Button {
                model.focus(index)
                pane.addTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(L("新建标签页") + " (⌘T)")
            .padding(.trailing, 4)
        }
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var listBody: some View {
        OutlineFileListView(pane: pane, index: index, model: model)
    }

    @ViewBuilder
    private func rowView(for entry: FileEntry, isSearchMode: Bool, isCut: Bool) -> some View {
        let baseRow = FileRow(
            entry: entry,
            iconSize: pane.iconSize,
            dateColumnWidth: pane.dateColumnWidth,
            sizeColumnWidth: pane.sizeColumnWidth,
            compactRows: pane.compactRows,
            isSearchMode: isSearchMode,
            isRenaming: pane.renaming == entry.url,
            isDropTarget: hoveredDropFolder == entry.url,
            paneCount: model.paneCount,
            renameText: $pane.renameText,
            loadApplications: entry.isDirectory ? { [] } : { model.applications(for: entry.url) },
            onTap: { handleEntryTap(entry) },
            onOpen: { model.open(entry, in: pane) },
            onOpenInNewTab: entry.isDirectory ? {
                let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                model.openInNewTab(target, in: pane)
            } : nil,
            onOpenWith: { appURL in
                ensureSelected(entry)
                model.open(pane.selectedEntries.map(\.url), withApplication: appURL)
            },
            onCopyPath: { model.copyPaths([entry.url]) },
            onCopyURL: { model.copyPaths([entry.url], asURL: true) },
            onDuplicate: {
                ensureSelected(entry)
                model.duplicateSelection()
            },
            onMakeSymlink: {
                ensureSelected(entry)
                model.makeSymlinkSelection()
            },
            onCompress: {
                ensureSelected(entry)
                model.compressSelection()
            },
            onExtract: FileService.isExtractableArchive(entry.url) ? {
                model.focus(pane)
                model.extractArchive(entry.url)
            } : nil,
            onBrowseArchive: FileService.isExtractableArchive(entry.url) ? {
                model.focus(pane)
                model.browseArchive(entry.url)
            } : nil,
            onToggleTag: { color in
                ensureSelected(entry)
                model.toggleQuickTag(color)
            },
            onEditTags: {
                ensureSelected(entry)
                model.editTags()
            },
            onSendToOther: { op in
                ensureSelected(entry)
                model.sendToOther(op)
            },
            onPreview: { model.preview([entry.url]) },
            onStartRename: {
                ensureSelected(entry)
                if pane.selection.count >= 2 {
                    model.startBatchRename()
                } else {
                    pane.renameText = entry.name
                    pane.renaming = entry.url
                }
            },
            onCommitRename: {
                model.focus(pane)
                model.commitRename()
            },
            onCancelRename: { pane.renaming = nil },
            onNewFile: {
                model.focus(pane)
                model.create(folder: false)
            },
            onOpenInEditor: {
                ensureSelected(entry)
                model.openInPreferredEditor(pane.selectedEntries.map(\.url))
            },
            onOpenTerminal: {
                model.openTerminal(at: entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent())
            },
            onTrash: {
                ensureSelected(entry)
                model.trashSelection()
            },
            onReveal: {
                model.focus(pane)
                model.reveal(entry.url)
            }
        )
        .tag(entry.url)
        .opacity(isCut ? 0.4 : 1)
        .onDrag { model.fileProvider(for: entry, in: pane) }

        if entry.isDirectory {
            let targetURL = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            baseRow.onDrop(
                of: folderDropTypes,
                delegate: FolderRowDropDelegate(
                    acceptedTypes: folderDropTypes,
                    onTargeted: { targeted in
                        hoveredDropFolder = targeted ? entry.url : (hoveredDropFolder == entry.url ? nil : hoveredDropFolder)
                    },
                    onSpringLoad: {
                        hoveredDropFolder = nil
                        model.focus(pane)
                        pane.navigate(targetURL)
                    },
                    onPerform: { providers in
                        hoveredDropFolder = nil
                        model.acceptDrop(providers, pane: pane, into: targetURL)
                        return true
                    }
                )
            )
        } else {
            baseRow
        }
    }

    private var iconGrid: some View {
        let cutSet = Set(model.cut)
        let cellMin = max(80, pane.iconSize + 34)
        return GeometryReader { geometry in
            let available = max(1, geometry.size.width - 24)
            let cols = max(1, Int((available + 12) / (cellMin + 12)))
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: cellMin))], spacing: 12) {
                        ForEach(pane.visible) { entry in
                            iconCell(for: entry, isCut: cutSet.contains(entry.url))
                                .id(entry.url)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: pane.scrollTarget) { target in
                    if let target {
                        scrollProxy.scrollTo(target)
                    }
                }
            }
            .onAppear { pane.iconGridColumns = cols }
            .onChange(of: cols) { pane.iconGridColumns = $0 }
        }
    }

    @ViewBuilder
    private func iconCell(for entry: FileEntry, isCut: Bool) -> some View {
        let isDropHover = hoveredDropFolder == entry.url
        let baseCell = VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                FileThumbnailView(entry: entry, size: pane.iconSize)
                if entry.iCloudStatus == .notDownloaded {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(3)
                        .background(.ultraThinMaterial, in: Circle())
                        .help(L("仅保存在 iCloud（打开以下载）", "Stored in iCloud (open to download)"))
                }
            }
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
                HStack(spacing: 3) {
                    if !entry.tags.isEmpty {
                        HStack(spacing: 2) {
                            ForEach(entry.tags.prefix(3), id: \.self) { tag in
                                Circle()
                                    .fill(tagColor(tag.color))
                                    .frame(width: 6, height: 6)
                            }
                        }
                    }
                    Text(entry.displayName)
                        .font(.caption)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(6)
        .background(
            isDropHover
                ? Color.accentColor.opacity(0.28)
                : (pane.selection.contains(entry.url) ? Color.accentColor.opacity(0.18) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay {
            if isDropHover {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 1.5)
            }
        }
        .opacity(isCut ? 0.4 : 1)
        .onTapGesture { handleEntryTap(entry) }
        .onDrag { model.fileProvider(for: entry, in: pane) }
        .contextMenu {
            Button(L("打开")) { model.open(entry, in: pane) }
            if entry.isDirectory {
                Button(L("在新标签页中打开")) {
                    let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                    model.openInNewTab(target, in: pane)
                }
            }
            if entry.isPackage {
                Button(L("显示包内容")) {
                    let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
                    model.focus(pane)
                    pane.navigate(target)
                }
            }
            if !entry.isDirectory && !entry.isPackage {
                let apps = model.applications(for: entry.url)
                if !apps.isEmpty {
                    Menu(L("打开方式")) {
                        ForEach(apps, id: \.self) { appURL in
                            Button(appURL.deletingPathExtension().lastPathComponent) {
                                ensureSelected(entry)
                                model.open(pane.selectedEntries.map(\.url), withApplication: appURL)
                            }
                        }
                    }
                }
            }
            Button(L("复制副本")) { ensureSelected(entry); model.duplicateSelection() }
            Button(L("制作替身")) { ensureSelected(entry); model.makeSymlinkSelection() }
            Button(L("压缩为 ZIP")) { ensureSelected(entry); model.compressSelection() }
            if FileService.isExtractableArchive(entry.url) {
                Button(L("解压到此位置")) { model.focus(pane); model.extractArchive(entry.url) }
                Button(L("浏览归档内容…")) { model.focus(pane); model.browseArchive(entry.url) }
            }
            Divider()
            Menu(L("标签")) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Button {
                        ensureSelected(entry)
                        model.toggleQuickTag(color)
                    } label: {
                        Label {
                            Text(L(color.displayName))
                        } icon: {
                            Image(nsImage: TagColorSwatch.menuSymbolImage(for: color))
                        }
                    }
                }
                Divider()
                Button(L("编辑标签…")) { ensureSelected(entry); model.editTags() }
            }
            Button(L("复制路径")) { model.copyPaths([entry.url]) }
            Button(L("加入暂存篮")) {
                ensureSelected(entry)
                model.addToDropStack(pane.selectedEntries.map(\.url))
            }
            Button(L("快速查看")) { model.preview([entry.url]) }
            if pane.selection.count >= 2 && pane.selection.contains(entry.url) {
                Button(L("批量重命名…")) { model.focus(pane); model.startBatchRename() }
            } else {
                Button(L("重新命名")) {
                    model.focus(pane)
                    pane.selection = [entry.url]
                    pane.renameText = entry.name
                    pane.renaming = entry.url
                }
            }
            Button(L("移到废纸篓")) { ensureSelected(entry); model.trashSelection() }
        }

        if entry.isDirectory {
            let targetURL = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            baseCell.onDrop(
                of: folderDropTypes,
                delegate: FolderRowDropDelegate(
                    acceptedTypes: folderDropTypes,
                    onTargeted: { targeted in
                        hoveredDropFolder = targeted ? entry.url : (hoveredDropFolder == entry.url ? nil : hoveredDropFolder)
                    },
                    onSpringLoad: {
                        hoveredDropFolder = nil
                        model.focus(pane)
                        pane.navigate(targetURL)
                    },
                    onPerform: { providers in
                        hoveredDropFolder = nil
                        model.acceptDrop(providers, pane: pane, into: targetURL)
                        return true
                    }
                )
            )
        } else {
            baseCell
        }
    }

    private func handleEntryTap(_ entry: FileEntry) {
        model.focus(index)
        let flags = NSEvent.modifierFlags
        if !flags.contains(.command), !flags.contains(.shift), pane.isDoubleClick(on: entry.url) {
            model.open(entry, in: pane)
            return
        }
        pane.select(
            url: entry.url,
            extendRange: flags.contains(.shift),
            toggle: flags.contains(.command)
        )
    }

    private func ensureSelected(_ entry: FileEntry) {
        model.focus(pane)
        if !pane.selection.contains(entry.url) {
            pane.select(url: entry.url, extendRange: false, toggle: false)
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

private final class SpringLoadTimer {
    private var workItem: DispatchWorkItem?

    func schedule(delay: TimeInterval = 0.7, action: @escaping () -> Void) {
        workItem?.cancel()
        let item = DispatchWorkItem(block: action)
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        workItem?.cancel()
        workItem = nil
    }
}

private struct FolderRowDropDelegate: DropDelegate {
    let acceptedTypes: [UTType]
    let onTargeted: (Bool) -> Void
    let onSpringLoad: () -> Void
    let onPerform: ([NSItemProvider]) -> Bool
    private let timer = SpringLoadTimer()

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: acceptedTypes)
    }

    func dropEntered(info: DropInfo) {
        onTargeted(true)
        timer.schedule {
            onSpringLoad()
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let isCopy = NSEvent.modifierFlags.contains(.option)
            || !info.hasItemsConforming(to: [WorkspaceModel.fileDrag])
        return DropProposal(operation: isCopy ? .copy : .move)
    }

    func dropExited(info: DropInfo) {
        timer.cancel()
        onTargeted(false)
    }

    func performDrop(info: DropInfo) -> Bool {
        timer.cancel()
        onTargeted(false)
        return onPerform(info.itemProviders(for: acceptedTypes))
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
        .help(L("点击排序，拖动分隔符调整列宽", "Click to sort, drag divider to resize column"))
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
    let iconSize: Double
    let dateColumnWidth: Double
    let sizeColumnWidth: Double
    let compactRows: Bool
    let isSearchMode: Bool
    let isRenaming: Bool
    let isDropTarget: Bool
    let paneCount: Int
    @Binding var renameText: String
    let loadApplications: () -> [URL]
    let onTap: () -> Void
    let onOpen: () -> Void
    var onOpenInNewTab: (() -> Void)? = nil
    let onOpenWith: (URL) -> Void
    let onCopyPath: () -> Void
    let onCopyURL: () -> Void
    let onDuplicate: () -> Void
    let onMakeSymlink: () -> Void
    let onCompress: () -> Void
    let onExtract: (() -> Void)?
    var onBrowseArchive: (() -> Void)? = nil
    let onToggleTag: (TagColor) -> Void
    let onEditTags: () -> Void
    let onSendToOther: (TransferOp) -> Void
    let onPreview: () -> Void
    let onStartRename: () -> Void
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void
    let onNewFile: () -> Void
    let onOpenInEditor: () -> Void
    let onOpenTerminal: () -> Void
    let onTrash: () -> Void
    let onReveal: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: fileIcon(for: entry))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
            if isRenaming {
                let length = (entry.name as NSString).length
                let ext = (entry.name as NSString).pathExtension
                let suffix = entry.isDirectory || ext.isEmpty ? 0 : (ext as NSString).length + 1
                EditableField(
                    text: $renameText,
                    selectLength: length - suffix,
                    onSubmit: onCommitRename,
                    onCancel: onCancelRename
                )
                .frame(height: 23)
            } else {
                Text(entry.name)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.url.path)
            }
            if !entry.tags.isEmpty {
                HStack(spacing: 3) {
                    ForEach(entry.tags.prefix(3), id: \.self) { tag in
                        Circle()
                            .fill(tagColor(tag.color))
                            .frame(width: 7, height: 7)
                            .help(tag.name)
                    }
                }
            }
            Button(action: onCopyPath) {
                Image(systemName: "doc.on.doc").imageScale(.small)
            }
            .buttonStyle(.borderless)
            .help(L("复制此项路径", "Copy item path"))
            .opacity(hovered ? 1 : 0)
            .allowsHitTesting(hovered)
            .accessibilityHidden(!hovered)
            if isSearchMode {
                Button(entry.url.path, action: onReveal)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.url.path)
            } else {
                Text(entry.modified.formatted(date: .abbreviated, time: .shortened))
                    .frame(width: dateColumnWidth, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(entry.isDirectory && entry.targetPath == nil ? "目录" : (entry.isPackage && entry.size < 0 ? "—" : FileService.formatBytes(entry.size)))
                    .frame(width: sizeColumnWidth, alignment: .trailing)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .font(.system(size: 13))
        .padding(.vertical, compactRows ? 0 : 3)
        .background(
            isDropTarget ? Color.accentColor.opacity(0.22) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onHover { hovered = $0 }
        .contextMenu {
            Button(L("打开"), action: onOpen)
            if let onOpenInNewTab {
                Button(L("在新标签页中打开"), action: onOpenInNewTab)
            }
            let apps = loadApplications()
            if !apps.isEmpty {
                Menu(L("打开方式")) {
                    ForEach(apps, id: \.self) { appURL in
                        Button(appURL.deletingPathExtension().lastPathComponent) {
                            onOpenWith(appURL)
                        }
                    }
                }
            }
            Button(L("复制副本"), action: onDuplicate)
            Button(L("制作替身"), action: onMakeSymlink)
            Button(L("压缩为 ZIP"), action: onCompress)
            if let onExtract {
                Button(L("解压到此位置"), action: onExtract)
                if let onBrowseArchive { Button(L("浏览归档内容…"), action: onBrowseArchive) }
            }
            Divider()
            Menu(L("标签")) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Button {
                        onToggleTag(color)
                    } label: {
                        Label {
                            Text(L(color.displayName))
                        } icon: {
                            Image(nsImage: TagColorSwatch.menuSymbolImage(for: color))
                        }
                    }
                }
                Divider()
                Button(L("编辑标签…"), action: onEditTags)
            }
            Button(L("复制路径"), action: onCopyPath)
            Button(L("复制为 URL"), action: onCopyURL)
            if paneCount > 1 {
                Button(L("复制到另一栏")) { onSendToOther(.copy) }
                Button(L("移动到另一栏")) { onSendToOther(.move) }
            }
            Divider()
            Button(L("快速查看"), action: onPreview)
            Button(L("重新命名"), action: onStartRename)
            Button(L("新建文件"), action: onNewFile)
            Button(
                L("用 \(AppPreferences.shared.preferredEditor.displayName) 打开", "Open in \(AppPreferences.shared.preferredEditor.displayName)"),
                action: onOpenInEditor
            )
            Button(L("在终端中打开"), action: onOpenTerminal)
            Button(L("移到废纸篓"), action: onTrash)
        }
    }
}
