import Foundation
import SwiftUI

struct QuickOpenCandidate: Identifiable, Equatable {
    enum Kind: String {
        case favorite = "收藏"
        case recent = "最近"
        case tab = "标签页"
        case workspace = "工作区"
        case command = "命令"
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
    let symbol: String
    let targetURL: URL?
    let paneIndex: Int?
    let tabID: UUID?
    let presetID: UUID?
    let commandID: String?

    init(
        id: String,
        kind: Kind,
        title: String,
        subtitle: String,
        symbol: String,
        targetURL: URL? = nil,
        paneIndex: Int? = nil,
        tabID: UUID? = nil,
        presetID: UUID? = nil,
        commandID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.targetURL = targetURL
        self.paneIndex = paneIndex
        self.tabID = tabID
        self.presetID = presetID
        self.commandID = commandID
    }
}

enum QuickOpenMatcher {
    static func filter(_ candidates: [QuickOpenCandidate], query: String, limit: Int = 40) -> [QuickOpenCandidate] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else {
            return Array(candidates.prefix(limit))
        }

        var scored: [(score: Int, order: Int, candidate: QuickOpenCandidate)] = []
        scored.reserveCapacity(candidates.count)

        for (index, candidate) in candidates.enumerated() {
            let title = candidate.title.lowercased()
            let subtitle = candidate.subtitle.lowercased()
            if title.hasPrefix(needle) {
                scored.append((0, index, candidate))
            } else if title.contains(needle) {
                scored.append((1, index, candidate))
            } else if subtitle.contains(needle) {
                scored.append((2, index, candidate))
            } else if isSubsequence(needle, of: title) {
                scored.append((3, index, candidate))
            } else if isSubsequence(needle, of: subtitle) {
                scored.append((4, index, candidate))
            }
        }

        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score < b.score }
                return a.order < b.order
            }
            .prefix(limit)
            .map(\.candidate)
    }

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var needleIndex = needle.startIndex
        for char in haystack {
            if char == needle[needleIndex] {
                needleIndex = needle.index(after: needleIndex)
                if needleIndex == needle.endIndex {
                    return true
                }
            }
        }
        return false
    }
}

