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
    @State private var draggingModule: RightPanelModule?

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
            ForEach(prefs.rightPanelTabOrder) { module in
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("拖动调整标签顺序", "Drag to reorder tabs"))
                .onDrag {
                    draggingModule = module
                    return NSItemProvider(object: module.rawValue as NSString)
                }
                .onDrop(
                    of: [.plainText],
                    delegate: RightPanelTabReorderDelegate(
                        target: module,
                        dragging: $draggingModule,
                        onMove: { from, to in
                            withAnimation(.easeInOut(duration: 0.15)) {
                                prefs.moveRightPanelTab(from: from, to: to)
                            }
                        }
                    )
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 30)
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
    }
}

private struct RightPanelTabReorderDelegate: DropDelegate {
    let target: RightPanelModule
    @Binding var dragging: RightPanelModule?
    let onMove: (RightPanelModule, RightPanelModule) -> Void

    func dropEntered(info: DropInfo) {
        guard let source = dragging, source != target else { return }
        onMove(source, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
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
    @State private var selectedID: UUID?
    @State private var previewingID: UUID?
    @State private var focusRequestToken = 0
    @FocusState private var searchFocused: Bool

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
            if let ocr = item.ocrText, ocr.localizedCaseInsensitiveContains(q) { return true }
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
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredItems) { item in
                                ClipboardCardView(
                                    item: item,
                                    store: store,
                                    isSelected: selectedID == item.id,
                                    onSelect: {
                                        selectedID = item.id
                                        searchFocused = false
                                        focusRequestToken += 1
                                    },
                                    onPreview: {
                                        selectedID = item.id
                                        searchFocused = false
                                        previewingID = item.id
                                    },
                                    onCopy: {
                                        store.copyToPasteboard(item)
                                        model.show(L("已复制到剪贴板", "Copied to clipboard"))
                                    },
                                    onCopyRaw: { raw, label in
                                        store.copyRawStringToPasteboard(raw)
                                        model.show(label)
                                    },
                                    onSaveToFolder: {
                                        saveToActiveFolder(item)
                                    },
                                    onSendToTerminal: { text in
                                        sendToTerminal(text)
                                    },
                                    onTogglePin: {
                                        store.togglePin(item.id)
                                    },
                                    onDelete: {
                                        if selectedID == item.id { selectedID = nil }
                                        if previewingID == item.id { previewingID = nil }
                                        store.delete(item.id)
                                    }
                                )
                                .id(item.id)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: selectedID) { newID in
                        if let newID {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                proxy.scrollTo(newID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .windowBackgroundColor))
        .onChange(of: store.focusSearchTrigger) { _ in
            DispatchQueue.main.async {
                searchFocused = true
                if selectedID == nil { selectedID = filteredItems.first?.id }
            }
        }
        .onAppear {
            if selectedID == nil { selectedID = filteredItems.first?.id }
        }
        .onChange(of: previewingID) { newID in
            if let newID, let item = store.items.first(where: { $0.id == newID }) {
                ClipboardPreviewWindowController.shared.show(
                    item: item,
                    store: store,
                    onCopy: {
                        store.copyToPasteboard(item)
                        model.show(L("已复制到剪贴板", "Copied to clipboard"))
                    },
                    onCopyRaw: { raw, label in
                        store.copyRawStringToPasteboard(raw)
                        model.show(label)
                    },
                    onSaveToFolder: {
                        saveToActiveFolder(item)
                    },
                    onSendToTerminal: { text in
                        sendToTerminal(text)
                    },
                    onDidClose: {
                        if previewingID == newID {
                            previewingID = nil
                        }
                        focusRequestToken += 1
                    }
                )
            } else {
                ClipboardPreviewWindowController.shared.close()
            }
        }
        .background(
            ClipboardKeyMonitor(
                isVisible: model.showInspector && model.rightPanelModule == .clipboard,
                isSearchFocused: searchFocused,
                isPreviewing: previewingID != nil,
                focusRequestToken: focusRequestToken,
                onMove: { delta in
                    moveSelection(by: delta)
                    if previewingID != nil, let nextID = selectedID {
                        previewingID = nextID
                    }
                },
                onCopySelected: {
                    if let item = currentSelectedItem {
                        store.copyToPasteboard(item)
                        model.show(L("已复制到剪贴板", "Copied to clipboard"))
                    }
                },
                onSaveSelected: {
                    if let item = currentSelectedItem {
                        saveToActiveFolder(item)
                    }
                },
                onPreviewSelected: {
                    if previewingID != nil {
                        previewingID = nil
                    } else if let item = currentSelectedItem {
                        previewingID = item.id
                    }
                }
            )
            .allowsHitTesting(false)
        )
    }

    private var currentSelectedItem: ClipboardHistoryItem? {
        if let selectedID, let found = filteredItems.first(where: { $0.id == selectedID }) {
            return found
        }
        return filteredItems.first
    }

    private func moveSelection(by delta: Int) {
        let list = filteredItems
        guard !list.isEmpty else { return }
        if let selectedID, let idx = list.firstIndex(where: { $0.id == selectedID }) {
            let next = min(max(0, idx + delta), list.count - 1)
            self.selectedID = list[next].id
        } else {
            self.selectedID = list.first?.id
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField(L("搜索剪贴板 / 截图文字…", "Search clips & image OCR…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .focused($searchFocused)
                    .onSubmit {
                        if let item = currentSelectedItem {
                            store.copyToPasteboard(item)
                            model.show(L("已复制到剪贴板", "Copied to clipboard"))
                        }
                    }
                    .onExitCommand {
                        if !query.isEmpty {
                            query = ""
                        } else {
                            searchFocused = false
                        }
                    }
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
                    ? L("复制文本、图片、链接、颜色或文件后会自动收集到这里（自动忽略密码，截图支持离线 OCR 搜字）。", "Copied text, images, links, colors, and files appear here automatically (passwords skipped, offline OCR on screenshots).")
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

    private func sendToTerminal(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .newlines)
        guard !cleaned.isEmpty else { return }
        if !model.showBottomDrawer {
            model.showBottomDrawer = true
            model.save()
        }
        if model.bottomDrawerModule != .terminal {
            model.bottomDrawerModule = .terminal
            model.save()
        }
        model.terminalStore.ensureInitialSession(at: model.current.url)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if let session = model.terminalStore.focusedSession {
                session.terminalView.send(txt: cleaned)
                session.focus()
            }
        }
    }
}

@MainActor
private struct ClipboardCardView: View {
    let item: ClipboardHistoryItem
    let store: ClipboardHistoryStore
    let isSelected: Bool
    let onSelect: () -> Void
    let onPreview: () -> Void
    let onCopy: () -> Void
    let onCopyRaw: (String, String) -> Void
    let onSaveToFolder: () -> Void
    let onSendToTerminal: (String) -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false
    @State private var lastTapTime: TimeInterval = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            cardContent

            HStack(spacing: 5) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                if item.isValidJSON {
                    Text("JSON")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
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

                HStack(spacing: 3) {
                    if item.kind == .image, let ocr = item.ocrText, !ocr.isEmpty {
                        cardActionButton(symbol: "text.viewfinder", tint: Color.accentColor, tooltip: L("复制图中文字 (OCR)", "Copy Text from Image (OCR)")) {
                            onCopyRaw(ocr, L("已复制图中识别文字", "Copied OCR text"))
                        }
                    }
                    if item.isValidJSON, let pretty = item.prettyPrintedJSON() {
                        cardActionButton(symbol: "curlybraces", tint: Color.accentColor, tooltip: L("复制格式化 JSON", "Copy Pretty JSON")) {
                            onCopyRaw(pretty, L("已复制格式化 JSON", "Copied pretty JSON"))
                        }
                    }
                    if item.kind == .text, let raw = item.text, !raw.isEmpty {
                        cardActionButton(symbol: "terminal", tint: .primary.opacity(0.8), tooltip: L("发送到内置终端（不自动回车）", "Send to Built-in Terminal")) {
                            onSendToTerminal(raw)
                        }
                    }
                    cardActionButton(symbol: "eye", tint: .primary.opacity(0.8), tooltip: L("完整预览 / 编辑 (空格)", "Preview / Edit (Space)")) {
                        onPreview()
                    }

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
                .opacity(isHovering || isSelected || item.isPinned ? 1.0 : 0.6)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.11)
                        : Color.primary.opacity(isHovering ? 0.075 : 0.04)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(0.55)
                        : (item.isPinned ? Color.orange.opacity(0.35) : Color.primary.opacity(0.07)),
                    lineWidth: isSelected ? 1.2 : 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastTapTime <= NSEvent.doubleClickInterval {
                lastTapTime = 0
                onSelect()
                onCopy()
            } else {
                lastTapTime = now
                onSelect()
            }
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
                HStack(spacing: 6) {
                    if let size = item.imagePixelSize {
                        Text(size)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let ocr = item.ocrText, !ocr.isEmpty {
                        Text("OCR: \(ocr.replacingOccurrences(of: "\n", with: " "))")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        case .color:
            VStack(alignment: .leading, spacing: 5) {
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.previewTitle)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                        if let rgb = item.formattedRGB {
                            Text(rgb)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack(spacing: 4) {
                    colorCopyPill("HEX") {
                        onCopyRaw(item.previewTitle, L("已复制 HEX", "Copied HEX"))
                    }
                    if let rgb = item.formattedRGB {
                        colorCopyPill("RGB") {
                            onCopyRaw(rgb, L("已复制 RGB", "Copied RGB"))
                        }
                    }
                    if let swiftUI = item.formattedSwiftUIColor {
                        colorCopyPill("SwiftUI") {
                            onCopyRaw(swiftUI, L("已复制 SwiftUI Color", "Copied SwiftUI Color"))
                        }
                    }
                }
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
            VStack(alignment: .leading, spacing: 3) {
                Text(item.previewTitle)
                    .font(.system(size: 11.5, design: looksLikeCode(item.previewTitle) ? .monospaced : .default))
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let stats = item.textStatsLabel {
                    Text(stats)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func colorCopyPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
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
        if let stagedURL = store.stagedDropURL(for: item) {
            return NSItemProvider(object: stagedURL as NSURL)
        }
        if let text = item.text {
            return NSItemProvider(object: text as NSString)
        }
        return NSItemProvider()
    }
}

@MainActor
final class ClipboardPreviewWindowController: NSObject, NSWindowDelegate {
    static let shared = ClipboardPreviewWindowController()

    private(set) var window: NSWindow?
    private var onDidClose: (() -> Void)?

    var isVisible: Bool {
        window?.isVisible == true
    }

    func show(
        item: ClipboardHistoryItem,
        store: ClipboardHistoryStore,
        onCopy: @escaping () -> Void,
        onCopyRaw: @escaping (String, String) -> Void,
        onSaveToFolder: @escaping () -> Void,
        onSendToTerminal: @escaping (String) -> Void,
        onDidClose: @escaping () -> Void
    ) {
        self.onDidClose = onDidClose

        let win: NSWindow
        if let existing = window {
            win = existing
        } else {
            let created = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 460),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            created.minSize = NSSize(width: 400, height: 300)
            created.isReleasedWhenClosed = false
            created.collectionBehavior = [.moveToActiveSpace]
            created.delegate = self
            created.center()
            window = created
            win = created
        }

        let subtitle = item.sourceAppName.map { " · \($0)" } ?? ""
        win.title = "\(item.kind.title)\(subtitle)"
        let content = ClipboardDetailPopover(
            item: item,
            store: store,
            onCopy: onCopy,
            onCopyRaw: onCopyRaw,
            onSaveToFolder: onSaveToFolder,
            onSendToTerminal: onSendToTerminal,
            onClose: { [weak self] in self?.close() }
        )
        win.contentView = NSHostingView(rootView: content)
        AppPreferences.shared.applyWindowTheme(to: win)
        win.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let win = window, win.isVisible else { return }
        win.close()
    }

    func windowWillClose(_ notification: Notification) {
        let callback = onDidClose
        onDidClose = nil
        callback?()
    }
}

@MainActor
private struct ClipboardDetailPopover: View {
    let item: ClipboardHistoryItem
    let store: ClipboardHistoryStore
    let onCopy: () -> Void
    let onCopyRaw: (String, String) -> Void
    let onSaveToFolder: () -> Void
    let onSendToTerminal: (String) -> Void
    let onClose: () -> Void

    @State private var draftText: String

    init(
        item: ClipboardHistoryItem,
        store: ClipboardHistoryStore,
        onCopy: @escaping () -> Void,
        onCopyRaw: @escaping (String, String) -> Void,
        onSaveToFolder: @escaping () -> Void,
        onSendToTerminal: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.item = item
        self.store = store
        self.onCopy = onCopy
        self.onCopyRaw = onCopyRaw
        self.onSaveToFolder = onSaveToFolder
        self.onSendToTerminal = onSendToTerminal
        self.onClose = onClose
        _draftText = State(initialValue: item.text ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: item.kind.symbol)
                    .foregroundStyle(Color.accentColor)
                Text(item.kind.title)
                    .font(.system(size: 12.5, weight: .semibold))
                if let app = item.sourceAppName {
                    Text("· \(app)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }

            Divider()

            switch item.kind {
            case .image:
                if let img = store.loadFullImage(for: item) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                if let ocr = item.ocrText, !ocr.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L("识别到的文字 (OCR)", "Recognized Text (OCR)"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(L("复制文字", "Copy Text")) {
                                onCopyRaw(ocr, L("已复制图中识别文字", "Copied OCR text"))
                            }
                            .controlSize(.small)
                        }
                        ScrollView {
                            Text(ocr)
                                .font(.system(size: 11.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 72, maxHeight: 150)
                        .padding(6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            case .files:
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(item.filePaths ?? [], id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: path).lastPathComponent)
                                        .font(.system(size: 12, weight: .medium))
                                    Text(path)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .text, .link, .color:
                TextEditor(text: $draftText)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))

                HStack(spacing: 8) {
                    if let data = draftText.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data),
                       let prettyData = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
                       let pretty = String(data: prettyData, encoding: .utf8) {
                        Button(L("格式化 JSON", "Pretty JSON")) {
                            draftText = pretty
                        }
                        .controlSize(.small)
                    }
                    Button(L("去首尾空格", "Trim")) {
                        draftText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    .controlSize(.small)
                    Spacer()
                    if draftText != (item.text ?? "") {
                        Button(L("保存修改", "Save Edit")) {
                            store.updateItemText(item.id, newText: draftText)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button(L("复制", "Copy")) {
                    if item.kind == .text || item.kind == .link || item.kind == .color {
                        onCopyRaw(draftText, L("已复制到剪贴板", "Copied to clipboard"))
                    } else {
                        onCopy()
                    }
                    onClose()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)

                Button(L("保存到当前目录", "Save to Folder")) {
                    if draftText != (item.text ?? ""), (item.kind == .text || item.kind == .link || item.kind == .color) {
                        store.updateItemText(item.id, newText: draftText)
                    }
                    onSaveToFolder()
                    onClose()
                }
                .controlSize(.small)

                if item.kind == .text || item.kind == .link {
                    Button(L("发送到终端", "Send to Terminal")) {
                        onSendToTerminal(draftText)
                        onClose()
                    }
                    .controlSize(.small)
                }

                Spacer()
            }
        }
        .padding(14)
        .frame(minWidth: 400, maxWidth: .infinity, minHeight: 300, maxHeight: .infinity)
    }
}

final class ClipboardFocusHostView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct ClipboardKeyMonitor: NSViewRepresentable {
    let isVisible: Bool
    let isSearchFocused: Bool
    let isPreviewing: Bool
    let focusRequestToken: Int
    let onMove: (Int) -> Void
    let onCopySelected: () -> Void
    let onSaveSelected: () -> Void
    let onPreviewSelected: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> ClipboardFocusHostView {
        let view = ClipboardFocusHostView(frame: .zero)
        context.coordinator.hostView = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: ClipboardFocusHostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.hostView = nsView
        if context.coordinator.lastFocusToken != focusRequestToken {
            context.coordinator.lastFocusToken = focusRequestToken
            DispatchQueue.main.async { [weak nsView] in
                guard let nsView, let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
            }
        }
    }

    static func dismantleNSView(_ nsView: ClipboardFocusHostView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator {
        var parent: ClipboardKeyMonitor
        weak var hostView: ClipboardFocusHostView?
        var lastFocusToken: Int = 0
        private var keyMonitor: Any?
        private var mouseMonitor: Any?

        init(parent: ClipboardKeyMonitor) { self.parent = parent }

        func install() {
            if keyMonitor == nil {
                keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, self.parent.isVisible else { return event }
                    guard let hostWin = self.hostView?.window, let eventWin = event.window else { return event }
                    let previewWin = ClipboardPreviewWindowController.shared.window
                    let isPreviewWindow = (previewWin != nil && eventWin === previewWin)
                    guard eventWin === hostWin || eventWin.parent === hostWin || isPreviewWindow else { return event }

                    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                    let isEditingText = eventWin.firstResponder is NSTextView
                    let isCardFocused = (hostWin.firstResponder === self.hostView)

                    // Esc always closes an open preview window; Space / ↑ / ↓ work when not typing in its TextEditor
                    if self.parent.isPreviewing, isPreviewWindow {
                        if flags.isEmpty, event.keyCode == 53 {
                            self.parent.onPreviewSelected()
                            return nil
                        }
                        if !isEditingText, flags.isEmpty {
                            switch event.keyCode {
                            case 49: // Space
                                self.parent.onPreviewSelected()
                                return nil
                            case 125: // Down
                                self.parent.onMove(1)
                                return nil
                            case 126: // Up
                                self.parent.onMove(-1)
                                return nil
                            default:
                                break
                            }
                        }
                        return event
                    }

                    // Keyboard navigation & Spacebar Quick Look when a clipboard card is focused
                    if isCardFocused {
                        if flags.isEmpty {
                            switch event.keyCode {
                            case 49: // Space
                                self.parent.onPreviewSelected()
                                return nil
                            case 125: // Down
                                self.parent.onMove(1)
                                return nil
                            case 126: // Up
                                self.parent.onMove(-1)
                                return nil
                            case 36, 76: // Return / Enter
                                self.parent.onCopySelected()
                                return nil
                            default:
                                break
                            }
                        }
                        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "s" {
                            self.parent.onSaveSelected()
                            return nil
                        }
                    }

                    // Up / Down arrows & ⌘S while typing in the clipboard search field
                    if self.parent.isSearchFocused, isEditingText {
                        if flags.isEmpty {
                            if event.keyCode == 125 { self.parent.onMove(1); return nil }
                            if event.keyCode == 126 { self.parent.onMove(-1); return nil }
                        }
                        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "s" {
                            self.parent.onSaveSelected()
                            return nil
                        }
                    }
                    return event
                }
            }

            if mouseMonitor == nil {
                mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                    guard let self, let hostView = self.hostView, let hostWin = hostView.window else { return event }
                    guard event.window === hostWin else { return event }
                    if hostWin.firstResponder === hostView {
                        let panelRect = hostView.convert(hostView.bounds, to: nil)
                        if !panelRect.contains(event.locationInWindow) {
                            hostWin.makeFirstResponder(nil)
                        }
                    }
                    return event
                }
            }
        }

        func uninstall() {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
            if let mouseMonitor {
                NSEvent.removeMonitor(mouseMonitor)
                self.mouseMonitor = nil
            }
        }
    }
}
