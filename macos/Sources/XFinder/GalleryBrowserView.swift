import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct GalleryBrowserView: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @State private var hoveredDropFolder: URL?

    private let dropTypes: [UTType] = [.fileURL, WorkspaceModel.fileDrag, WorkspaceModel.directoryProxy]

    var body: some View {
        let activeEntry = pane.selectedEntries.first ?? pane.visible.first
        let cutSet = Set(model.cut)

        VStack(spacing: 0) {
            Group {
                if let entry = activeEntry {
                    HStack(spacing: 24) {
                        Spacer(minLength: 0)
                        FileThumbnailView(entry: entry, size: 220)
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            .onTapGesture(count: 2) {
                                model.focus(index)
                                model.open(entry, in: pane)
                            }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(entry.displayName)
                                .font(.title3.weight(.semibold))
                                .lineLimit(2)
                                .textSelection(.enabled)
                            if !entry.tags.isEmpty {
                                HStack(spacing: 5) {
                                    ForEach(entry.tags, id: \.self) { tag in
                                        HStack(spacing: 3) {
                                            Circle().fill(tagColor(tag.color)).frame(width: 7, height: 7)
                                            Text(tag.name).font(.caption)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                    }
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                infoRow(L("种类"), entry.kind)
                                if !entry.isDirectory {
                                    infoRow(L("大小"), entry.size < 0 ? "—" : FileService.formatBytes(entry.size))
                                }
                                infoRow(L("修改"), entry.modified.formatted(date: .abbreviated, time: .shortened))
                                if entry.created != .distantPast {
                                    infoRow(L("创建"), entry.created.formatted(date: .abbreviated, time: .shortened))
                                }
                            }
                            .font(.caption)
                            HStack(spacing: 8) {
                                Button(L("打开")) { model.focus(index); model.open(entry, in: pane) }
                                Button(L("快速查看")) { model.preview([entry.url]) }
                                if FileService.isExtractableArchive(entry.url) {
                                    Button(L("浏览归档…")) { model.focus(pane); model.browseArchive(entry.url) }
                                }
                            }
                            .controlSize(.small)
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: 260, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .padding(20)
                } else {
                    Text(L("没有可预览的项目")).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(prefs.resolvedPaneColor ?? Color(nsColor: .controlBackgroundColor))

            Divider()

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(pane.visible) { entry in
                            let isSelected = pane.selection.contains(entry.url)
                                || (pane.selection.isEmpty && entry.url == activeEntry?.url)
                            filmstripCard(entry: entry, isSelected: isSelected, isCut: cutSet.contains(entry.url))
                                .id(entry.url)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .frame(height: 110)
                .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
                .onChange(of: pane.scrollRequestCount) { _ in
                    if let target = pane.scrollTarget { proxy.scrollTo(target, anchor: .center) }
                }
                .onChange(of: pane.selection) { _ in
                    if let first = pane.selectedEntries.first { proxy.scrollTo(first.url, anchor: .center) }
                }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
            Text(value).lineLimit(1).truncationMode(.middle)
        }
    }

    @ViewBuilder
    private func filmstripCard(entry: FileEntry, isSelected: Bool, isCut: Bool) -> some View {
        let isDropTarget = entry.isDirectory && hoveredDropFolder == entry.url
        let baseCard = VStack(spacing: 5) {
            FileThumbnailView(entry: entry, size: 56)
            Text(entry.displayName)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 78)
        }
        .padding(6)
        .background(
            isDropTarget
                ? Color.accentColor.opacity(0.26)
                : (isSelected ? Color.accentColor.opacity(0.18) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay {
            if isDropTarget || isSelected {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: isDropTarget ? 2 : 1.5)
                    .allowsHitTesting(false)
            }
        }
        .opacity(isCut ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            model.focus(index)
            let flags = NSEvent.modifierFlags
            if !flags.contains(.command), !flags.contains(.shift), pane.isDoubleClick(on: entry.url) {
                model.open(entry, in: pane)
                return
            }
            pane.select(url: entry.url, extendRange: flags.contains(.shift), toggle: flags.contains(.command))
        }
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
            if FileService.isExtractableArchive(entry.url) {
                Button(L("浏览归档内容…")) { model.focus(pane); model.browseArchive(entry.url) }
                Button(L("解压到此位置")) { model.focus(pane); model.extractArchive(entry.url) }
            }
            Divider()
            Button(L("复制副本")) { ensureSelected(entry); model.duplicateSelection() }
            Button(L("加入暂存篮")) { ensureSelected(entry); model.addToDropStack(pane.selectedEntries.map(\.url)) }
            Button(L("复制路径")) { model.copyPaths([entry.url]) }
            Button(L("快速查看")) { model.preview([entry.url]) }
            Divider()
            Button(L("移到废纸篓")) { ensureSelected(entry); model.trashSelection() }
        }

        if entry.isDirectory {
            let targetURL = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
            baseCard.onDrop(
                of: dropTypes,
                isTargeted: Binding(
                    get: { hoveredDropFolder == entry.url },
                    set: { targeted in
                        hoveredDropFolder = targeted ? entry.url : (hoveredDropFolder == entry.url ? nil : hoveredDropFolder)
                    }
                )
            ) { providers in
                hoveredDropFolder = nil
                model.acceptDrop(providers, pane: pane, into: targetURL)
                return true
            }
        } else {
            baseCard
        }
    }

    private func ensureSelected(_ entry: FileEntry) {
        model.focus(pane)
        if !pane.selection.contains(entry.url) {
            pane.select(url: entry.url, extendRange: false, toggle: false)
        }
    }
}
