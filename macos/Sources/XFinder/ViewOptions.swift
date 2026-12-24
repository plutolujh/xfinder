import AppKit
import SwiftUI

@MainActor
struct ViewOptions: View {
    @ObservedObject var pane: PaneModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Picker(L("视图"), selection: $pane.view) {
                Text(L("图标")).tag("icon")
                Text(L("列表")).tag("list")
                Text(L("分栏")).tag("column")
                Text(L("画廊")).tag("gallery")
            }
            if pane.view == "icon" {
                HStack(spacing: 8) {
                    Slider(value: $pane.iconSize, in: 24...256) { Text(L("图标大小")) }
                    Text("\(Int(pane.iconSize.rounded())) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } else if pane.view == "list" {
                HStack(spacing: 8) {
                    Slider(value: $pane.iconSize, in: 14...48) { Text(L("行内图标")) }
                    Text("\(Int(pane.iconSize.rounded())) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Picker(L("行高"), selection: $pane.compactRows) {
                    Text(L("舒适")).tag(false)
                    Text(L("紧凑")).tag(true)
                }
                Toggle(L("计算所有文件夹大小", "Calculate All Folder Sizes"), isOn: $pane.calculateFolderSizes)
                Section(L("显示列")) {
                    ForEach(ListColumn.allCases) { column in
                        Toggle(column.title, isOn: Binding(
                            get: { pane.visibleColumns.contains(column) },
                            set: { enabled in
                                if enabled { pane.visibleColumns.insert(column) }
                                else { pane.visibleColumns.remove(column) }
                            }
                        ))
                    }
                }
            } else {
                Text(pane.view == "column"
                    ? L("分栏视图支持多级目录横向展开与右侧预览。", "Column view expands folders horizontally with a preview column.")
                    : L("画廊视图支持上方大图预览与下方胶片条快速切换。", "Gallery view pairs a large preview stage with a horizontal filmstrip."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(L("显示隐藏文件"), isOn: $pane.showHidden)
            HStack {
                Button(L("用作默认")) {
                    UserDefaults.standard.set(pane.view, forKey: "xfinder.defaultView")
                    UserDefaults.standard.set(pane.iconSize, forKey: "xfinder.defaultIconSize." + pane.view)
                    UserDefaults.standard.set(pane.compactRows, forKey: "xfinder.defaultCompactRows")
                    UserDefaults.standard.set(pane.calculateFolderSizes, forKey: "xfinder.defaultCalculateFolderSizes")
                }
                Spacer()
                Button(L("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 375)
    }
}

struct TagEdit: Identifiable {
    let id = UUID()
    let urls: [URL]
    let tags: [String]
}

@MainActor
struct TagsSheet: View {
    let request: TagEdit
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var newTagColor: TagColor = .gray
    @State private var applying = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.urls.count == 1 ? L("编辑 Finder 标签") : L("为所选项目设置 Finder 标签")).font(.headline)
            TextField(L("用逗号分隔标签"), text: $text)
                .textFieldStyle(.roundedBorder)
            Picker(L("新标签颜色"), selection: $newTagColor) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Label {
                        Text(L(color.displayName))
                    } icon: {
                        Image(nsImage: TagColorSwatch.image(for: color))
                    }
                    .tag(color)
                }
            }
            HStack(spacing: 10) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Button {
                        selectColorSwatch(color)
                    } label: {
                        HStack(spacing: 4) {
                            Text(L(color.displayName))
                                .font(.caption)
                            Circle()
                                .fill(tagColor(color))
                                .frame(width: 10, height: 10)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            newTagColor == color ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .stroke(newTagColor == color ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: newTagColor == color ? 1.2 : 0.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(L(color.displayName))
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("应用")) { apply() }.keyboardShortcut(.defaultAction).disabled(applying)
            }
        }
        .padding(16)
        .frame(width: 470)
        .onAppear {
            text = request.tags.map { FinderTag(resourceName: $0).name }.joined(separator: "，")
        }
    }

    private func selectColorSwatch(_ color: TagColor) {
        newTagColor = color
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultColorNames = Set(TagColor.allCases.map(\.displayName))
        if trimmed.isEmpty || defaultColorNames.contains(trimmed) {
            text = color.displayName
        }
    }

    private func apply() {
        let names = text.split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let tags = FinderTag.resolvedResourceNames(
            for: names,
            existing: request.tags,
            newTagColor: newTagColor
        )
        let urls = request.urls
        applying = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result {
                    for url in urls {
                        try FileService.setTagResourceNames(tags, on: url)
                    }
                }
            }.value
            applying = false
            switch result {
            case .success:
                dismiss()
                model.notifyDirectories(urls.map { $0.deletingLastPathComponent() })
                model.show("已更新 Finder 标签")
                model.refreshPlaces()
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }
}

/// Finder-style inline All Tags management layout rendered directly inside the active pane,
/// featuring sortable & resizable columns plus a live Master–Detail sub-pane showing tagged items.
struct AllTagsManagerView: View {
    private enum SortColumn {
        case name, color, source
    }

    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel
    @State private var query = ""
    @State private var selectedTag: TagGroup?
    @State private var hoveredTagID: String?
    @State private var renamingTag: TagGroup?
    @State private var renameText = ""
    @State private var deletingTag: TagGroup?
    @State private var hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()

    // Sort & resizable column widths
    @State private var sortColumn: SortColumn = .name
    @State private var sortAscending = true
    @State private var tagColWidth: CGFloat = 160
    @State private var colorColWidth: CGFloat = 86
    @State private var sourceColWidth: CGFloat = 114
    @State private var actionsColWidth: CGFloat = 100
    @State private var dragStartWidth: CGFloat?

    // Master–Detail tagged items sub-pane
    @State private var detailHeight: CGFloat = 210
    @State private var dragStartDetailHeight: CGFloat?
    @State private var previewEntries: [FileEntry] = []
    @State private var previewCache: [String: [FileEntry]] = [:]
    @State private var previewLoading = false
    @State private var previewTask: Task<Void, Never>?
    @State private var selectedPreviewURL: URL?
    @State private var lastTagTapID: String?
    @State private var lastTagTapTime: Date = .distantPast
    @State private var lastPreviewTapURL: URL?
    @State private var lastPreviewTapTime: Date = .distantPast

    private var sidebarTagNames: Set<String> {
        Set(model.tagGroups.map(\.name))
    }

    private var filteredAndSortedTags: [TagGroup] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty
            ? model.allTagGroups
            : model.allTagGroups.filter { $0.name.lowercased().contains(q) }
        let sidebarSet = sidebarTagNames
        return base.sorted { a, b in
            let order: ComparisonResult
            switch sortColumn {
            case .name:
                order = a.name.localizedStandardCompare(b.name)
            case .color:
                let ca = L(a.color.displayName)
                let cb = L(b.color.displayName)
                let primary = ca.localizedStandardCompare(cb)
                order = primary == .orderedSame ? a.name.localizedStandardCompare(b.name) : primary
            case .source:
                let sa = sidebarSet.contains(a.name) ? 0 : 1
                let sb = sidebarSet.contains(b.name) ? 0 : 1
                if sa != sb {
                    order = sa < sb ? .orderedAscending : .orderedDescending
                } else {
                    order = a.name.localizedStandardCompare(b.name)
                }
            }
            return sortAscending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                // Header toolbar
                HStack(spacing: 8) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                    Text(L("所有标签", "All Tags"))
                        .font(.headline)
                    Text(L("共 \(filteredAndSortedTags.count) 个", "\(filteredAndSortedTags.count)"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())

                    Spacer(minLength: 8)

                    TextField(L("筛选标签…", "Filter tags…"), text: $query)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 180)

                    Button {
                        hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()
                        previewCache.removeAll()
                        model.refreshPlaces()
                        if let selectedTag { loadPreview(for: selectedTag, forceRefresh: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(L("从 Finder 与 Spotlight 刷新标签", "Refresh tags from Finder & Spotlight"))

                    Button(L("返回文件夹", "Back to Folder")) {
                        pane.clearSearch()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)

                Divider()

                if !hasFullDiskAccess {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(Color.accentColor)
                        Text(L(
                            "开启「完全磁盘访问权限」可同步 Finder 里的全部自定义与 iCloud 标签。",
                            "Enable Full Disk Access to sync all custom & iCloud Finder tags."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("打开设置…", "Open Settings…")) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.08))
                    Divider()
                }

                // Sortable & resizable column header
                HStack(spacing: 0) {
                    sortableHeader(L("标签", "Tag"), column: .name, alignment: .leading)
                        .frame(width: tagColWidth, alignment: .leading)

                    columnResizer(width: $tagColWidth, minWidth: 64, maxWidth: 420, invertDelta: false)

                    sortableHeader(L("颜色", "Color"), column: .color, alignment: .leading)
                        .frame(width: colorColWidth, alignment: .leading)

                    columnResizer(width: $colorColWidth, minWidth: 56, maxWidth: 180, invertDelta: false)

                    sortableHeader(L("来源", "Source"), column: .source, alignment: .leading)
                        .frame(width: sourceColWidth, alignment: .leading)

                    columnResizer(width: $sourceColWidth, minWidth: 72, maxWidth: 220, invertDelta: false)

                    Text(L("操作", "Actions"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .frame(minWidth: actionsColWidth, maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))

                Divider()

                // Upper pane: All Tags table
                if filteredAndSortedTags.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tag.slash")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text(L("没有匹配的标签", "No matching tags"))
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(filteredAndSortedTags) { tag in
                                tagRow(tag)
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Draggable horizontal splitter between Tags list and Tagged Items sub-pane
                ZStack {
                    Divider()
                    Rectangle()
                        .fill(Color.clear)
                        .frame(height: 8)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    let base = dragStartDetailHeight ?? detailHeight
                                    if dragStartDetailHeight == nil { dragStartDetailHeight = detailHeight }
                                    let maxH = max(140, geo.size.height * 0.65)
                                    detailHeight = min(maxH, max(120, base - value.translation.height))
                                }
                                .onEnded { _ in
                                    dragStartDetailHeight = nil
                                }
                        )
                }
                .frame(height: 8)

                // Lower sub-pane: Tagged files & folders for the selected tag
                taggedItemsSubPane
                    .frame(height: min(detailHeight, max(140, geo.size.height * 0.65)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()
            model.refreshPlaces()
            if selectedTag == nil, let first = filteredAndSortedTags.first {
                selectTag(first)
            }
        }
        .onDisappear {
            previewTask?.cancel()
            previewTask = nil
        }
        .alert(L("重命名标签", "Rename Tag"), isPresented: Binding(
            get: { renamingTag != nil },
            set: { if !$0 { renamingTag = nil } }
        )) {
            TextField(L("新标签名称", "New tag name"), text: $renameText)
            Button(L("取消", "Cancel"), role: .cancel) { renamingTag = nil }
            Button(L("重命名", "Rename")) {
                if let tag = renamingTag {
                    model.renameFinderTag(tag, to: renameText)
                }
                renamingTag = nil
            }
        } message: {
            if let tag = renamingTag {
                Text(L("将本地文件中所有「\(tag.name)」标签重命名为：", "Rename \"\(tag.name)\" across all tagged local files:"))
            }
        }
        .alert(L("移除标签？", "Remove Tag?"), isPresented: Binding(
            get: { deletingTag != nil },
            set: { if !$0 { deletingTag = nil } }
        )) {
            Button(L("取消", "Cancel"), role: .cancel) { deletingTag = nil }
            Button(L("移除", "Remove"), role: .destructive) {
                if let tag = deletingTag {
                    model.deleteFinderTag(tag)
                }
                deletingTag = nil
            }
        } message: {
            if let tag = deletingTag {
                Text(L("将从所有已标记的本地文件中移除「\(tag.name)」标签（不会删除文件本身）。", "This removes \"\(tag.name)\" from all tagged local files (files themselves are not deleted)."))
            }
        }
    }

    private func sortableHeader(_ title: String, column: SortColumn, alignment: Alignment) -> some View {
        Button {
            if sortColumn == column {
                sortAscending.toggle()
            } else {
                sortColumn = column
                sortAscending = true
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(sortColumn == column ? .primary : .secondary)
                if sortColumn == column {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func columnResizer(width: Binding<CGFloat>, minWidth: CGFloat, maxWidth: CGFloat, invertDelta: Bool) -> some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(0.6))
            .frame(width: 1, height: 14)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let base = dragStartWidth ?? width.wrappedValue
                        if dragStartWidth == nil { dragStartWidth = width.wrappedValue }
                        let delta = invertDelta ? -value.translation.width : value.translation.width
                        width.wrappedValue = min(maxWidth, max(minWidth, base + delta))
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                    }
            )
    }

    private func selectTag(_ tag: TagGroup) {
        guard selectedTag?.id != tag.id else { return }
        selectedTag = tag
        selectedPreviewURL = nil
        if let cached = previewCache[tag.id] {
            previewTask?.cancel()
            previewLoading = false
            previewEntries = cached
            return
        }
        loadPreview(for: tag, forceRefresh: false)
    }

    private func loadPreview(for tag: TagGroup, forceRefresh: Bool = false) {
        previewTask?.cancel()
        if !forceRefresh, let cached = previewCache[tag.id] {
            previewEntries = cached
            previewLoading = false
            return
        }
        previewLoading = true
        previewTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                await FileService.taggedItems(tag)
            }.value
            guard !Task.isCancelled else { return }
            let sorted = result.entries.sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            previewCache[tag.id] = sorted
            guard selectedTag?.id == tag.id else { return }
            previewEntries = sorted
            previewLoading = false
        }
    }

    @ViewBuilder
    private var taggedItemsSubPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let tag = selectedTag {
                    Circle()
                        .fill(tagColor(tag.color))
                        .frame(width: 9, height: 9)
                    Text(tag.name)
                        .font(.caption.weight(.semibold))
                    if previewLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(L("共 \(previewEntries.count) 项", "\(previewEntries.count) item(s)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("在当前栏全屏查看", "Open in Pane")) {
                        model.openTag(tag, in: pane, fromAllTags: true)
                    }
                    .controlSize(.mini)
                    .disabled(previewEntries.isEmpty)
                } else {
                    Text(L("点击上方任意标签查看对应的文件与文件夹", "Select a tag above to view its tagged files and folders"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)

            Divider()

            if selectedTag == nil {
                Text(L("选择左侧或上方标签以预览项目", "Select a tag to preview matching items"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if previewLoading && previewEntries.isEmpty {
                ProgressView(L("正在查找标签项目…", "Finding tagged items…"))
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if previewEntries.isEmpty {
                VStack(spacing: 4) {
                    Text(L("当前没有标记此标签的本地文件或文件夹", "No local files or folders with this tag"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(previewEntries) { entry in
                            taggedPreviewRow(entry)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    private func taggedPreviewRow(_ entry: FileEntry) -> some View {
        let isSelected = selectedPreviewURL == entry.url
        return HStack(spacing: 8) {
            Image(nsImage: fileIcon(for: entry))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
            Text(entry.displayName)
                .font(.system(size: 13))
                .lineLimit(1)
            if !entry.tags.isEmpty {
                HStack(spacing: 3) {
                    ForEach(entry.tags.prefix(3), id: \.self) { t in
                        Circle()
                            .fill(tagColor(t.color))
                            .frame(width: 7, height: 7)
                    }
                }
            }
            Spacer(minLength: 8)
            Text(entry.url.deletingLastPathComponent().path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
            in: RoundedRectangle(cornerRadius: 5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            let now = Date()
            if lastPreviewTapURL == entry.url,
               now.timeIntervalSince(lastPreviewTapTime) <= NSEvent.doubleClickInterval {
                lastPreviewTapURL = nil
                pane.clearSearch()
                model.open(entry, in: pane)
            } else {
                lastPreviewTapURL = entry.url
                lastPreviewTapTime = now
                selectedPreviewURL = entry.url
            }
        }
        .contextMenu {
            Button(L("打开")) {
                pane.clearSearch()
                model.open(entry, in: pane)
            }
            Button(L("在所在文件夹中显示", "Reveal in Folder")) {
                pane.clearSearch()
                pane.navigate(entry.url.deletingLastPathComponent())
                pane.selection = [entry.url]
                pane.scrollTarget = entry.url
            }
            Button(L("快速查看")) {
                model.preview([entry.url])
            }
            Divider()
            Button(L("复制路径")) {
                model.copyPaths([entry.url])
            }
        }
    }

    private func tagRow(_ tag: TagGroup) -> some View {
        let isSelected = selectedTag?.id == tag.id
        let isHovered = hoveredTagID == tag.id
        let isSidebar = sidebarTagNames.contains(tag.name)

        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle()
                    .fill(tagColor(tag.color))
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                Text(tag.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .frame(width: tagColWidth + 7, alignment: .leading)

            Text(L(tag.color.displayName))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(width: colorColWidth + 7, alignment: .leading)

            Text(isSidebar ? L("侧边栏", "Sidebar") : L("Finder / 自定义", "Finder / Custom"))
                .font(.caption)
                .foregroundStyle(isSidebar ? Color.accentColor : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(width: sourceColWidth + 7, alignment: .leading)

            HStack(spacing: 6) {
                Button {
                    model.openTag(tag, in: pane, fromAllTags: true)
                } label: {
                    Image(systemName: "arrow.right.circle")
                        .font(.system(size: 13))
                }
                .buttonStyle(.borderless)
                .help(L("在当前栏打开此标签的文件", "Open tagged files in pane"))

                Button {
                    renameText = tag.name
                    renamingTag = tag
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help(L("重命名标签…", "Rename tag…"))

                Button {
                    deletingTag = tag
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(L("从文件中移除此标签…", "Remove tag from files…"))
            }
            .opacity(isHovered || isSelected ? 1.0 : 0.45)
            .padding(.horizontal, 6)
            .frame(minWidth: actionsColWidth, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(
            isSelected
                ? Color.accentColor.opacity(0.18)
                : (isHovered ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredTagID = inside ? tag.id : (hoveredTagID == tag.id ? nil : hoveredTagID)
        }
        .onTapGesture {
            let now = Date()
            if lastTagTapID == tag.id,
               now.timeIntervalSince(lastTagTapTime) <= NSEvent.doubleClickInterval {
                lastTagTapID = nil
                model.openTag(tag, in: pane, fromAllTags: true)
            } else {
                lastTagTapID = tag.id
                lastTagTapTime = now
                selectTag(tag)
            }
        }
        .contextMenu {
            Button(L("查看标记的项目", "Show Tagged Items")) {
                model.openTag(tag, in: pane, fromAllTags: true)
            }
            Divider()
            Menu(L("更改颜色", "Change Color")) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Button {
                        model.recolorFinderTag(tag, to: color)
                    } label: {
                        Label {
                            Text(L(color.displayName))
                        } icon: {
                            Image(nsImage: TagColorSwatch.menuSymbolImage(for: color))
                        }
                    }
                }
            }
            Button(L("重命名标签…", "Rename Tag…")) {
                renameText = tag.name
                renamingTag = tag
            }
            Divider()
            Button(L("从所有文件中移除标签…", "Remove Tag from All Files…"), role: .destructive) {
                deletingTag = tag
            }
        }
    }
}
