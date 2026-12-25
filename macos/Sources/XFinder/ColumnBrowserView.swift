import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ColumnBrowserView: View {
    private struct ColumnLevel: Identifiable {
        let id: URL
        var entries: [FileEntry]
        var selectedURL: URL?
        var error: String?
        var isLoading: Bool
    }

    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel

    @State private var downstreamColumns: [ColumnLevel] = []
    @State private var previewEntry: FileEntry?
    @State private var loadTask: Task<Void, Never>?
    @State private var lastClickURL: URL?
    @State private var lastClickTime: TimeInterval = 0
    @State private var hoveredDropFolder: URL?
    @State private var hoveredDropColumn: URL?

    private let columnWidth: CGFloat = 228
    private let dropTypes: [UTType] = [.fileURL, WorkspaceModel.fileDrag, WorkspaceModel.directoryProxy]

    var body: some View {
        ScrollViewReader { horizontalProxy in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    rootColumn
                        .frame(width: columnWidth)
                        .frame(maxHeight: .infinity)

                    ForEach(Array(downstreamColumns.enumerated()), id: \.element.id) { levelIndex, level in
                        Divider()
                        downstreamColumn(level: level, levelIndex: levelIndex)
                            .frame(width: columnWidth)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .overlay {
                                if hoveredDropColumn == level.id && hoveredDropFolder == nil {
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.accentColor, lineWidth: 2)
                                        .padding(2)
                                        .allowsHitTesting(false)
                                }
                            }
                            .onDrop(
                                of: dropTypes,
                                isTargeted: Binding(
                                    get: { hoveredDropColumn == level.id },
                                    set: { targeted in
                                        hoveredDropColumn = targeted ? level.id : (hoveredDropColumn == level.id ? nil : hoveredDropColumn)
                                    }
                                )
                            ) { providers in
                                hoveredDropColumn = nil
                                model.acceptDrop(providers, pane: pane, into: level.id)
                                return true
                            }
                            .id("col-\(level.id.path)")
                    }

                    if let previewEntry {
                        Divider()
                        previewColumn(for: previewEntry)
                            .frame(width: 248)
                            .frame(maxHeight: .infinity)
                            .id("col-preview")
                    }
                }
                .frame(maxHeight: .infinity, alignment: .topLeading)
            }
            .onChange(of: downstreamColumns.count) { _ in
                if let last = downstreamColumns.last {
                    horizontalProxy.scrollTo("col-\(last.id.path)", anchor: .trailing)
                }
            }
            .onChange(of: previewEntry?.url) { url in
                if url != nil { horizontalProxy.scrollTo("col-preview", anchor: .trailing) }
            }
        }
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .controlBackgroundColor))
        .onAppear { syncFromRootSelection() }
        .onChange(of: pane.url) { _ in
            loadTask?.cancel()
            downstreamColumns = []
            previewEntry = nil
        }
        .onChange(of: pane.selection) { _ in syncFromRootSelection() }
        .onReceive(NotificationCenter.default.publisher(for: .xfinderFilesChanged)) { note in
            guard let folders = note.userInfo?["folders"] as? [URL] else { return }
            let changed = Set(folders.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })

            // Prune any downstream column whose directory was renamed or deleted in another window
            if let missingIdx = downstreamColumns.firstIndex(where: { !FileManager.default.fileExists(atPath: $0.id.path) }) {
                downstreamColumns.removeSubrange(missingIdx...)
            }

            // Reload any remaining downstream column whose contents changed
            for (idx, level) in downstreamColumns.enumerated()
                where changed.contains(level.id.resolvingSymlinksInPath().standardizedFileURL.path) {
                reloadColumn(at: idx)
            }

            // Keep preview column in sync if the previewed file was renamed, deleted, or modified
            if let preview = previewEntry {
                let previewParent = preview.url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
                if !FileManager.default.fileExists(atPath: preview.url.path) {
                    previewEntry = nil
                } else if changed.contains(previewParent) {
                    let parentEntries = (try? FileService.list(preview.url.deletingLastPathComponent())) ?? []
                    previewEntry = parentEntries.first(where: { $0.url.standardizedFileURL == preview.url.standardizedFileURL })
                }
            }
        }
        .onDisappear { loadTask?.cancel() }
    }

    private var rootColumn: some View {
        let cutSet = Set(model.cut)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(pane.visible) { entry in
                        columnRow(
                            entry: entry,
                            levelIndex: nil,
                            isSelected: pane.selection.contains(entry.url),
                            isCut: cutSet.contains(entry.url),
                            onTap: { handleRootTap(entry) }
                        )
                        .id(entry.url)
                    }
                }
                .padding(4)
            }
            .onChange(of: pane.scrollRequestCount) { _ in
                if let target = pane.scrollTarget { proxy.scrollTo(target) }
            }
        }
    }

    @ViewBuilder
    private func downstreamColumn(level: ColumnLevel, levelIndex: Int) -> some View {
        let cutSet = Set(model.cut)
        if level.isLoading {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = level.error {
            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if level.entries.isEmpty {
            Text(L("空文件夹"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(level.entries) { entry in
                        columnRow(
                            entry: entry,
                            levelIndex: levelIndex,
                            isSelected: level.selectedURL == entry.url,
                            isCut: cutSet.contains(entry.url),
                            onTap: { handleDownstreamTap(entry, at: levelIndex) }
                        )
                    }
                }
                .padding(4)
            }
        }
    }

    @ViewBuilder
    private func columnRow(
        entry: FileEntry,
        levelIndex: Int?,
        isSelected: Bool,
        isCut: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        let isDropTarget = entry.isDirectory && hoveredDropFolder == entry.url
        let baseRow = HStack(spacing: 6) {
            Image(nsImage: fileIcon(for: entry))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
            Text(entry.displayName)
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !entry.tags.isEmpty {
                HStack(spacing: 2) {
                    ForEach(entry.tags.prefix(3), id: \.self) { tag in
                        Circle().fill(tagColor(tag.color)).frame(width: 6, height: 6)
                    }
                }
            }
            if entry.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            isDropTarget
                ? Color.accentColor.opacity(0.22)
                : (isSelected ? Color.accentColor : Color.clear),
            in: RoundedRectangle(cornerRadius: 5)
        )
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.accentColor, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(isSelected && !isDropTarget ? Color.white : Color.primary)
        .opacity(isCut ? 0.4 : 1)
        .contentShape(Rectangle())
        .help(entry.url.path)
        .onTapGesture(perform: onTap)
        .onDrag { model.fileProvider(for: entry, in: pane) }
        .contextMenu { rowContextMenu(for: entry, levelIndex: levelIndex) }

        if entry.isDirectory {
            let targetURL = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            baseRow.onDrop(
                of: dropTypes,
                isTargeted: Binding(
                    get: { hoveredDropFolder == entry.url },
                    set: { targeted in
                        hoveredDropFolder = targeted ? entry.url : (hoveredDropFolder == entry.url ? nil : hoveredDropFolder)
                    }
                )
            ) { providers in
                hoveredDropFolder = nil
                hoveredDropColumn = nil
                model.acceptDrop(providers, pane: pane, into: targetURL)
                return true
            }
        } else {
            baseRow
        }
    }

    @ViewBuilder
    private func rowContextMenu(for entry: FileEntry, levelIndex: Int?) -> some View {
        Button(L("打开")) {
            model.focus(index)
            model.open(entry, in: pane)
        }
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
        if FileService.isExtractableArchive(entry.url) {
            Button(L("浏览归档内容…")) { model.focus(pane); model.browseArchive(entry.url) }
            Button(L("解压到此位置")) { model.focus(pane); model.extractArchive(entry.url) }
        }
        Divider()
        Button(L("复制副本")) {
            if levelIndex == nil {
                ensureSelected(entry)
                model.duplicateSelection()
            } else {
                model.focus(pane)
                model.duplicateURLs([entry.url], selectInPane: false)
            }
        }
        Button(L("加入暂存篮")) { model.addToDropStack([entry.url]) }
        Button(L("复制路径")) { model.copyPaths([entry.url]) }
        Button(L("快速查看")) { model.preview([entry.url]) }
        Divider()
        Button(L("移到废纸篓")) {
            if let levelIndex {
                model.focus(pane)
                if previewEntry?.url == entry.url { previewEntry = nil }
                if downstreamColumns.indices.contains(levelIndex),
                   downstreamColumns[levelIndex].selectedURL == entry.url {
                    downstreamColumns[levelIndex].selectedURL = nil
                    if levelIndex + 1 < downstreamColumns.count {
                        downstreamColumns.removeSubrange((levelIndex + 1)...)
                    }
                }
                model.trashURLs([entry.url])
            } else {
                ensureSelected(entry)
                model.trashSelection()
            }
        }
    }

    private func previewColumn(for entry: FileEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer(minLength: 0)
                    FileThumbnailView(entry: entry, size: 120)
                    Spacer(minLength: 0)
                }
                .padding(.top, 10)

                Text(entry.displayName)
                    .font(.headline)
                    .textSelection(.enabled)

                if !entry.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(entry.tags, id: \.self) { tag in
                            HStack(spacing: 3) {
                                Circle().fill(tagColor(tag.color)).frame(width: 7, height: 7)
                                Text(tag.name).font(.caption2)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    metadataRow(L("种类"), entry.kind)
                    if !entry.isDirectory {
                        metadataRow(L("大小"), entry.size < 0 ? "—" : FileService.formatBytes(entry.size))
                    }
                    metadataRow(L("修改"), entry.modified.formatted(date: .abbreviated, time: .shortened))
                    if entry.created != .distantPast {
                        metadataRow(L("创建"), entry.created.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .font(.caption)

                Divider()

                HStack(spacing: 8) {
                    Button(L("打开")) { model.focus(index); model.open(entry, in: pane) }
                    Button(L("快速查看")) { model.preview([entry.url]) }
                }
                if FileService.isExtractableArchive(entry.url) {
                    Button(L("浏览归档内容…")) { model.focus(pane); model.browseArchive(entry.url) }
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
            Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func handleRootTap(_ entry: FileEntry) {
        model.focus(index)
        let flags = NSEvent.modifierFlags
        if !flags.contains(.command), !flags.contains(.shift), pane.isDoubleClick(on: entry.url) {
            model.open(entry, in: pane)
            return
        }
        pane.select(url: entry.url, extendRange: flags.contains(.shift), toggle: flags.contains(.command))
    }

    private func handleDownstreamTap(_ entry: FileEntry, at levelIndex: Int) {
        model.focus(index)
        guard downstreamColumns.indices.contains(levelIndex) else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let isDouble = lastClickURL == entry.url && (now - lastClickTime) <= NSEvent.doubleClickInterval
        lastClickURL = entry.url
        lastClickTime = now

        if isDouble {
            let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            if entry.isDirectory { pane.navigate(target) } else { model.open(entry, in: pane) }
            return
        }

        downstreamColumns[levelIndex].selectedURL = entry.url
        if levelIndex + 1 < downstreamColumns.count {
            downstreamColumns.removeSubrange((levelIndex + 1)...)
        }

        if entry.isDirectory {
            previewEntry = nil
            let target = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            loadColumn(for: target, appendingAfter: levelIndex)
        } else {
            loadTask?.cancel()
            previewEntry = entry
        }
    }

    private func syncFromRootSelection() {
        let selected = pane.selectedEntries
        guard selected.count == 1, let first = selected.first else {
            loadTask?.cancel()
            downstreamColumns = []
            previewEntry = nil
            return
        }
        if first.isDirectory {
            let target = first.targetPath.map { URL(fileURLWithPath: $0) } ?? first.url
            if downstreamColumns.first?.id == target { return }
            previewEntry = nil
            downstreamColumns = []
            loadColumn(for: target, appendingAfter: nil)
        } else {
            loadTask?.cancel()
            downstreamColumns = []
            previewEntry = first
        }
    }

    private func loadColumn(for directoryURL: URL, appendingAfter levelIndex: Int?) {
        loadTask?.cancel()
        let showHidden = pane.showHidden
        let placeholder = ColumnLevel(id: directoryURL, entries: [], selectedURL: nil, error: nil, isLoading: true)
        if levelIndex != nil {
            downstreamColumns.append(placeholder)
        } else {
            downstreamColumns = [placeholder]
        }
        let targetIndex = downstreamColumns.count - 1
        loadTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileService.list(directoryURL) }
            }.value
            guard !Task.isCancelled,
                  downstreamColumns.indices.contains(targetIndex),
                  downstreamColumns[targetIndex].id == directoryURL else { return }
            switch result {
            case .success(let raw):
                let sorted = raw.filter { showHidden || !$0.hidden }.sorted { a, b in
                    if a.isDirectory != b.isDirectory { return a.isDirectory }
                    return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
                }
                downstreamColumns[targetIndex].entries = sorted
                downstreamColumns[targetIndex].isLoading = false
            case .failure(let error):
                downstreamColumns[targetIndex].isLoading = false
                downstreamColumns[targetIndex].error = error.localizedDescription
            }
        }
    }

    private func reloadColumn(at levelIndex: Int) {
        guard downstreamColumns.indices.contains(levelIndex) else { return }
        let directoryURL = downstreamColumns[levelIndex].id
        let showHidden = pane.showHidden
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileService.list(directoryURL) }
            }.value
            guard downstreamColumns.indices.contains(levelIndex),
                  downstreamColumns[levelIndex].id == directoryURL else { return }
            if case .success(let raw) = result {
                downstreamColumns[levelIndex].entries = raw
                    .filter { showHidden || !$0.hidden }
                    .sorted { a, b in
                        if a.isDirectory != b.isDirectory { return a.isDirectory }
                        return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
                    }
            }
        }
    }

    private func ensureSelected(_ entry: FileEntry) {
        model.focus(pane)
        if !pane.selection.contains(entry.url) {
            pane.select(url: entry.url, extendRange: false, toggle: false)
        }
    }
}
