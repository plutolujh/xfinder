import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum RightPanelModule: String, CaseIterable, Identifiable, Codable, Sendable {
    case inspector
    case clipboard
    case dropStack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inspector: return L("检查器", "Inspector")
        case .clipboard: return L("剪贴板", "Clipboard")
        case .dropStack: return L("暂存篮", "Drop Stack")
        }
    }

    var symbol: String {
        switch self {
        case .inspector: return "doc.text.magnifyingglass"
        case .clipboard: return "clipboard"
        case .dropStack: return "tray.and.arrow.down"
        }
    }
}

@MainActor
struct RightPanelView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var clipboard = ClipboardHistoryStore.shared

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            switch model.rightPanelModule {
            case .inspector:
                InspectorView(pane: pane)
            case .clipboard:
                ClipboardPanelView(pane: pane)
            case .dropStack:
                DropStackDrawerView(store: model.dropStack)
            }
        }
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .windowBackgroundColor))
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(RightPanelModule.allCases) { module in
                let isSelected = model.rightPanelModule == module
                Button {
                    model.rightPanelModule = module
                    model.save()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: module.symbol)
                            .font(.system(size: 10.5))
                        Text(module.title)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                        if module == .clipboard && !clipboard.items.isEmpty {
                            Text("\(clipboard.items.count)")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                        } else if module == .dropStack && !model.dropStack.items.isEmpty {
                            Text("\(model.dropStack.items.count)")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .overlay(alignment: .bottom) {
                        if isSelected {
                            Rectangle()
                                .fill(Color.accentColor)
                                .frame(height: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 30)
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
    }
}

private enum ClipboardFilter: String, CaseIterable, Identifiable {
    case all
    case pinned
    case text
    case image
    case files
    case link
    case color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L("全部", "All")
        case .pinned: return L("已固定", "Pinned")
        case .text: return L("文本", "Text")
        case .image: return L("图片", "Images")
        case .files: return L("文件", "Files")
        case .link: return L("链接", "Links")
        case .color: return L("颜色", "Colors")
        }
    }
}

@MainActor
private struct ClipboardPanelView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject var pane: PaneModel
    @ObservedObject private var store = ClipboardHistoryStore.shared
    @ObservedObject private var prefs = AppPreferences.shared

    @State private var query = ""
    @State private var filter: ClipboardFilter = .all

    private var filteredItems: [ClipboardHistoryItem] {
        store.items.filter { item in
            switch filter {
            case .all: break
            case .pinned: if !item.isPinned { return false }
            case .text: if item.kind != .text { return false }
            case .image: if item.kind != .image { return false }
            case .files: if item.kind != .files { return false }
            case .link: if item.kind != .link { return false }
            case .color: if item.kind != .color { return false }
            }
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            if item.previewTitle.localizedCaseInsensitiveContains(q) { return true }
            if let app = item.sourceAppName, app.localizedCaseInsensitiveContains(q) { return true }
            if let paths = item.filePaths, paths.contains(where: { $0.localizedCaseInsensitiveContains(q) }) { return true }
            return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            filterStrip
            Divider()
            if filteredItems.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredItems) { item in
                            ClipboardCardView(
                                item: item,
                                store: store,
                                onCopy: {
                                    store.copyToPasteboard(item)
                                    model.show(L("已复制到剪贴板", "Copied to clipboard"))
                                },
                                onSaveToFolder: {
                                    saveToActiveFolder(item)
                                },
                                onTogglePin: {
                                    store.togglePin(item.id)
                                },
                                onDelete: {
                                    store.delete(item.id)
                                }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .windowBackgroundColor))
    }

    private var controlsBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField(L("搜索剪贴板历史…", "Search clipboard…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            Button {
                store.isPaused.toggle()
            } label: {
                Image(systemName: store.isPaused ? "play.circle.fill" : "pause.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(store.isPaused ? Color.orange : Color.primary)
            }
            .buttonStyle(.borderless)
            .help(store.isPaused ? L("已暂停记录：点击恢复", "Recording Paused: Click to Resume") : L("暂停记录剪贴板", "Pause Clipboard Recording"))

            let hasUnpinned = store.items.contains(where: { !$0.isPinned })
            Button {
                store.clearUnpinned()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(hasUnpinned ? Color.primary : Color.secondary.opacity(0.42))
            }
            .buttonStyle(.borderless)
            .disabled(!hasUnpinned)
            .help(
                hasUnpinned
                    ? L("清空未固定的历史记录", "Clear Unpinned History")
                    : L("没有可清空的未固定记录", "No Unpinned History to Clear")
            )
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(ClipboardFilter.allCases) { f in
                    let active = filter == f
                    Button {
                        filter = f
                    } label: {
                        Text(f.title)
                            .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 7)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: store.isPaused ? "pause.circle" : "clipboard")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text(
                store.items.isEmpty
                    ? L("剪贴板历史为空", "Clipboard History is Empty")
                    : L("没有匹配的剪贴板记录", "No Matching Clips")
            )
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.secondary)
            Text(
                store.items.isEmpty
                    ? L("复制文本、图片、链接、颜色或文件后会自动收集到这里（自动忽略密码）。", "Copied text, images, links, colors, and files appear here automatically (passwords skipped).")
                    : L("试试更换关键词或切换分类。", "Try a different keyword or category.")
            )
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func saveToActiveFolder(_ item: ClipboardHistoryItem) {
        let dest = model.current.url
        do {
            let created = try store.saveItem(item, into: dest)
            model.reloadAffected([dest])
            if let first = created.first {
                model.current.selection = Set(created.map(\.standardizedFileURL))
                model.show(L("已保存到当前目录：\(first.lastPathComponent)", "Saved to folder: \(first.lastPathComponent)"))
            }
        } catch {
            model.show(L("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)"))
        }
    }
}

