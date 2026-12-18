import AppKit
import Foundation

struct SavedPane: Codable {
    var path: String
    var showHidden: Bool
    var view: String
}

struct SavedWorkspace: Codable {
    var panes: [SavedPane]
    var paneCount: Int
    var active: Int
    var iconSize: Double
    var showSidebar: Bool
    var showPathBar: Bool
    var showStatus: Bool
}

@MainActor
final class PaneModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var url: URL
    @Published var entries: [FileEntry] = []
    @Published var selection: Set<URL> = []
    @Published var filter = ""
    @Published var searchHits: [FileEntry]?
    @Published var showHidden = false
    @Published var sortKey = "name"
    @Published var sortAscending = true
    @Published var view = "list"
    @Published var error: String?
    @Published var loading = false
    @Published var editingPath = false
    @Published var editText = ""
    @Published var suggestions: [URL] = []
    @Published var renaming: URL?
    @Published var renameText = ""
    @Published var pathExpanded = false

    private var history: [URL]
    private var hist = 0
    private var token = 0

    init(url: URL) {
        self.url = url.standardizedFileURL
        history = [self.url]
    }

    var canBack: Bool { hist > 0 }
    var canForward: Bool { hist < history.count - 1 }
    var parentName: String {
        let segs = FileService.breadcrumb(for: url)
        return segs.count >= 2 ? segs[segs.count - 2].name : ""
    }
    var leafName: String {
        url.path == "/" ? "电脑" : url.lastPathComponent
    }

    var visible: [FileEntry] {
        let source = searchHits ?? entries
        let shown = source.filter { showHidden || !$0.hidden }
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = (q.isEmpty || searchHits != nil) ? shown : shown.filter { $0.name.lowercased().contains(q) }
        return filtered.sorted { a, b in
            if searchHits == nil && a.isDirectory != b.isDirectory { return a.isDirectory }
            let order: ComparisonResult
            switch sortKey {
            case "size": order = compare(a.size, b.size)
            case "mtime": order = a.modified.compare(b.modified)
            case "kind": order = a.kind.localizedStandardCompare(b.kind)
            default: order = a.name.localizedStandardCompare(b.name)
            }
            return sortAscending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    var selectedEntries: [FileEntry] {
        visible.filter { selection.contains($0.url) }
    }

    func reload() {
        token += 1
        let current = token
        let target = url
        loading = true
        error = nil
        Task.detached {
            let result = Result { try FileService.list(target) }
            await MainActor.run {
                guard current == self.token else { return }
                self.loading = false
                switch result {
                case .success(let rows):
                    self.entries = rows
                    self.error = nil
                    self.url = target
                case .failure(let err):
                    self.entries = []
                    self.error = err.localizedDescription
                }
            }
        }
    }

    func navigate(_ next: URL, push: Bool = true) {
        let next = next.standardizedFileURL
        searchHits = nil
        filter = ""
        editingPath = false
        renaming = nil
        selection = []
        if push && next != url {
            history = Array(history.prefix(hist + 1))
            history.append(next)
            hist = history.count - 1
        }
        url = next
        reload()
    }

    func back() {
        guard canBack else { return }
        hist -= 1
        navigate(history[hist], push: false)
    }

    func forward() {
        guard canForward else { return }
        hist += 1
        navigate(history[hist], push: false)
    }

    func goUp() {
        let parent = url.deletingLastPathComponent()
        if parent.path != url.path { navigate(parent) }
    }

    private func compare(_ a: Int64, _ b: Int64) -> ComparisonResult {
        if a == b { return .orderedSame }
        return a < b ? .orderedAscending : .orderedDescending
    }
}

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published var panes: [PaneModel]
    @Published var paneCount = 2
    @Published var active = 0
    @Published var lastOther = 1
    @Published var showSidebar = true
    @Published var showPathBar = true
    @Published var showStatus = true
    @Published var iconSize: Double = 18
    @Published var cut: [URL] = []
    @Published var clip: (TransferOp, [URL])?
    @Published var conflict: ConflictRequest?
    @Published var toast: String?
    @Published var favorites: [Place] = []
    @Published var volumes: [VolumeInfo] = []
    @Published var pendingSelect: URL?

    init() {
        let home = FileService.home
        let downloads = home.appendingPathComponent("Downloads")
        let left = FileManager.default.fileExists(atPath: downloads.path) ? downloads : home
        let saved = Self.load()
        if let saved, !saved.panes.isEmpty {
            panes = saved.panes.map { PaneModel(url: URL(fileURLWithPath: $0.path)) }
            paneCount = min(3, max(1, saved.paneCount))
            active = min(saved.active, max(0, paneCount - 1))
            iconSize = saved.iconSize
            showSidebar = saved.showSidebar
            showPathBar = saved.showPathBar
            showStatus = saved.showStatus
            for (item, pane) in zip(saved.panes, panes) {
                pane.showHidden = item.showHidden
                pane.view = item.view
            }
        } else {
            panes = [PaneModel(url: left), PaneModel(url: home)]
        }
        while panes.count < 3 {
            panes.append(PaneModel(url: home))
        }
        refreshPlaces()
        visiblePanes.forEach { $0.reload() }
    }

    var visiblePanes: [PaneModel] { Array(panes.prefix(paneCount)) }
    var current: PaneModel { panes[min(active, panes.count - 1)] }

    func otherIndex() -> Int? {
        guard paneCount >= 2 else { return nil }
        if paneCount == 2 { return active == 0 ? 1 : 0 }
        if lastOther != active && lastOther < paneCount { return lastOther }
        return (active + 1) % paneCount
    }

    func focus(_ index: Int) {
        guard index >= 0, index < paneCount else { return }
        if index != active { lastOther = active }
        active = index
    }

    func colliding(_ index: Int) -> Bool {
        let leaf = panes[index].leafName
        return visiblePanes.enumerated().contains { $0.offset != index && $0.element.leafName == leaf }
    }

    func openPlace(_ url: URL, inOther: Bool = false) {
        let index = inOther ? (otherIndex() ?? active) : active
        panes[index].navigate(url)
        focus(index)
        save()
    }

    func go(raw: String, pane: PaneModel) {
        do {
            let dest = try FileService.resolveInput(raw, base: pane.url)
            if let file = FileService.selectedFileIfAny(raw, base: pane.url) {
                pendingSelect = file
            }
            pane.navigate(dest)
            if let pending = pendingSelect {
                pane.selection = [pending]
                pendingSelect = nil
            }
            save()
        } catch {
            show(error.localizedDescription)
        }
    }

    func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy = .ask) {
        let sources = sources.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !sources.isEmpty else {
            show("先选择文件")
            return
        }
        do {
            try FileService.transfer(op: op, sources: sources, dest: dest, policy: policy)
            if op == .move { cut = [] }
            clip = nil
            show(op == .move ? "已移动" : "已复制")
            reloadAll()
        } catch let FileError.conflict(items) {
            conflict = ConflictRequest(op: op, sources: sources, dest: dest, items: items)
        } catch {
            show(error.localizedDescription)
        }
    }

    func sendToOther(_ op: TransferOp) {
        guard let other = otherIndex() else {
            show("先打开两栏")
            return
        }
        transfer(op: op, sources: current.selectedEntries.map(\.url), dest: panes[other].url)
    }

    func cutSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        cut = urls
        clip = (.move, urls)
        show("待移动 \(urls.count) 项")
    }

    func copySelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        cut = []
        clip = (.copy, urls)
        show("已拷贝 \(urls.count) 项")
    }

    func paste() {
        guard let clip else { show("剪贴板里没有文件"); return }
        transfer(op: clip.0, sources: clip.1, dest: current.url)
    }

    func copyPaths() {
        let urls = current.selectedEntries.map(\.url)
        let text = (urls.isEmpty ? [current.url] : urls).map(\.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        show("已复制路径")
    }

    func create(folder: Bool) {
        do {
            let url = try folder ? FileService.createFolder(in: current.url) : FileService.createFile(in: current.url)
            current.reload()
            current.selection = [url]
            current.renaming = url
            current.renameText = url.lastPathComponent
        } catch {
            show(error.localizedDescription)
        }
    }

    func commitRename() {
        guard let url = current.renaming else { return }
        let name = current.renameText
        current.renaming = nil
        do {
            let dest = try FileService.rename(url, to: name)
            current.reload()
            current.selection = [dest]
        } catch {
            show(error.localizedDescription)
        }
    }

    func trashSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { return }
        do {
            try FileService.trash(urls)
            current.selection = []
            reloadAll()
        } catch {
            show(error.localizedDescription)
        }
    }

    func searchCurrent() {
        let q = current.filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { show("先在筛选框输入名字"); return }
        let root = current.url
        Task.detached {
            let hits = FileService.search(root: root, query: q)
            await MainActor.run {
                self.current.searchHits = hits
                self.current.selection = []
            }
        }
    }

    func reveal(_ url: URL) {
        current.navigate(url.deletingLastPathComponent())
        current.selection = [url]
    }

    func reloadAll() {
        visiblePanes.forEach { $0.reload() }
        refreshPlaces()
        save()
    }

    func refreshPlaces() {
        favorites = FileService.favorites()
        volumes = FileService.volumes()
    }

    func setPaneCount(_ count: Int) {
        paneCount = min(3, max(1, count))
        if active >= paneCount { focus(paneCount - 1) }
        save()
    }

    func swap() {
        guard paneCount >= 2 else { return }
        panes.swapAt(0, 1)
        objectWillChange.send()
        save()
    }

    func resetSession() {
        let home = FileService.home
        let downloads = home.appendingPathComponent("Downloads")
        panes[0].navigate(FileManager.default.fileExists(atPath: downloads.path) ? downloads : home)
        panes[1].navigate(home)
        paneCount = 2
        focus(0)
        save()
    }

    func show(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == text { toast = nil }
        }
    }

    func save() {
        let data = SavedWorkspace(
            panes: panes.prefix(3).map { SavedPane(path: $0.url.path, showHidden: $0.showHidden, view: $0.view) },
            paneCount: paneCount,
            active: active,
            iconSize: iconSize,
            showSidebar: showSidebar,
            showPathBar: showPathBar,
            showStatus: showStatus
        )
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: "alongside.workspace")
        }
    }

    static func load() -> SavedWorkspace? {
        guard let data = UserDefaults.standard.data(forKey: "alongside.workspace") else { return nil }
        return try? JSONDecoder().decode(SavedWorkspace.self, from: data)
    }
}

struct ConflictRequest: Identifiable {
    let id = UUID()
    let op: TransferOp
    let sources: [URL]
    let dest: URL
    let items: [NameConflict]
}
