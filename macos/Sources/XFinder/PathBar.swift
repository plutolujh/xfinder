import AppKit
import SwiftUI

@MainActor
private struct SiblingMenu: View {
    let url: URL
    let navigate: (URL) -> Void
    @State private var items: [Place]?
    @State private var showing = false
    @State private var hoveredButton = false
    @State private var filter = ""

    private var filteredItems: [Place] {
        guard let items else { return [] }
        let needle = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(needle) }
    }

    var body: some View {
        Button {
            filter = ""
            showing.toggle()
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(showing || hoveredButton ? Color.primary : Color.secondary)
                .rotationEffect(.degrees(showing ? 90 : 0))
                .animation(.easeInOut(duration: 0.14), value: showing)
                .frame(width: 18, height: 18)
                .background(
                    (showing || hoveredButton) ? Color.primary.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 4)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredButton = $0 }
        .help(L("显示同级文件夹", "Show Sibling Folders"))
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(L("同级目录", "Sibling Folders"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let items {
                        Text("\(items.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 6)

                if let items, items.count > 6 {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        TextField(L("筛选文件夹…", "Filter folders…"), text: $filter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .onSubmit {
                                if let first = filteredItems.first {
                                    showing = false
                                    navigate(first.url)
                                }
                            }
                        if !filter.isEmpty {
                            Button { filter = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }

                Divider()

                if items == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("正在读取…", "Loading…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else if filteredItems.isEmpty {
                    Text(filter.isEmpty ? L("没有可用的同级文件夹", "No sibling folders") : L("没有匹配的项目"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                } else {
                    let shown = filteredItems
                    let currentPath = url.standardizedFileURL.path
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(shown) { item in
                                SiblingPopoverRow(
                                    place: item,
                                    isCurrent: item.url.standardizedFileURL.path == currentPath
                                ) {
                                    showing = false
                                    navigate(item.url)
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: min(280, CGFloat(shown.count * 28 + 12)))
                }
            }
            .frame(width: 248)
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
private struct SiblingPopoverRow: View {
    let place: Place
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(nsImage: FileIconCache.pathIcon(for: place.url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 15, height: 15)
                Text(place.name)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hovered ? Color.white : Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                hovered ? Color.accentColor : (isCurrent ? Color.primary.opacity(0.06) : Color.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .foregroundStyle(hovered ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(place.url.path)
        .onHover { hovered = $0 }
    }
}

@MainActor
private struct PathSuggestionRow: View {
    let url: URL
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    private var isHighlighted: Bool { isSelected || hovered }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(nsImage: FileIconCache.pathIcon(for: url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 14, height: 14)
                Text(url.path)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(isHighlighted ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(isHighlighted ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(url.path)
        .onHover { hovered = $0 }
    }
}

@MainActor
struct PathBar: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var suggestions: [URL] = []
    @State private var selectedSuggestionIndex: Int? = nil

    private var visibleSuggestions: [URL] { Array(suggestions.prefix(6)) }

    private var isWindowActive: Bool { controlActiveState == .key }
    private var isFocusedPane: Bool { isWindowActive && model.active == index }

    var body: some View {
        let picks = pane.selectedEntries
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(model.active == index ? Color.accentColor : Color.secondary)
                    .onDrag { model.proxyProvider(for: pane.url) }
                    .help(pane.url.path)
                crumbTrail
                Button { model.focus(pane); pane.addTab() } label: {
                    Image(systemName: "plus.square.on.square").imageScale(.small)
                }
                .buttonStyle(.borderless)
                .help(L("在此栏新建标签页 (⌘T)", "New Tab in This Pane (⌘T)"))
                if model.paneCount > 1 {
                    Button { model.focus(pane); model.closePane() } label: {
                        Image(systemName: "xmark").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help(L("关闭此目录栏", "Close This Pane"))
                }
            }
            HStack(spacing: 6) {
                if pane.editingPath {
                    EditableField(text: $pane.editText, onSubmit: {
                        let shown = visibleSuggestions
                        if let idx = selectedSuggestionIndex, shown.indices.contains(idx) {
                            let picked = shown[idx]
                            selectedSuggestionIndex = nil
                            pane.editText = picked.path
                            model.go(raw: picked.path, pane: pane)
                        } else {
                            model.go(raw: pane.editText, pane: pane)
                        }
                    }, onCancel: {
                        selectedSuggestionIndex = nil
                        pane.editingPath = false
                    }, onComplete: {
                        let shown = visibleSuggestions
                        guard !shown.isEmpty else { return false }
                        let idx = selectedSuggestionIndex.flatMap { shown.indices.contains($0) ? $0 : nil } ?? 0
                        pane.editText = shown[idx].path
                        selectedSuggestionIndex = nil
                        return true
                    }, onMoveUp: {
                        let shown = visibleSuggestions
                        guard !shown.isEmpty else { return false }
                        if let current = selectedSuggestionIndex {
                            selectedSuggestionIndex = (current - 1 + shown.count) % shown.count
                        } else {
                            selectedSuggestionIndex = shown.count - 1
                        }
                        return true
                    }, onMoveDown: {
                        let shown = visibleSuggestions
                        guard !shown.isEmpty else { return false }
                        if let current = selectedSuggestionIndex {
                            selectedSuggestionIndex = (current + 1) % shown.count
                        } else {
                            selectedSuggestionIndex = 0
                        }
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
                    .help(L("编辑路径，⌘L · ", "Edit path, ⌘L · ") + pane.url.path)
                }
                Button(L("复制路径")) { model.copyPaths([pane.url]) }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help(L("复制当前目录的完整 POSIX 路径", "Copy full POSIX path of current folder"))
            }
            // 固定这一行的高度：编辑态的输入框比只读文本高，切换时不应推动下方内容
            .frame(height: 23)
            .overlay(alignment: .topLeading) {
                // 补全建议浮在内容之上，不占用布局高度，避免输入时下方列表上下跳动
                let shown = visibleSuggestions
                if pane.editingPath && !shown.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(shown.enumerated()), id: \.element) { idx, url in
                            PathSuggestionRow(url: url, isSelected: selectedSuggestionIndex == idx) {
                                selectedSuggestionIndex = nil
                                pane.editText = url.path
                                model.go(raw: url.path, pane: pane)
                            }
                        }
                    }
                    .padding(5)
                    .frame(minWidth: 260, maxWidth: 420)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.14), radius: 8, x: 0, y: 4)
                    .offset(y: 28)
                }
            }
            .zIndex(50)
            // 选中信息区：始终占位且高度固定，选中/取消选中时下方列表不会上下跳动
            HStack(spacing: 6) {
                if let entry = picks.first {
                    Image(systemName: picks.count > 1 ? "doc.on.doc" : (entry.isDirectory ? "folder" : "doc"))
                        .foregroundStyle(.secondary)
                    Text(picks.count == 1 ? entry.name : L("\(picks.count) 项已选", "\(picks.count) selected"))
                        .lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    if picks.count == 1 {
                        if let target = entry.targetPath {
                            Text("→ " + target)
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(Color.accentColor)
                                .help(L("链接目标 · ", "Target · ") + target)
                        } else {
                            FullPath(text: entry.url.path)
                        }
                    }
                    if picks.count > 1 {
                        Button(L("查看路径", "Show Paths")) { model.focus(pane); model.showPaths = true }.buttonStyle(.borderless)
                    }
                    Button(picks.count == 1 ? L("复制", "Copy") : L("复制全部路径", "Copy All Paths")) { model.copyPaths(picks.map(\.url)) }
                        .buttonStyle(.borderless)
                } else {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text(pane.leafName).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    Spacer(minLength: 2)
                    Text(L("\(pane.visible.count) 项", "\(pane.visible.count) items")).foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
            .background(
                (prefs.resolvedPaneColor ?? Color(nsColor: .controlBackgroundColor)).opacity(0.82),
                in: RoundedRectangle(cornerRadius: 5)
            )
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            ZStack {
                prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor)
                if isFocusedPane {
                    Color.accentColor.opacity(model.paneCount > 1 ? 0.13 : 0.05)
                } else if model.active == index {
                    Color.primary.opacity(0.03)
                }
            }
        )
        .overlay(alignment: .top) {
            if model.paneCount > 1 {
                Rectangle()
                    .fill(isFocusedPane ? Color.accentColor : (model.active == index ? Color.secondary.opacity(0.22) : .clear))
                    .frame(height: 2.5)
            }
        }
        .overlay(alignment: .leading) {
            if model.paneCount > 1 {
                Rectangle()
                    .fill(isFocusedPane ? Color.accentColor : .clear)
                    .frame(width: 3)
            }
        }
        .overlay(alignment: .bottom) { Divider() }
        .task(id: pane.editingPath ? pane.editText : nil) {
            suggestions = []
            selectedSuggestionIndex = nil
            guard pane.editingPath, pane.editText != pane.url.path else { return }
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            let text = pane.editText
            let base = pane.url
            let task = Task.detached(priority: .utility) { FileService.complete(prefix: text, base: base) }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled, pane.editingPath, pane.editText == text {
                suggestions = result
                selectedSuggestionIndex = nil
            }
        }
    }

    static func visibleCrumbSplit(for crumbs: [Place], availableWidth: CGFloat) -> (hidden: [Place], shown: [Place]) {
        guard crumbs.count > 1, availableWidth > 0 else { return ([], crumbs) }
        let regularFont = NSFont.systemFont(ofSize: 13, weight: .regular)
        let semiboldFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let widths: [CGFloat] = crumbs.enumerated().map { idx, place in
            let font = (idx == crumbs.count - 1) ? semiboldFont : regularFont
            let textW = ceil((place.name as NSString).size(withAttributes: [.font: font]).width)
            let chevronW: CGFloat = place.url.path != "/" ? 18 : 0
            return textW + chevronW + 4
        }
        let total = widths.reduce(0, +)
        if total <= availableWidth {
            return ([], crumbs)
        }
        let ellipsisBudget: CGFloat = 28
        let budget = max(0, availableWidth - ellipsisBudget)
        var used: CGFloat = 0
        var keepCount = 0
        for w in widths.reversed() {
            if keepCount == 0 || used + w <= budget {
                used += w
                keepCount += 1
            } else {
                break
            }
        }
        let hiddenCount = max(0, crumbs.count - keepCount)
        return (Array(crumbs.prefix(hiddenCount)), Array(crumbs.suffix(keepCount)))
    }

    private var crumbTrail: some View {
        let crumbs = pane.breadcrumb.isEmpty ? [Place(name: pane.leafName, url: pane.url)] : pane.breadcrumb
        return GeometryReader { geo in
            let split = Self.visibleCrumbSplit(for: crumbs, availableWidth: geo.size.width)
            HStack(spacing: 3) {
                if !split.hidden.isEmpty {
                    Menu("…") {
                        ForEach(split.hidden, id: \.url) { place in
                            Button(place.name) { open(place.url) }.help(place.url.path)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                crumbLine(split.shown)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18)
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
struct FullPath: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 17)
            .help(text)
    }
}