@MainActor
private struct ClipboardCardView: View {
    let item: ClipboardHistoryItem
    let store: ClipboardHistoryStore
    let onCopy: () -> Void
    let onSaveToFolder: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            cardContent

            HStack(spacing: 6) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                if let app = item.sourceAppName, !app.isEmpty {
                    Text(app)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.createdAt, style: .relative)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)

                let canSaveToFolder: Bool = {
                    if item.kind == .files {
                        return (item.filePaths ?? []).contains(where: { FileManager.default.fileExists(atPath: $0) })
                    }
                    return true
                }()

                HStack(spacing: 4) {
                    cardActionButton(symbol: "doc.on.doc", tint: .primary.opacity(0.8), tooltip: L("复制到剪贴板", "Copy")) {
                        onCopy()
                    }
                    cardActionButton(
                        symbol: "folder.badge.plus",
                        tint: .primary.opacity(0.8),
                        disabled: !canSaveToFolder,
                        tooltip: canSaveToFolder
                            ? L("保存到当前激活目录", "Save to Active Folder")
                            : L("源文件已不存在", "Source files no longer exist")
                    ) {
                        onSaveToFolder()
                    }
                    cardActionButton(
                        symbol: item.isPinned ? "pin.fill" : "pin",
                        tint: item.isPinned ? .orange : .primary.opacity(0.8),
                        tooltip: item.isPinned ? L("取消固定", "Unpin") : L("固定到顶部", "Pin to Top")
                    ) {
                        onTogglePin()
                    }
                    cardActionButton(symbol: "trash", tint: .primary.opacity(0.8), tooltip: L("删除", "Delete")) {
                        onDelete()
                    }
                }
                .opacity(isHovering || item.isPinned ? 1.0 : 0.6)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.075 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(item.isPinned ? Color.orange.opacity(0.35) : Color.primary.opacity(0.07), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            onCopy()
        }
        .onDrag {
            dragProvider(for: item)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch item.kind {
        case .image:
            VStack(alignment: .leading, spacing: 4) {
                if let img = store.loadThumbnail(for: item) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                if let size = item.imagePixelSize {
                    Text(size)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        case .color:
            HStack(spacing: 8) {
                if let nsColor = item.parsedColor {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(nsColor: nsColor))
                        .frame(width: 28, height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                        )
                }
                Text(item.previewTitle)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
            }
        case .link:
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.accentColor)
                Text(item.previewTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            .onTapGesture {
                if let raw = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                   let url = URL(string: raw) {
                    NSWorkspace.shared.open(url)
                }
            }
        case .files:
            VStack(alignment: .leading, spacing: 3) {
                let paths = item.filePaths ?? []
                ForEach(paths.prefix(3), id: \.self) { path in
                    let url = URL(fileURLWithPath: path)
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                            .resizable()
                            .frame(width: 15, height: 15)
                        Text(url.lastPathComponent)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if paths.count > 3 {
                    Text(L("还有 \(paths.count - 3) 项…", "+\(paths.count - 3) more…"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        case .text:
            Text(item.previewTitle)
                .font(.system(size: 11.5, design: looksLikeCode(item.previewTitle) ? .monospaced : .default))
                .lineLimit(3)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func cardActionButton(
        symbol: String,
        tint: Color = .secondary,
        disabled: Bool = false,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.4) : tint)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(tooltip)
    }

    private func looksLikeCode(_ text: String) -> Bool {
        text.hasPrefix("{") || text.hasPrefix("[") || text.contains("func ") || text.contains("import ") || text.contains("const ")
    }

    private func dragProvider(for item: ClipboardHistoryItem) -> NSItemProvider {
        switch item.kind {
        case .image:
            if let url = store.imageURL(for: item) {
                return NSItemProvider(object: url as NSURL)
            }
        case .files:
            if let first = item.filePaths?.first {
                let url = URL(fileURLWithPath: first)
                if FileManager.default.fileExists(atPath: url.path) {
                    return NSItemProvider(object: url as NSURL)
                }
            }
        case .text, .link, .color:
            if let text = item.text {
                return NSItemProvider(object: text as NSString)
            }
        }
        return NSItemProvider()
    }
}