@MainActor
struct QuickOpenSheet: View {
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        let candidates = buildCandidates()
        let results = QuickOpenMatcher.filter(candidates, query: query)
        let clampedIndex = results.isEmpty ? 0 : min(max(0, selectedIndex), results.count - 1)

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L("快速打开收藏、标签页或命令…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .onSubmit {
                        guard results.indices.contains(clampedIndex) else { return }
                        execute(results[clampedIndex])
                    }
                    .onChange(of: query) { _ in
                        selectedIndex = 0
                    }
                    .onMoveCommand { direction in
                        guard !results.isEmpty else { return }
                        switch direction {
                        case .down:
                            selectedIndex = min(results.count - 1, clampedIndex + 1)
                        case .up:
                            selectedIndex = max(0, clampedIndex - 1)
                        default:
                            break
                        }
                    }
                Button(L("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)

            Divider()

            if results.isEmpty {
                VStack(spacing: 6) {
                    Text(L("没有匹配的结果"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, candidate in
                                let isSelected = (index == clampedIndex)
                                HStack(spacing: 10) {
                                    Image(systemName: candidate.symbol)
                                        .frame(width: 18)
                                        .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(candidate.title)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1)
                                        if !candidate.subtitle.isEmpty {
                                            Text(candidate.subtitle)
                                                .font(.system(size: 11, design: .monospaced))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .foregroundStyle(isSelected ? Color.white.opacity(0.82) : Color.secondary)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Text(L(candidate.kind.rawValue))
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.07),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.accentColor : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .contentShape(Rectangle())
                                .id(candidate.id)
                                .onTapGesture {
                                    execute(candidate)
                                }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: clampedIndex) { index in
                        if results.indices.contains(index) {
                            proxy.scrollTo(results[index].id)
                        }
                    }
                }
            }
        }
        .frame(width: 520, height: 380)
        .onAppear {
            searchFocused = true
        }
    }

    private func buildCandidates() -> [QuickOpenCandidate] {
        var list: [QuickOpenCandidate] = []
        var seenPaths = Set<String>()

        for fav in model.sidebarFavorites {
            let path = fav.url.standardizedFileURL.path
            seenPaths.insert(path)
            list.append(QuickOpenCandidate(
                id: "fav:\(fav.id.uuidString)",
                kind: .favorite,
                title: fav.name,
                subtitle: path,
                symbol: "star.fill",
                targetURL: fav.url
            ))
        }

        for recent in model.recents {
            let path = recent.url.standardizedFileURL.path
            guard seenPaths.insert(path).inserted else { continue }
            list.append(QuickOpenCandidate(
                id: "recent:\(path)",
                kind: .recent,
                title: recent.name,
                subtitle: path,
                symbol: "clock",
                targetURL: recent.url
            ))
        }

        let totalTabs = model.panes.reduce(0) { $0 + $1.tabs.count }
        if totalTabs > 1 {
            for (paneIndex, pane) in model.panes.enumerated() {
                for tab in pane.tabs {
                    list.append(QuickOpenCandidate(
                        id: "tab:\(paneIndex):\(tab.id.uuidString)",
                        kind: .tab,
                        title: tab.title,
                        subtitle: "第 \(paneIndex + 1) 栏 · \(tab.url.path)",
                        symbol: "rectangle.on.rectangle",
                        paneIndex: paneIndex,
                        tabID: tab.id
                    ))
                }
            }
        }

        for preset in model.presetStore.presets {
            let summary = "\(preset.workspace.paneCount) 栏 · \((preset.workspace.splitOrientation ?? .vertical).title)"
            list.append(QuickOpenCandidate(
                id: "preset:\(preset.id.uuidString)",
                kind: .workspace,
                title: preset.name,
                subtitle: summary,
                symbol: "square.stack.3d.up",
                presetID: preset.id
            ))
        }

        var commands: [(id: String, title: String, subtitle: String, symbol: String)] = [
            ("newFolder", L("新建文件夹"), "⌘⇧N", "folder.badge.plus"),
            ("newFile", L("新建文件"), "⌘⌥N", "doc.badge.plus"),
            ("newTab", L("新建标签页"), "⌘T", "plus.square.on.square"),
            ("addPane", L("添加目录栏"), "⌥⌘=", "plus.rectangle"),
            ("clonePane", L("克隆当前目录栏"), "", "doc.on.doc"),
            ("diskUsage", L("分析当前目录占用空间"), "⇧⌘U", "chart.bar.xaxis"),
            ("workspacePresets", L("管理 / 保存工作区预设"), "", "square.stack.3d.up"),
            ("toggleAmbientEffects", AppThemeStore.shared.effectsEnabled ? L("关闭季节动态特效", "Disable Seasonal Effects") : L("开启季节动态特效", "Enable Seasonal Effects"), "", "snowflake"),
            ("christmasEgg", L("拆开圣诞彩蛋", "Open Christmas Surprise"), "🎄", "gift.fill"),
            ("cycleAppearance", L("切换浅色 / 深色模式", "Switch Light / Dark Appearance"), AppThemeStore.shared.appearance.displayName, "circle.lefthalf.filled"),
            ("cycleTheme", L("切换外观皮肤", "Switch Theme"), AppThemeStore.shared.activeTheme.displayName, "paintpalette"),
            ("toggleDropStack", model.showDropStack ? L("隐藏暂存篮") : L("显示暂存篮"), "⌥⌘D", "tray.and.arrow.down"),
            ("showActivityLog", L("显示活动日志"), "⌥⌘A", "list.bullet.rectangle"),
            ("toggleInspector", model.showInspector ? L("隐藏检查器") : L("显示检查器"), "⌘I", "sidebar.right"),
            ("openTerminal", L("在终端中打开当前目录"), "⌘⇧T", "terminal"),
        ]
        if model.paneCount >= 2 {
            commands.append(("swapPanes", L("交换目录栏"), "", "arrow.left.arrow.right"))
            commands.append(("toggleSplitOrientation", model.splitOrientation == .vertical ? L("切换为上下分栏") : L("切换为左右分栏"), "", "rectangle.split.1x2"))
            commands.append(("toggleSyncBrowsing", model.syncBrowsing ? L("关闭同步浏览") : L("开启同步浏览"), "⇧⌘S", "arrow.triangle.2.circlepath"))
            commands.append(("comparePanes", L("比较目录"), "", "rectangle.split.2x1"))
        }
        if model.current.selectedEntries.count >= 2 {
            commands.append(("batchRename", L("批量重命名…"), "", "pencil.and.outline"))
        }
        if model.undoStack.canUndo {
            commands.append(("undo", model.undoStack.undoTitle, "⌘Z", "arrow.uturn.backward"))
        }
        if model.undoStack.canRedo {
            commands.append(("redo", model.undoStack.redoTitle, "⇧⌘Z", "arrow.uturn.forward"))
        }

        for cmd in commands {
            list.append(QuickOpenCandidate(
                id: "cmd:\(cmd.id)",
                kind: .command,
                title: cmd.title,
                subtitle: cmd.subtitle,
                symbol: cmd.symbol,
                commandID: cmd.id
            ))
        }

        return list
    }

    private func execute(_ candidate: QuickOpenCandidate) {
        dismiss()
        if let presetID = candidate.presetID,
           let preset = model.presetStore.presets.first(where: { $0.id == presetID }) {
            model.applyWorkspacePreset(preset)
            return
        }
        if let paneIndex = candidate.paneIndex, let tabID = candidate.tabID, model.panes.indices.contains(paneIndex) {
            model.focus(paneIndex)
            model.panes[paneIndex].selectTab(tabID)
            return
        }
        if let url = candidate.targetURL {
            model.openPlace(url)
            return
        }
        switch candidate.commandID {
        case "newFolder": model.create(folder: true)
        case "newFile": model.create(folder: false)
        case "newTab": model.current.addTab()
        case "addPane": model.addPane()
        case "clonePane": model.cloneCurrentPane()
        case "diskUsage": model.analyzeDiskUsage()
        case "workspacePresets": model.showWorkspacePresets = true
        case "toggleAmbientEffects": AppThemeStore.shared.effectsEnabled.toggle()
        case "christmasEgg": AppThemeStore.shared.triggerChristmasEasterEgg()
        case "cycleAppearance":
            let allModes = AppAppearanceMode.allCases
            if let idx = allModes.firstIndex(of: AppThemeStore.shared.appearance) {
                AppThemeStore.shared.appearance = allModes[(idx + 1) % allModes.count]
            }
        case "cycleTheme":
            let all = AppThemeSelection.allCases
            if let idx = all.firstIndex(of: AppThemeStore.shared.selection) {
                AppThemeStore.shared.selection = all[(idx + 1) % all.count]
            }
        case "swapPanes": model.swap()
        case "toggleSplitOrientation": model.toggleSplitOrientation()
        case "toggleSyncBrowsing": model.toggleSyncBrowsing()
        case "comparePanes": model.compareOther()
        case "toggleDropStack": model.showDropStack.toggle(); model.save()
        case "showActivityLog": model.showActivityLog = true
        case "toggleInspector": model.showInspector.toggle(); model.save()
        case "openTerminal": model.openTerminal(at: model.current.url)
        case "batchRename": model.startBatchRename()
        case "undo": model.undoLastAction()
        case "redo": model.redoLastAction()
        default: break
        }
    }
}
