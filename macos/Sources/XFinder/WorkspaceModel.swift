import AppKit
import Combine
import Foundation

struct PaneTab: Identifiable, Equatable, Codable, Sendable {
    var id: UUID
    var url: URL
    var history: [URL]
    var hist: Int

    init(id: UUID = UUID(), url: URL) {
        let normalized = url.standardizedFileURL
        self.id = id
        self.url = normalized
        self.history = [normalized]
        self.hist = 0
    }

    var title: String {
        FileService.displayName(for: url)
    }
}

struct SavedPane: Codable, Equatable {
    var path: String
    var showHidden: Bool
    var view: String
    var iconSize: Double?
    var compactRows: Bool?
    var dateColumnWidth: Double?
    var sizeColumnWidth: Double?
    var visibleColumns: [ListColumn]?
    var tabPaths: [String]?
    var activeTabIndex: Int?
    var calculateFolderSizes: Bool?
}

struct SavedWorkspace: Codable, Equatable {
    var panes: [SavedPane]
    var paneCount: Int
    var active: Int
    var iconSize: Double
    var showSidebar: Bool
    var showPathBar: Bool
    var showStatus: Bool
    var showToolbar: Bool?
    var showInspector: Bool?
    var rightPanelModule: RightPanelModule?
    var showDropStack: Bool?
    var showBottomDrawer: Bool?
    var bottomDrawerModule: BottomDrawerModule?
    var splitOrientation: PaneSplitOrientation?
}

enum OutlineExpandAction: Equatable {
    case expand
    case collapse
}

@MainActor
final class PaneModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var url: URL
    @Published private(set) var entries: [FileEntry] = [] { didSet { sortEntries() } }
    @Published var selection: Set<URL> = [] {
        didSet {
            if let renaming, !selection.contains(renaming) {
                self.renaming = nil
            }
        }
    }
    @Published var filterFocus = 0
    @Published var filter = "" { didSet { filterEntries() } }
    @Published var activeFilters: Set<QuickFilterKind> = [] { didSet { filterEntries() } }
    @Published var searchIncludeContent = false
    @Published var searchHits: [FileEntry]? { didSet { sortEntries() } }
    @Published var activeTag: TagGroup?
    @Published var tagLoading = false
    @Published var showingAllTags = false
    @Published var openedTagFromAllTags = false
    @Published var scrollTarget: URL?
    @Published private(set) var scrollRequestCount = 0
    @Published var showHidden = false { didSet { filterEntries(); onLocationChange?() } }
    @Published var sortKey = "name" { didSet { sortEntries() } }
    @Published var sortAscending = true { didSet { sortEntries() } }
    @Published var view: String {
        didSet {
            if oldValue != view { iconSize = Self.defaultSize(for: view) }
            onLocationChange?()
        }
    }
    @Published var iconSize: Double { didSet { onLayoutChange?() } }
    @Published var compactRows: Bool { didSet { onLocationChange?() } }
    @Published var calculateFolderSizes: Bool {
        didSet {
            onLocationChange?()
            if calculateFolderSizes {
                computeFolderSizesIfNeeded(for: url, entries: entries)
            } else {
                folderSizeTask?.cancel()
                folderSizeTask = nil
            }
        }
    }
    /// 列表视图列宽（可拖拽调整）
    @Published var dateColumnWidth: Double = 148 { didSet { onLayoutChange?() } }
    @Published var sizeColumnWidth: Double = 52 { didSet { onLayoutChange?() } }
    @Published var visibleColumns: Set<ListColumn> = [.modified, .size] { didSet { onLayoutChange?() } }
    @Published private(set) var tabs: [PaneTab] = []
    @Published private(set) var activeTabID: UUID = UUID()
    @Published private(set) var closedTabs: [URL] = []
    @Published var error: String?
    @Published var loading = false
    @Published var editingPath = false
    @Published var editText = ""
    @Published var renaming: URL?
    @Published var renameText = ""
    @Published private(set) var visible: [FileEntry] = []
    @Published private(set) var freeSpace: Int64?
    @Published private(set) var breadcrumb: [Place] = []
    @Published private(set) var gitStatus: GitRepoStatus?
    @Published private(set) var outlineExpandRequestID = 0
    private(set) var outlineExpandAction: OutlineExpandAction?
    private var gitStatusTask: Task<Void, Never>?

    func requestOutlineExpand(_ action: OutlineExpandAction) {
        outlineExpandAction = action
        outlineExpandRequestID += 1
    }

    var onLocationChange: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    var onNavigateDelta: ((_ from: URL, _ to: URL) -> Void)?
    private var sorted: [FileEntry] = []
    private var rowIndices: [URL: Int] = [:]
    private var readTask: Task<DirectoryContents, Error>?
    private var searchTask: Task<[FileEntry], Never>?
    private var sortTask: Task<([FileEntry], [URL: Int]), Never>?
    private var filterTask: Task<[FileEntry], Never>?
    private var packageSizeTask: Task<Void, Never>?
    private var folderSizeTask: Task<Void, Never>?
    private let watcher = DirectoryWatcher()
    private var watchedPath: String?
    private var pendingReload = false
    private var lastClickedURL: URL?
    private var lastClickTime: TimeInterval = 0
    private(set) var selectionAnchor: URL?
    private var selectionCursor: URL?
    private var typeAheadBuffer = ""
    private var lastTypeAheadTime: TimeInterval = 0
    var iconGridColumns = 1

    private var history: [URL]
    private var hist = 0


    init(url: URL) {
        let normalized = url.standardizedFileURL
        self.url = normalized
        history = [normalized]
        let initialTab = PaneTab(url: normalized)
        self.tabs = [initialTab]
        self.activeTabID = initialTab.id
        let view = UserDefaults.standard.string(forKey: "xfinder.defaultView") ?? "list"
        self.view = view
        iconSize = Self.defaultSize(for: view)
        compactRows = UserDefaults.standard.bool(forKey: "xfinder.defaultCompactRows")
        showHidden = UserDefaults.standard.bool(forKey: "xfinder.defaultShowHidden")
        calculateFolderSizes = UserDefaults.standard.bool(forKey: "xfinder.defaultCalculateFolderSizes")
    }

    func addTab(at tabURL: URL? = nil, select: Bool = true) {
        syncActiveTabState()
        let tab = PaneTab(url: tabURL ?? url)
        tabs.append(tab)
        if select {
            switchToTab(tab.id)
        } else {
            onLocationChange?()
        }
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, tabs.contains(where: { $0.id == id }) else { return }
        syncActiveTabState()
        switchToTab(id)
    }

    var canReopenClosedTab: Bool { !closedTabs.isEmpty }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let closingActive = (id == activeTabID)
        let closedURL = tabs[index].url
        closedTabs.append(closedURL)
        if closedTabs.count > 20 {
            closedTabs.removeFirst(closedTabs.count - 20)
        }
        tabs.remove(at: index)
        if closingActive {
            let nextIndex = min(index, tabs.count - 1)
            switchToTab(tabs[nextIndex].id)
        } else {
            onLocationChange?()
        }
    }

    func reopenLastClosedTab() {
        guard let url = closedTabs.popLast() else { return }
        addTab(at: url, select: true)
    }

    func nextTab() {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let next = tabs[(index + 1) % tabs.count]
        selectTab(next.id)
    }

    var activeTabIndex: Int? {
        tabs.firstIndex { $0.id == activeTabID }
    }

    func restoreTabs(paths: [String], activeIndex: Int) {
        let urls = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        guard !urls.isEmpty else { return }
        tabs = urls.map { PaneTab(url: $0) }
        let clamped = min(max(0, activeIndex), tabs.count - 1)
        let target = tabs[clamped]
        activeTabID = target.id
        url = target.url
        history = target.history
        hist = target.hist
    }

    private func syncActiveTabState() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        tabs[index].url = url
        tabs[index].history = history
        tabs[index].hist = hist
    }

    private func switchToTab(_ id: UUID) {
        guard let target = tabs.first(where: { $0.id == id }) else { return }
        activeTabID = id
        history = target.history
        hist = target.hist
        navigate(target.url, push: false)
    }

    private static func defaultSize(for view: String) -> Double {
        let value = UserDefaults.standard.double(forKey: "xfinder.defaultIconSize." + view)
        return value > 0 ? value : (view == "icon" ? 48 : 18)
    }

    var canBack: Bool { hist > 0 }
    var canForward: Bool { hist < history.count - 1 }

    func select(url: URL, extendRange: Bool, toggle: Bool) {
        if extendRange {
            let anchor = selectionAnchor ?? selectedEntries.first?.url ?? url
            if let anchorIndex = visible.firstIndex(where: { $0.url == anchor }),
               let targetIndex = visible.firstIndex(where: { $0.url == url }) {
                let lower = min(anchorIndex, targetIndex)
                let upper = max(anchorIndex, targetIndex)
                let rangeURLs = visible[lower...upper].map(\.url)
                if toggle {
                    selection.formUnion(rangeURLs)
                } else {
                    selection = Set(rangeURLs)
                }
                selectionAnchor = anchor
                selectionCursor = url
                return
            }
        }
        if toggle {
            if selection.contains(url) {
                selection.remove(url)
            } else {
                selection.insert(url)
            }
            selectionAnchor = url
            selectionCursor = url
        } else {
            selection = [url]
            selectionAnchor = url
            selectionCursor = url
        }
    }

    func moveSelection(by delta: Int, extend: Bool = false) {
        guard !visible.isEmpty else { return }
        let currentIndex: Int?
        if let cursor = selectionCursor, let idx = visible.firstIndex(where: { $0.url == cursor }) {
            currentIndex = idx
        } else if let anchor = selectionAnchor, let idx = visible.firstIndex(where: { $0.url == anchor }) {
            currentIndex = idx
        } else if let firstSelected = visible.firstIndex(where: { selection.contains($0.url) }) {
            currentIndex = firstSelected
        } else {
            currentIndex = nil
        }

        let nextIndex: Int
        if let currentIndex {
            nextIndex = min(max(0, currentIndex + delta), visible.count - 1)
        } else {
            nextIndex = delta >= 0 ? 0 : visible.count - 1
        }
        let targetURL = visible[nextIndex].url

        if extend {
            let anchor = selectionAnchor ?? (currentIndex.map { visible[$0].url } ?? targetURL)
            selectionAnchor = anchor
            selectionCursor = targetURL
            if let anchorIndex = visible.firstIndex(where: { $0.url == anchor }) {
                let lower = min(anchorIndex, nextIndex)
                let upper = max(anchorIndex, nextIndex)
                selection = Set(visible[lower...upper].map(\.url))
            } else {
                selection = [targetURL]
            }
        } else {
            selection = [targetURL]
            selectionAnchor = targetURL
            selectionCursor = targetURL
        }
        scrollTarget = targetURL
        scrollRequestCount += 1
    }

    @discardableResult
    func typeAhead(
        _ characters: String,
        at now: TimeInterval = ProcessInfo.processInfo.systemUptime,
        resetInterval: TimeInterval = 0.8
    ) -> URL? {
        guard !visible.isEmpty, !characters.isEmpty else { return nil }
        let normalized = characters.lowercased()
        let isExpired = now < lastTypeAheadTime || (now - lastTypeAheadTime) > resetInterval
        let isRepeatedSingleChar = !isExpired && typeAheadBuffer == normalized && normalized.count == 1
        if isExpired {
            typeAheadBuffer = normalized
        } else if !isRepeatedSingleChar {
            typeAheadBuffer += normalized
        }
        lastTypeAheadTime = now

        let prefix = typeAheadBuffer
        let startIndex: Int
        if isRepeatedSingleChar,
           let current = selectionCursor ?? selectedEntries.first?.url,
           let idx = visible.firstIndex(where: { $0.url == current }) {
            startIndex = (idx + 1) % visible.count
        } else {
            startIndex = 0
        }

        let count = visible.count
        for offset in 0..<count {
            let entry = visible[(startIndex + offset) % count]
            if entry.name.lowercased().hasPrefix(prefix) {
                selection = [entry.url]
                selectionAnchor = entry.url
                selectionCursor = entry.url
                scrollTarget = entry.url
                scrollRequestCount += 1
                return entry.url
            }
        }
        return nil
    }

    func isDoubleClick(
        on url: URL,
        at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
        interval: TimeInterval = NSEvent.doubleClickInterval
    ) -> Bool {
        let isDoubleClick = lastClickedURL == url &&
            time >= lastClickTime &&
            time - lastClickTime <= interval
        lastClickedURL = isDoubleClick ? nil : url
        lastClickTime = time
        return isDoubleClick
    }

    var parentName: String {
        let parent = url.deletingLastPathComponent()
        return breadcrumb.dropLast().last?.name ?? (parent.path == "/" ? "电脑" : parent.lastPathComponent)
    }
    var leafName: String {
        breadcrumb.last?.name ?? (url.path == "/" ? "电脑" : url.lastPathComponent)
    }

    private func sortEntries() {
        sortTask?.cancel()
        sortTask = nil
        let source = searchHits ?? entries
        let foldersFirst = searchHits == nil
        let key = sortKey
        let ascending = sortAscending
        // 降到 500 项就异步排序，避免主线程卡顿
        if source.count < 500 {
            (sorted, rowIndices) = Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
            filterEntries()
            return
        }
        let task = Task.detached(priority: .userInitiated) {
            Self.ordered(source, foldersFirst: foldersFirst, key: key, ascending: ascending)
        }
        sortTask = task
        Task { [weak self] in
            let result = await task.value
            guard let self, !task.isCancelled else { return }
            (self.sorted, self.rowIndices) = result
            self.sortTask = nil
            self.filterEntries()
        }
    }

    nonisolated static func ordered(_ source: [FileEntry], foldersFirst: Bool, key: String, ascending: Bool) -> ([FileEntry], [URL: Int]) {
        let rows = source.sorted { a, b in
            if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
            let order: ComparisonResult
            switch key {
            case "size":
                order = a.size == b.size ? .orderedSame : (a.size < b.size ? .orderedAscending : .orderedDescending)
            case "mtime": order = a.modified.compare(b.modified)
            case "ctime": order = a.created.compare(b.created)
            case "kind": order = a.kind.localizedStandardCompare(b.kind)
            default: order = a.displayName.localizedStandardCompare(b.displayName)
            }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
        var index: [URL: Int] = [:]
        index.reserveCapacity(rows.count)
        for (offset, row) in rows.enumerated() { index[row.url] = offset }
        return (rows, index)
    }

    private func filterEntries() {
        filterTask?.cancel()
        filterTask = nil
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let showHidden = self.showHidden
        let isSearch = searchHits != nil
        let quickFilters = activeFilters
        if showHidden && quickFilters.isEmpty && (query.isEmpty || isSearch) {
            visible = sorted
            finishReloadIfNeeded()
            return
        }
        let source = sorted
        if source.count < 500 {
            visible = Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch, quickFilters: quickFilters)
            finishReloadIfNeeded()
            return
        }
        let task = Task.detached(priority: .userInitiated) {
            Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch, quickFilters: quickFilters)
        }
        filterTask = task
        Task { [weak self] in
            let result = await task.value
            guard let self, !task.isCancelled else { return }
            self.visible = result
            self.filterTask = nil
            self.finishReloadIfNeeded()
        }
    }

    private func finishReloadIfNeeded() {
        if pendingReload {
            pendingReload = false
            loading = false
        }
    }

    nonisolated private static func filtered(
        _ source: [FileEntry],
        query: String,
        showHidden: Bool,
        isSearch: Bool,
        quickFilters: Set<QuickFilterKind>
    ) -> [FileEntry] {
        var result: [FileEntry] = []
        result.reserveCapacity(source.count)
        let now = Date()
        for (index, entry) in source.enumerated() {
            if index.isMultiple(of: 256), Task.isCancelled { return [] }
            if (showHidden || !entry.hidden) &&
                (query.isEmpty || isSearch || FileService.matchesSearchPattern(entry.name, query: query) || FileService.matchesSearchPattern(entry.displayName, query: query)) &&
                QuickFilterKind.matchesAll(quickFilters, entry: entry, now: now) {
                result.append(entry)
            }
        }
        return result
    }

    var selectedEntries: [FileEntry] {
        guard !selection.isEmpty else { return [] }
        let topLevel = selection.compactMap { rowIndices[$0] }.sorted().map { sorted[$0] }
        if topLevel.count == selection.count { return topLevel }
        let nested = selection
            .filter { rowIndices[$0] == nil }
            .compactMap { nestedEntries[$0] }
            .sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        return topLevel + nested
    }

    /// Entries shown inside expanded folders of the outline list (not part of `entries`).
    private(set) var nestedEntries: [URL: FileEntry] = [:]

    func registerNestedEntries(_ items: [FileEntry]) {
        for item in items {
            nestedEntries[item.url] = item
        }
    }

    func reload(showSpinner: Bool = true) {
        readTask?.cancel()
        let target = url
        startWatchingIfNeeded(target)
        if showSpinner {
            pendingReload = true
            loading = true
        }
        error = nil
        refreshGitStatus(for: target)
        let task = Task.detached(priority: .userInitiated) {
            let entries = try FileService.list(target)
            try Task.checkCancellation()
            return DirectoryContents(entries: entries, freeSpace: FileService.freeSpace(at: target), breadcrumb: FileService.breadcrumb(for: target))
        }
        readTask = task
        Task { [weak self] in
            let result = await task.result
            guard let self, !task.isCancelled else { return }
            self.readTask = nil
            switch result {
            case .success(let contents):
                self.freeSpace = contents.freeSpace
                self.breadcrumb = contents.breadcrumb
                if self.searchHits == nil, !self.selection.isEmpty {
                    let keep = Set(contents.entries.map(\.url)).union(self.nestedEntries.keys)
                    self.selection.formIntersection(keep)
                }
                self.entries = contents.entries
                self.computePackageSizesIfNeeded(for: target, entries: contents.entries)
                if self.calculateFolderSizes {
                    self.computeFolderSizesIfNeeded(for: target, entries: contents.entries)
                }
            case .failure(let error):
                self.pendingReload = false
                self.loading = false
                self.entries = []
                self.freeSpace = nil
                self.selection = []
                self.error = error.localizedDescription
            }
        }
    }

    private func refreshGitStatus(for directory: URL) {
        gitStatusTask?.cancel()
        guard let root = GitService.findGitRoot(startingAt: directory) else {
            if gitStatus != nil { gitStatus = nil }
            gitStatusTask = nil
            return
        }
        if gitStatus?.rootPath != root.path {
            gitStatus = nil
        }
        let targetPath = directory.standardizedFileURL.path
        gitStatusTask = Task { [weak self] in
            let status = await GitService.status(at: directory)
            guard !Task.isCancelled, let self, self.url.standardizedFileURL.path == targetPath else { return }
            if self.gitStatus != status { self.gitStatus = status }
        }
    }

    private func computePackageSizesIfNeeded(for directoryURL: URL, entries: [FileEntry]) {
        packageSizeTask?.cancel()
        let pending = entries.filter { $0.isPackage && $0.size < 0 }
        guard !pending.isEmpty else {
            packageSizeTask = nil
            return
        }
        let targetPath = directoryURL.standardizedFileURL.path
        packageSizeTask = Task { [weak self] in
            var batch: [URL: Int64] = [:]
            for item in pending {
                if Task.isCancelled { return }
                let target = item.targetPath.map { URL(fileURLWithPath: $0) } ?? item.url
                let modified = item.modified
                let size = await Task.detached(priority: .utility) {
                    (try? FileService.packageSize(at: target, modified: modified)) ?? 0
                }.value
                if Task.isCancelled { return }
                batch[item.url] = size
                if batch.count >= 8 {
                    guard let self, self.url.standardizedFileURL.path == targetPath else { return }
                    self.applyPackageSizes(batch)
                    batch.removeAll(keepingCapacity: true)
                }
            }
            if !batch.isEmpty, !Task.isCancelled {
                guard let self, self.url.standardizedFileURL.path == targetPath else { return }
                self.applyPackageSizes(batch)
            }
            self?.packageSizeTask = nil
        }
    }

    private func computeFolderSizesIfNeeded(for directoryURL: URL, entries: [FileEntry]) {
        folderSizeTask?.cancel()
        guard calculateFolderSizes else {
            folderSizeTask = nil
            return
        }
        let pending = entries.filter { $0.isDirectory && !$0.isSymlink && $0.size < 0 }
        guard !pending.isEmpty else {
            folderSizeTask = nil
            return
        }
        let targetPath = directoryURL.standardizedFileURL.path
        folderSizeTask = Task { [weak self] in
            var batch: [URL: Int64] = [:]
            for item in pending {
                if Task.isCancelled { return }
                let target = item.targetPath.map { URL(fileURLWithPath: $0) } ?? item.url
                let modified = item.modified
                let size = await Task.detached(priority: .background) {
                    (try? FileService.packageSize(at: target, modified: modified)) ?? 0
                }.value
                if Task.isCancelled { return }
                batch[item.url] = size
                if batch.count >= 4 {
                    guard let self, self.calculateFolderSizes, self.url.standardizedFileURL.path == targetPath else { return }
                    self.applyPackageSizes(batch)
                    batch.removeAll(keepingCapacity: true)
                }
            }
            if !batch.isEmpty, !Task.isCancelled {
                guard let self, self.calculateFolderSizes, self.url.standardizedFileURL.path == targetPath else { return }
                self.applyPackageSizes(batch)
            }
            self?.folderSizeTask = nil
        }
    }

    private func applyPackageSizes(_ updates: [URL: Int64]) {
        guard !updates.isEmpty else { return }
        var changed = false
        let updated = entries.map { entry -> FileEntry in
            guard let newSize = updates[entry.url], entry.size != newSize else { return entry }
            changed = true
            return FileEntry(
                url: entry.url,
                name: entry.name,
                displayName: entry.displayName,
                isDirectory: entry.isDirectory,
                isPackage: entry.isPackage,
                isSymlink: entry.isSymlink,
                targetPath: entry.targetPath,
                size: newSize,
                modified: entry.modified,
                created: entry.created,
                kind: entry.kind,
                hidden: entry.hidden,
                tags: entry.tags
            )
        }
        if changed {
            entries = updated
        }
    }

    private func startWatchingIfNeeded(_ target: URL) {
        let normalizedPath = target.standardizedFileURL.path
        guard watchedPath != normalizedPath else { return }
        watchedPath = normalizedPath
        watcher.watch(url: target) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.url.standardizedFileURL.path == normalizedPath else { return }
                self.reload(showSpinner: false)
                if self.searchHits != nil && self.activeTag == nil && !self.filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.search()
                }
            }
        }
    }

    func search() {
        activeTag = nil
        tagLoading = false
        showingAllTags = false
        openedTagFromAllTags = false
        searchTask?.cancel()
        let root = url
        let query = filter
        let includeContent = searchIncludeContent
        let task = Task.detached(priority: .utility) {
            await FileService.spotlightSearch(root: root, query: query, includeContent: includeContent)
        }
        searchTask = task
        Task { [weak self] in
            let hits = await task.value
            guard let self, !task.isCancelled, self.filter == query else { return }
            self.searchHits = hits
            self.selection = []
        }
    }

    func cancelPendingSearchOnly() {
        searchTask?.cancel()
        searchTask = nil
    }

    func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        activeTag = nil
        tagLoading = false
        showingAllTags = false
        openedTagFromAllTags = false
        if searchHits != nil { searchHits = nil }
    }

    deinit {
        watcher.stop()
        readTask?.cancel()
        searchTask?.cancel()
        sortTask?.cancel()
        filterTask?.cancel()
        packageSizeTask?.cancel()
        folderSizeTask?.cancel()
        gitStatusTask?.cancel()
    }

    func navigate(_ next: URL, push: Bool = true) {
        let previous = url
        let next = next.standardizedFileURL
        clearSearch()
        filter = ""
        if next.path != previous.path {
            activeFilters = []
            folderSizeTask?.cancel()
        }
        editingPath = false
        renaming = nil
        selection = []
        selectionAnchor = nil
        selectionCursor = nil
        if next.path != previous.path {
            freeSpace = nil
            breadcrumb = []
            entries = []
            nestedEntries = [:]
        }
        if push && next != previous {
            history = Array(history.prefix(hist + 1))
            history.append(next)
            hist = history.count - 1
        }
        url = next
        syncActiveTabState()
        onLocationChange?()
        reload()
        if next.path != previous.path {
            onNavigateDelta?(previous, next)
        }
    }

    func historyItems(backward: Bool) -> [(Int, URL)] {
        let indices = backward ? Array((0..<hist).reversed()) : Array((hist + 1)..<history.count)
        return indices.map { ($0, history[$0]) }
    }

    func goHistory(_ index: Int) {
        guard history.indices.contains(index) else { return }
        hist = index
        navigate(history[hist], push: false)
    }

    func back() {
        guard canBack else { return }
        goHistory(hist - 1)
    }

    func forward() {
        guard canForward else { return }
        goHistory(hist + 1)
    }

    func goUp() {
        let parent = url.deletingLastPathComponent()
        if parent.path != url.path { navigate(parent) }
    }


}

@MainActor
final class WorkspaceModel: ObservableObject {
    private static let sidebarDefaultsVersion = 1
    @Published private(set) var panes: [PaneModel] = []
    var paneCount: Int { panes.count }
    @Published private(set) var layoutData: Data?
    @Published var showPaths = false
    @Published var previewItem: URL?
    @Published private(set) var previewURLs: [URL] = []
    @Published var showInspector = false
    @Published var rightPanelModule: RightPanelModule = .inspector
    @Published var showBottomDrawer = false
    @Published var bottomDrawerModule: BottomDrawerModule = AppPreferences.shared.defaultBottomDrawerModule
    let terminalStore = TerminalDrawerStore()
    @Published var showToolbar = true
    @Published var syncBrowsing = false
    @Published var showDropStack = false
    @Published var showQuickOpen = false
    @Published var showActivityLog = false
    @Published var splitOrientation: PaneSplitOrientation = .vertical
    @Published var showWorkspacePresets = false
    @Published var diskUsageRequest: DiskUsageRequest?
    @Published var duplicateRequest: DuplicateScanRequest?
    @Published var archiveBrowseRequest: ArchiveBrowseRequest?
    @Published var encryptedZipRequest: EncryptedZipRequest?
    let presetStore = WorkspacePresetStore()
    private var presetCancellable: AnyCancellable?
    private var localizationCancellable: AnyCancellable?
    @Published var transferLabel: String?
    @Published private(set) var transferProgress: TransferProgress?
    @Published var transferTarget: TransferTarget?
    @Published var comparison: ComparisonRequest?
    @Published var active = 0
    private var lastOther: UUID?
    private var initialized = false
    private static var didOpenFirstWindow = false
    private static let saveDebounceNanoseconds: UInt64 = 250_000_000
    private var placesTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var transferTask: Task<Void, Never>?
    private var transferCancelToken: TransferCancelToken?
    private var favoriteExistenceTask: Task<Void, Never>?
    private var undoCancellable: AnyCancellable?
    private var dropStackCancellable: AnyCancellable?
    private var isSyncingNavigation = false

    deinit {
        saveTask?.cancel()
        placesTask?.cancel()
        tagSearchTask?.cancel()
        transferTask?.cancel()
        transferCancelToken?.cancel()
        favoriteExistenceTask?.cancel()
    }
    @Published var showSidebar = true
    @Published var showPathBar = true
    @Published var showStatus = true
    var iconSize: Double {
        get { current.iconSize }
        set { current.iconSize = newValue }
    }
    @Published var showViewOptions = false
    @Published var tagEdit: TagEdit?
    @Published var batchRename: BatchRenameRequest?
    @Published var cut: [URL] = []
    let undoStack = WorkspaceUndoStack()
    let dropStack = DropStackStore()
    private(set) var trashedOriginals: [URL: URL] = [:]
    private static weak var cutOwner: WorkspaceModel?
    private var clipboardChange = -1
    @Published var conflict: ConflictRequest?
    @Published var toast: String?
    @Published var favorites: [Place] = []
    @Published private(set) var sidebarFavorites: [SidebarFavorite] = []
    @Published private(set) var sidebarFavoriteExistence: [UUID: Bool] = [:]
    @Published private(set) var sidebarFavoriteGroups: [String] = []
    @Published private(set) var sidebarSectionOrder: [SidebarSection] = []
    @Published var volumes: [VolumeInfo] = []
    @Published var recents: [Place] = []
    @Published var tagGroups: [TagGroup] = []
    @Published var allTagGroups: [TagGroup] = []
    private var tagSearchTask: Task<TaggedItems, Never>?
    private var tagSearchID = UUID()


    init() {
        let defaultsKey = "xfinder.sidebar.preferences"
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let preferences = try? JSONDecoder().decode(SidebarPreferences.self, from: data) {
            sidebarFavorites = preferences.favorites
            sidebarFavoriteGroups = preferences.groups
            let needsDefaultsMigration = preferences.defaultsVersion < Self.sidebarDefaultsVersion
            if needsDefaultsMigration {
                if !sidebarFavoriteGroups.contains("个人收藏") {
                    sidebarFavoriteGroups.insert("个人收藏", at: 0)
                }
                let cloudURL = FileService.home
                    .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
                    .standardizedFileURL
                sidebarFavorites.removeAll { favorite in
                    (favorite.name == "家目录" &&
                     favorite.symbol == "house" &&
                     favorite.groupName == "个人收藏" &&
                     favorite.url.standardizedFileURL == FileService.home.standardizedFileURL) ||
                    (favorite.name == "iCloud 云盘" &&
                     favorite.symbol == "icloud" &&
                     favorite.groupName == "iCloud 云盘" &&
                     favorite.url.standardizedFileURL == cloudURL)
                }
                if !sidebarFavorites.contains(where: { $0.groupName == "iCloud 云盘" }) {
                    sidebarFavoriteGroups.removeAll { $0 == "iCloud 云盘" }
                }
                for place in FileService.favorites() {
                    if let index = sidebarFavorites.firstIndex(where: {
                        $0.url.standardizedFileURL == place.url.standardizedFileURL
                    }) {
                        if ["app", "desktopcomputer", "doc", "arrow.down.circle"].contains(sidebarFavorites[index].symbol) {
                            sidebarFavorites[index].symbol = Self.favoriteSymbol(for: place)
                        }
                    } else {
                        sidebarFavorites.append(
                            SidebarFavorite(
                                name: place.name,
                                url: place.url,
                                symbol: Self.favoriteSymbol(for: place),
                                groupName: "个人收藏"
                            )
                        )
                    }
                }
                let defaultPlaces = FileService.favorites()
                let orderedDefaults = defaultPlaces.compactMap { place in
                    sidebarFavorites.first {
                        $0.groupName == "个人收藏" &&
                        $0.url.standardizedFileURL == place.url.standardizedFileURL
                    }
                }
                let defaultURLs = Set(defaultPlaces.map { $0.url.standardizedFileURL })
                let customPersonalFavorites = sidebarFavorites.filter {
                    $0.groupName == "个人收藏" && !defaultURLs.contains($0.url.standardizedFileURL)
                }
                let otherGroupFavorites = sidebarFavorites.filter { $0.groupName != "个人收藏" }
                sidebarFavorites = orderedDefaults + customPersonalFavorites + otherGroupFavorites
            }
            let fixedSections: [SidebarSection] = [.recents, .locations, .network, .tags]
            let availableSections = sidebarFavoriteGroups.map(SidebarSection.favoriteGroup) + fixedSections
            let storedSections = preferences.sectionOrder.filter { availableSections.contains($0) }
            sidebarSectionOrder = Self.completedSidebarOrder(storedSections, defaults: availableSections)
            if needsDefaultsMigration {
                sidebarSectionOrder = Self.completedSidebarOrder(
                    sidebarSectionOrder,
                    defaults: sidebarFavoriteGroups.map(SidebarSection.favoriteGroup) + fixedSections
                )
                persistSidebarPreferences()
            }
        } else {
            sidebarFavorites = FileService.favorites().map { place in
                SidebarFavorite(
                    name: place.name,
                    url: place.url,
                    symbol: Self.favoriteSymbol(for: place),
                    groupName: "个人收藏"
                )
            }
            sidebarFavoriteGroups = ["个人收藏"]
            sidebarSectionOrder = Self.defaultSidebarSectionOrder(groups: sidebarFavoriteGroups)
        }
        attach(PaneModel(url: AppPreferences.shared.resolvedStartupURL()))
        undoCancellable = undoStack.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        dropStackCancellable = dropStack.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        presetCancellable = presetStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        localizationCancellable = AppLocalization.shared.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    private static func defaultSidebarSectionOrder(groups: [String]) -> [SidebarSection] {
        groups.map(SidebarSection.favoriteGroup) + [.recents, .locations, .network, .tags]
    }

    private static func completedSidebarOrder(
        _ stored: [SidebarSection],
        defaults: [SidebarSection]
    ) -> [SidebarSection] {
        guard !stored.isEmpty else { return defaults }
        var result = stored
        for section in defaults where !result.contains(section) {
            if case .favoriteGroup = section, let recentIndex = result.firstIndex(of: .recents) {
                result.insert(section, at: recentIndex)
            } else {
                result.append(section)
            }
        }
        return result
    }

    private static func favoriteSymbol(for place: Place) -> String {
        switch place.name {
        case "家目录": "finder:SidebarHomeFolder"
        case "桌面": "finder:SidebarDesktopFolder"
        case "文稿": "finder:SidebarDocumentsFolder"
        case "下载": "finder:SidebarDownloadsFolder"
        case "影片": "finder:SidebarMoviesFolder"
        case "应用程序": "finder:SidebarApplicationsFolder"
        case "iCloud 云盘": "finder:SidebariCloud"
        default: "folder"
        }
    }

    private func persistSidebarPreferences() {
        do {
            let preferences = SidebarPreferences(
                favorites: sidebarFavorites,
                groups: sidebarFavoriteGroups,
                sectionOrder: sidebarSectionOrder,
                defaultsVersion: Self.sidebarDefaultsVersion
            )
            let data = try JSONEncoder.sorted.encode(preferences)
            UserDefaults.standard.set(data, forKey: "xfinder.sidebar.preferences")
        } catch {
            show("无法保存侧栏收藏：" + error.localizedDescription)
        }
    }

    func addSidebarFavorite(_ url: URL, name: String? = nil, groupName: String = "个人收藏") {
        guard url.isFileURL else {
            show("侧栏收藏目前只支持本地文件夹")
            return
        }
        let normalized = url.standardizedFileURL
        guard !sidebarFavorites.contains(where: { $0.url.standardizedFileURL == normalized }) else {
            show("此位置已在侧栏收藏中")
            return
        }
        let group = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let favorite = SidebarFavorite(
            name: title.isEmpty ? FileService.displayName(for: normalized) : title,
            url: normalized,
            groupName: group.isEmpty ? "个人收藏" : group
        )
        sidebarFavorites.append(favorite)
        if !sidebarFavoriteGroups.contains(favorite.groupName) {
            addSidebarFavoriteGroup(favorite.groupName)
        } else {
            persistSidebarPreferences()
        }
        refreshSidebarFavoriteExistence()
    }

    func updateSidebarFavorite(_ favorite: SidebarFavorite) {
        guard let index = sidebarFavorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        let name = favorite.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = favorite.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !group.isEmpty, favorite.url.isFileURL else {
            show("名称、分组和本地路径不能为空")
            return
        }
        var updated = favorite
        updated.name = name
        updated.groupName = group
        updated.url = updated.url.standardizedFileURL
        sidebarFavorites[index] = updated
        if !sidebarFavoriteGroups.contains(group) {
            addSidebarFavoriteGroup(group)
        } else {
            persistSidebarPreferences()
        }
        refreshSidebarFavoriteExistence()
    }

    func removeSidebarFavorite(_ id: UUID) {
        sidebarFavorites.removeAll { $0.id == id }
        sidebarFavoriteExistence.removeValue(forKey: id)
        persistSidebarPreferences()
    }

    func sidebarFavoriteExists(_ favorite: SidebarFavorite) -> Bool {
        sidebarFavoriteExistence[favorite.id] ?? true
    }

    func refreshSidebarFavoriteExistence() {
        favoriteExistenceTask?.cancel()
        let snapshot = sidebarFavorites.map { ($0.id, $0.url.path) }
        favoriteExistenceTask = Task { [weak self] in
            let statuses = await Task.detached(priority: .utility) {
                var result: [UUID: Bool] = [:]
                result.reserveCapacity(snapshot.count)
                let fm = FileManager.default
                for (id, path) in snapshot {
                    if Task.isCancelled { return result }
                    result[id] = fm.fileExists(atPath: path)
                }
                return result
            }.value
            guard let self, !Task.isCancelled else { return }
            self.sidebarFavoriteExistence = statuses
        }
    }

    func addSidebarFavoriteGroup(_ name: String) {
        let group = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !group.isEmpty, !sidebarFavoriteGroups.contains(group) else {
            show("收藏夹组名称不能为空或重复")
            return
        }
        sidebarFavoriteGroups.append(group)
        insertFavoriteSection(.favoriteGroup(group))
        persistSidebarPreferences()
    }

    func renameSidebarFavoriteGroup(_ oldName: String, to newName: String) {
        let group = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard oldName != "个人收藏", oldName != "iCloud 云盘",
              !group.isEmpty, !sidebarFavoriteGroups.contains(group) else {
            show("无法重命名此收藏夹组")
            return
        }
        sidebarFavoriteGroups = sidebarFavoriteGroups.map { $0 == oldName ? group : $0 }
        sidebarSectionOrder = sidebarSectionOrder.map { section in
            guard case .favoriteGroup(let name) = section, name == oldName else { return section }
            return .favoriteGroup(group)
        }
        for index in sidebarFavorites.indices where sidebarFavorites[index].groupName == oldName {
            sidebarFavorites[index].groupName = group
        }
        persistSidebarPreferences()
    }

    func removeSidebarFavoriteGroup(_ group: String) {
        guard group != "个人收藏", group != "iCloud 云盘" else { return }
        for index in sidebarFavorites.indices where sidebarFavorites[index].groupName == group {
            sidebarFavorites[index].groupName = "个人收藏"
        }
        sidebarFavoriteGroups.removeAll { $0 == group }
        sidebarSectionOrder.removeAll { $0 == .favoriteGroup(group) }
        persistSidebarPreferences()
    }

    private func insertFavoriteSection(_ section: SidebarSection) {
        guard !sidebarSectionOrder.contains(section) else { return }
        if let recentIndex = sidebarSectionOrder.firstIndex(of: .recents) {
            sidebarSectionOrder.insert(section, at: recentIndex)
        } else {
            sidebarSectionOrder.append(section)
        }
    }

    func moveSidebarSection(_ section: SidebarSection, before target: SidebarSection?) {
        guard let sourceIndex = sidebarSectionOrder.firstIndex(of: section), section != target else { return }
        let moving = sidebarSectionOrder.remove(at: sourceIndex)
        let destination = target.flatMap { sidebarSectionOrder.firstIndex(of: $0) } ?? sidebarSectionOrder.endIndex
        sidebarSectionOrder.insert(moving, at: destination)
        persistSidebarPreferences()
    }

    func moveSidebarFavorite(
        _ url: URL,
        toGroup group: String,
        before favoriteID: UUID? = nil,
        after afterFavoriteID: UUID? = nil
    ) {
        let normalized = url.standardizedFileURL
        guard let source = sidebarFavorites.first(where: { $0.url.standardizedFileURL == normalized }) else {
            addSidebarFavorite(normalized, groupName: group)
            if let added = sidebarFavorites.first(where: { $0.url.standardizedFileURL == normalized }) {
                moveSidebarFavorite(added.id, toGroup: group, before: favoriteID, after: afterFavoriteID)
            }
            return
        }
        moveSidebarFavorite(source.id, toGroup: group, before: favoriteID, after: afterFavoriteID)
    }

    func moveSidebarFavorite(
        _ id: UUID,
        toGroup group: String,
        before favoriteID: UUID? = nil,
        after afterFavoriteID: UUID? = nil
    ) {
        guard let sourceIndex = sidebarFavorites.firstIndex(where: { $0.id == id }) else { return }
        if id == favoriteID || id == afterFavoriteID { return }
        var favorite = sidebarFavorites.remove(at: sourceIndex)
        favorite.groupName = group
        let insertion: Int
        if let favoriteID, let targetIndex = sidebarFavorites.firstIndex(where: { $0.id == favoriteID }) {
            insertion = targetIndex
        } else if let afterFavoriteID,
                  let targetIndex = sidebarFavorites.firstIndex(where: { $0.id == afterFavoriteID }) {
            insertion = targetIndex + 1
        } else {
            insertion = sidebarFavorites.lastIndex(where: { $0.groupName == group }).map { $0 + 1 }
                ?? sidebarFavorites.endIndex
        }
        sidebarFavorites.insert(favorite, at: insertion)
        persistSidebarPreferences()
    }

    func moveSidebarFavorites(in group: String, from offsets: IndexSet, to destination: Int) {
        let groupFavorites = sidebarFavorites.filter { $0.groupName == group }
        guard !offsets.isEmpty,
              offsets.allSatisfy(groupFavorites.indices.contains),
              (0...groupFavorites.count).contains(destination) else { return }

        var reordered = groupFavorites
        let moving = offsets.map { groupFavorites[$0] }
        for offset in offsets.sorted(by: >) {
            reordered.remove(at: offset)
        }
        let insertion = destination - offsets.filter { $0 < destination }.count
        reordered.insert(contentsOf: moving, at: insertion)
        guard reordered != groupFavorites else { return }

        let groupIndexes = sidebarFavorites.indices.filter { sidebarFavorites[$0].groupName == group }
        for (index, favorite) in zip(groupIndexes, reordered) {
            sidebarFavorites[index] = favorite
        }
        persistSidebarPreferences()
    }

    func openAllTags(in targetPane: PaneModel? = nil) {
        tagSearchTask?.cancel()
        let pane = targetPane ?? current
        pane.clearSearch()
        if !pane.filter.isEmpty {
            pane.filter = ""
        }
        pane.showingAllTags = true
        objectWillChange.send()
        refreshPlaces()
    }

    func openTag(_ tag: TagGroup, in targetPane: PaneModel? = nil, fromAllTags: Bool = false) {
        tagSearchTask?.cancel()
        tagSearchID = UUID()
        let requestID = tagSearchID
        let pane = targetPane ?? current
        // Avoid calling clearSearch() (which sets searchHits = nil and forces a full folder re-sort
        // and NSOutlineView column teardown/rebuild) when switching directly between tags.
        pane.cancelPendingSearchOnly()
        if !pane.filter.isEmpty {
            pane.filter = ""
        }
        pane.showingAllTags = false
        pane.openedTagFromAllTags = fromAllTags
        pane.activeTag = tag
        pane.tagLoading = true
        objectWillChange.send()
        let origin = pane.url
        let task = Task.detached(priority: .userInitiated) {
            await FileService.taggedItems(tag, extraRoots: [origin])
        }
        tagSearchTask = task
        Task { [weak self] in
            let result = await task.value
            guard let self, !task.isCancelled, self.tagSearchID == requestID,
                  pane.url == origin, pane.activeTag?.id == tag.id else { return }
            pane.tagLoading = false
            pane.searchHits = result.entries
            pane.selection = []
            var notices = [result.notice].compactMap { $0 }
            if result.truncated {
                notices.append(L(
                    "常用位置标签补充扫描已达到每个位置 2,000 项的上限",
                    "Fallback tag scan reached the 2,000-item limit per common folder"
                ))
            }
            if !notices.isEmpty {
                self.show(notices.joined(separator: "；"))
            }
            self.tagSearchTask = nil
        }
    }

    func deleteFinderTag(_ tag: TagGroup) {
        Task {
            do {
                let count = try await FileService.deleteTag(tag)
                notifyDirectories(panes.map(\.url))
                reloadAll()
                if count == 0 {
                    show(L("没有本地文件带有「\(tag.name)」标签", "No local files carry the \"\(tag.name)\" tag"))
                } else {
                    show(L("已从 \(count) 个本地文件中移除「\(tag.name)」标签", "Removed \"\(tag.name)\" from \(count) local file(s)"))
                }
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func openSidebarFavorite(_ favorite: SidebarFavorite, inOther: Bool = false) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: favorite.url.path, isDirectory: &isDirectory) else {
            show("收藏位置不存在，请编辑收藏并修复路径")
            return
        }
        if isDirectory.boolValue {
            openPlace(favorite.url, inOther: inOther)
        } else if inOther {
            openPlace(favorite.url.deletingLastPathComponent(), inOther: true)
            current.selection = [favorite.url]
        } else if !NSWorkspace.shared.open(favorite.url) {
            show("无法打开 " + favorite.name)
        }
    }

    func openSidebarLocation(_ location: SidebarLocation, inOther: Bool = false) {
        if let applicationName = location.finderApplicationName {
            let applicationURL = URL(
                fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications"
            ).appendingPathComponent(applicationName)
            guard FileManager.default.fileExists(atPath: applicationURL.path) else {
                show("系统中找不到 \(location.title)")
                return
            }
            guard NSWorkspace.shared.open(applicationURL) else {
                show("无法打开 \(location.title)")
                return
            }
            return
        }
        guard let url = location.url else {
            show("此侧栏位置没有可打开的路径")
            return
        }
        openPlace(url, inOther: inOther)
    }

    func start(restoring data: Data?) {
        guard !initialized else { return }
        initialized = true
        let firstWindow = !Self.didOpenFirstWindow || XFinderAppDelegate.consumePendingReopenRestore()
        Self.didOpenFirstWindow = true
        let shouldRestore = data != nil || (firstWindow && AppPreferences.shared.startupLocation == .restoreLast)
        let restored = shouldRestore ? (data ?? UserDefaults.standard.data(forKey: "xfinder.workspace")) : nil
        if let restored, let saved = try? JSONDecoder().decode(SavedWorkspace.self, from: restored),
           !saved.panes.isEmpty {
            applyWorkspaceState(saved)
        } else {
            showDropStack = !dropStack.items.isEmpty
        }
        refreshPlaces()
        panes.forEach { $0.reload() }
        save()
    }

    private func applyWorkspaceState(_ saved: SavedWorkspace) {
        panes = []
        for item in saved.panes.prefix(max(1, saved.paneCount)) {
            let pane = PaneModel(url: URL(fileURLWithPath: item.path))
            pane.showHidden = item.showHidden
            pane.view = item.view
            pane.iconSize = item.iconSize ?? (item.view == "icon" ? max(20, saved.iconSize) : saved.iconSize)
            pane.compactRows = item.compactRows ?? false
            pane.calculateFolderSizes = item.calculateFolderSizes ?? false
            pane.dateColumnWidth = item.dateColumnWidth ?? pane.dateColumnWidth
            pane.sizeColumnWidth = item.sizeColumnWidth ?? pane.sizeColumnWidth
            if let cols = item.visibleColumns, !cols.isEmpty {
                pane.visibleColumns = Set(cols)
            }
            if let tabPaths = item.tabPaths, !tabPaths.isEmpty {
                pane.restoreTabs(paths: tabPaths, activeIndex: item.activeTabIndex ?? 0)
            }
            attach(pane)
        }
        active = min(max(0, saved.active), paneCount - 1)
        showSidebar = saved.showSidebar
        showPathBar = saved.showPathBar
        showStatus = saved.showStatus
        showToolbar = saved.showToolbar ?? true
        showInspector = saved.showInspector ?? false
        rightPanelModule = saved.rightPanelModule ?? .inspector
        showDropStack = (saved.showDropStack == true) || !dropStack.items.isEmpty
        showBottomDrawer = saved.showBottomDrawer ?? false
        bottomDrawerModule = saved.bottomDrawerModule ?? AppPreferences.shared.defaultBottomDrawerModule
        splitOrientation = saved.splitOrientation ?? .vertical
    }

    func toggleSplitOrientation() {
        guard paneCount >= 2 else { show("请先添加第二个目录栏"); return }
        splitOrientation = splitOrientation == .vertical ? .horizontal : .vertical
        save()
        show(L("已切换为\(splitOrientation.title)", "Switched to \(splitOrientation.title)"))
    }

    func saveWorkspacePreset(named name: String) {
        guard let preset = presetStore.save(name: name, workspace: snapshotWorkspace()) else { return }
        show(L("已保存工作区预设：\(preset.name)", "Saved workspace preset: \(preset.name)"))
        ActivityLogStore.shared.log(category: .general, title: "保存工作区预设：" + preset.name)
    }

    func applyWorkspacePreset(_ preset: WorkspacePreset) {
        panes.forEach { $0.onLocationChange = nil; $0.onLayoutChange = nil; $0.onNavigateDelta = nil }
        syncBrowsing = false
        applyWorkspaceState(preset.workspace)
        if panes.isEmpty { attach(PaneModel(url: FileService.home)); active = 0 }
        panes.forEach { $0.reload() }
        save()
        show(L("已应用工作区：\(preset.name)", "Applied workspace: \(preset.name)"))
        ActivityLogStore.shared.log(category: .general, title: "应用工作区预设：" + preset.name)
    }

    func deleteWorkspacePreset(_ preset: WorkspacePreset) {
        presetStore.delete(id: preset.id)
    }

    func analyzeDiskUsage(at url: URL? = nil) {
        diskUsageRequest = DiskUsageRequest(root: url ?? current.url)
    }

    func findDuplicates(at url: URL? = nil) {
        duplicateRequest = DuplicateScanRequest(root: url ?? current.url)
    }

    func browseArchive(_ url: URL) {
        archiveBrowseRequest = ArchiveBrowseRequest(url: url)
    }

    private func attach(_ pane: PaneModel) {
        pane.onLocationChange = { [weak self] in
            self?.objectWillChange.send()
            self?.save()
        }
        pane.onLayoutChange = { [weak self] in
            self?.scheduleSave()
        }
        pane.onNavigateDelta = { [weak self, weak pane] from, to in
            guard let self, let pane else { return }
            self.handleSyncNavigation(fromPane: pane, from: from, to: to)
        }
        panes.append(pane)
    }

    static func syncedTargetURL(partnerCurrent: URL, from oldURL: URL, to newURL: URL) -> URL? {
        let oldStd = oldURL.standardizedFileURL
        let newStd = newURL.standardizedFileURL
        let partnerStd = partnerCurrent.standardizedFileURL
        let oldPath = oldStd.path
        let newPath = newStd.path
        guard oldPath != newPath else { return nil }

        // 1. Drill-down: newURL is a descendant of oldURL
        let oldPrefix = oldPath == "/" ? "/" : oldPath + "/"
        if newPath.hasPrefix(oldPrefix) {
            let relative = String(newPath.dropFirst(oldPrefix.count))
            guard !relative.isEmpty else { return nil }
            return partnerStd.appendingPathComponent(relative).standardizedFileURL
        }

        // 2. Go up: oldURL is a descendant of newURL
        let newPrefix = newPath == "/" ? "/" : newPath + "/"
        if oldPath.hasPrefix(newPrefix) {
            let relative = String(oldPath.dropFirst(newPrefix.count))
            let levels = relative.split(separator: "/").count
            guard levels > 0 else { return nil }
            var cursor = partnerStd
            for _ in 0..<levels {
                let parent = cursor.deletingLastPathComponent().standardizedFileURL
                if parent.path == cursor.path { break }
                cursor = parent
            }
            return cursor
        }

        // 3. Sibling move: same parent directory
        if oldStd.deletingLastPathComponent().path == newStd.deletingLastPathComponent().path {
            return partnerStd.deletingLastPathComponent()
                .appendingPathComponent(newStd.lastPathComponent)
                .standardizedFileURL
        }

        return nil
    }

    func toggleSyncBrowsing() {
        guard paneCount >= 2 else {
            syncBrowsing = false
            show("请先添加第二个目录栏")
            return
        }
        syncBrowsing.toggle()
        show(syncBrowsing ? "已开启同步浏览" : "已关闭同步浏览")
        ActivityLogStore.shared.log(
            category: .sync,
            title: syncBrowsing ? "开启同步浏览" : "关闭同步浏览"
        )
    }

    func cloneCurrentPane() {
        addPane(at: current.url)
    }

    func addToDropStack(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        dropStack.add(urls)
        showDropStack = true
        save()
        show(L("已加入暂存篮（\(urls.count) 项）", "Added \(urls.count) item(s) to Drop Stack"))
    }

    func handleSyncNavigation(fromPane sourcePane: PaneModel, from oldURL: URL, to newURL: URL) {
        guard syncBrowsing, !isSyncingNavigation, paneCount >= 2,
              let sourceIndex = panes.firstIndex(where: { $0.id == sourcePane.id }) else { return }
        let partnerIndex: Int?
        if sourceIndex == active {
            partnerIndex = otherIndex()
        } else {
            partnerIndex = active
        }
        guard let partnerIndex, partnerIndex != sourceIndex, panes.indices.contains(partnerIndex) else { return }
        let partner = panes[partnerIndex]
        guard let candidate = Self.syncedTargetURL(partnerCurrent: partner.url, from: oldURL, to: newURL),
              candidate.path != partner.url.standardizedFileURL.path else { return }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue else {
            show("另一栏不存在对应目录：\(candidate.lastPathComponent)")
            return
        }

        isSyncingNavigation = true
        defer { isSyncingNavigation = false }
        partner.navigate(candidate)
    }

    var visiblePanes: [PaneModel] { panes }
    var current: PaneModel { panes[active] }

    func otherIndex() -> Int? {
        guard paneCount >= 2 else { return nil }
        if let lastOther, let index = panes.firstIndex(where: { $0.id == lastOther }), index != active {
            return index
        }
        return active == paneCount - 1 ? active - 1 : active + 1
    }

    func focus(_ index: Int) {
        guard panes.indices.contains(index), active != index else { return }
        lastOther = current.id
        active = index
        save()
    }

    func focus(_ pane: PaneModel) {
        if let index = panes.firstIndex(where: { $0.id == pane.id }) { focus(index) }
    }

    func colliding(_ index: Int) -> Bool {
        guard panes.indices.contains(index) else { return false }
        let leaf = panes[index].leafName
        return visiblePanes.enumerated().contains { $0.offset != index && $0.element.leafName == leaf }
    }

    func openPlace(_ url: URL, inOther: Bool = false) {
        if inOther && paneCount == 1 { addPane(at: url); return }
        let index = inOther ? (otherIndex() ?? active) : active
        panes[index].navigate(url)
        focus(index)
        save()
    }

    func openInNewTab(_ url: URL, in pane: PaneModel? = nil) {
        let target = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory) else {
            show("找不到 " + target.lastPathComponent)
            return
        }
        let destination = pane ?? current
        focus(destination)
        if isDirectory.boolValue {
            destination.addTab(at: target, select: true)
        } else {
            destination.addTab(at: target.deletingLastPathComponent(), select: true)
            destination.selection = [target]
        }
    }

    func go(raw: String, pane: PaneModel) {
        let base = pane.url
        Task {
            do {
                let location = try await Task.detached(priority: .userInitiated) {
                    try FileService.resolveInput(raw, base: base)
                }.value
                guard pane.url == base, pane.editingPath, pane.editText == raw else { return }
                pane.navigate(location.directory)
                if let selected = location.selected { pane.selection = [selected] }
            } catch {
                guard pane.url == base, pane.editingPath, pane.editText == raw else { return }
                show(error.localizedDescription)
            }
        }
    }

    func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy = .ask) {
        guard !sources.isEmpty else { show("先选择文件"); return }
        if op == .move {
            let actionable = sources.filter {
                !FileService.sameDirectory($0.deletingLastPathComponent(), dest)
                    && !FileService.sameDirectory($0, dest)
            }
            guard !actionable.isEmpty else { return }
        }
        guard transferLabel == nil else { show("此窗口已有传输任务"); return }
        let label = op == .move ? "移动" : "复制"
        let token = TransferCancelToken()
        transferCancelToken = token
        transferProgress = TransferProgress(completed: 0, total: sources.count, currentName: sources[0].lastPathComponent)
        transferLabel = "\(label) \(sources.count) 项到 \(dest.path)"
        let logID = ActivityLogStore.shared.log(
            category: .transfer,
            title: "\(label) \(sources.count) 项",
            detail: "目标：\(dest.path)",
            status: .running
        )
        transferTask = Task { [weak self] in
            defer {
                self?.transferLabel = nil
                self?.transferProgress = nil
                self?.transferCancelToken = nil
                self?.transferTask = nil
            }
            guard let self else { return }
            do {
                let didTransfer = try await FileService.transferInBackground(
                    op: op,
                    sources: sources,
                    dest: dest,
                    policy: policy,
                    cancelToken: token,
                    onProgress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self, self.transferCancelToken === token else { return }
                            self.transferProgress = progress
                            if !progress.currentName.isEmpty {
                                self.transferLabel = "\(label) \(progress.completed + 1)/\(progress.total) · \(progress.currentName)"
                            }
                        }
                    }
                )
                guard didTransfer else {
                    if op == .move && sources.allSatisfy({
                        FileService.sameDirectory($0.deletingLastPathComponent(), dest)
                            || FileService.sameDirectory($0, dest)
                    }) {
                        return
                    }
                    let message: String
                    if policy == .skip {
                        message = "已跳过所有同名项目"
                    } else {
                        message = "没有需要\(label)的项目"
                    }
                    ActivityLogStore.shared.update(id: logID, status: .success, detail: message)
                    show(message)
                    return
                }
                if op == .move, let owner = Self.cutOwner, owner.cut == sources { owner.cancelCut() }
                if op == .move, policy == .ask {
                    let pairs = sources
                        .filter { !FileService.sameDirectory($0.deletingLastPathComponent(), dest) }
                        .map { (from: $0, to: dest.appendingPathComponent($0.lastPathComponent).standardizedFileURL) }
                    if !pairs.isEmpty {
                        undoStack.record(.move(pairs), label: "移动")
                    }
                }
                ActivityLogStore.shared.update(id: logID, status: .success, detail: "目标：\(dest.path)")
                show("已\(label)")
            } catch FileError.conflict(let items) {
                ActivityLogStore.shared.update(id: logID, status: .cancelled, detail: "等待冲突确认（\(items.count) 项）")
                conflict = ConflictRequest(op: op, sources: sources, dest: dest, items: items)
                return
            } catch FileError.cancelled {
                ActivityLogStore.shared.update(id: logID, status: .cancelled, detail: "用户取消")
                show("已取消\(label)")
            } catch {
                ActivityLogStore.shared.update(id: logID, status: .failed, detail: error.localizedDescription)
                show(error.localizedDescription)
            }
            let folders = [dest] + sources.map { $0.deletingLastPathComponent() }
            notifyDirectories(folders)
            if op == .move {
                dropStack.pruneMissing()
            }
        }
    }

    func cancelTransfer() {
        transferCancelToken?.cancel()
        transferTask?.cancel()
    }

    func sendToOther(_ op: TransferOp) {
        guard current.renaming == nil else { return }
        let sources = current.selectedEntries.map(\.url)
        guard !sources.isEmpty else { show("先选择文件"); return }
        guard let other = otherIndex() else { show("请先添加一个目录栏"); return }
        if paneCount == 2 {
            transfer(op: op, sources: sources, dest: panes[other].url)
        } else {
            transferTarget = TransferTarget(op: op, sources: sources, defaultPane: panes[other].id)
        }
    }

    func notifyDirectories(_ folders: [URL]) {
        NotificationCenter.default.post(name: .xfinderFilesChanged, object: nil, userInfo: ["folders": folders])
    }

    func reloadAffected(_ folders: [URL]) {
        let paths = Set(folders.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        for pane in panes {
            if let tag = pane.activeTag {
                openTag(tag, in: pane)
            } else if paths.contains(pane.url.resolvingSymlinksInPath().standardizedFileURL.path) {
                pane.reload(showSpinner: false)
                if pane.searchHits != nil && !pane.filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pane.search()
                }
            }
        }
    }

    func cutSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        Self.cutOwner?.cancelCut()
        NSPasteboard.general.clearContents()
        clipboardChange = NSPasteboard.general.changeCount
        cut = urls
        Self.cutOwner = self
        show(L("待移动 \(urls.count) 项", "Ready to move \(urls.count) item(s)"))
    }

    func copySelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls.map { $0 as NSURL })
        show(L("已拷贝 \(urls.count) 项", "Copied \(urls.count) item(s)"))
    }

    func cancelCut() {
        if let owner = Self.cutOwner {
            owner.cut = []
            Self.cutOwner = nil
        }
    }

    var hasClipboardFiles: Bool {
        if let owner = Self.cutOwner, owner.clipboardChange == NSPasteboard.general.changeCount, !owner.cut.isEmpty {
            return true
        }
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
        return !urls.isEmpty
    }

    var hasClipboardPasteableContent: Bool {
        if hasClipboardFiles { return true }
        let pb = NSPasteboard.general
        if pb.canReadObject(forClasses: [NSImage.self], options: nil) { return true }
        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    /// Resolves the destination folder for paste / paste-move.
    /// In List View, pasting while a subfolder is selected (or while an item inside an expanded
    /// subfolder is selected) targets that subfolder rather than the pane's top-level directory.
    func pasteDestination(in pane: PaneModel, sources: [URL] = []) -> URL {
        guard pane.view == "list" else { return pane.url }
        let selected = pane.selectedEntries
        if selected.count == 1, let entry = selected.first {
            if entry.isDirectory && !entry.isPackage {
                let target = (entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url).standardizedFileURL
                let targetPath = target.path
                let conflictsWithSource = sources.contains { src in
                    let srcPath = src.standardizedFileURL.path
                    return srcPath == targetPath || targetPath.hasPrefix(srcPath + "/")
                }
                return conflictsWithSource ? target.deletingLastPathComponent().standardizedFileURL : target
            }
            let parent = entry.url.deletingLastPathComponent().standardizedFileURL
            if parent != pane.url.standardizedFileURL {
                return parent
            }
        } else if selected.count > 1 {
            let parents = Set(selected.map { $0.url.deletingLastPathComponent().standardizedFileURL })
            if parents.count == 1, let commonParent = parents.first, commonParent != pane.url.standardizedFileURL {
                return commonParent
            }
        }
        return pane.url
    }

    func paste() {
        if let owner = Self.cutOwner {
            if owner.clipboardChange == NSPasteboard.general.changeCount {
                let dest = pasteDestination(in: current, sources: owner.cut)
                transfer(op: .move, sources: owner.cut, dest: dest)
                return
            }
            cancelCut()
        }
        let pb = NSPasteboard.general
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
        if !urls.isEmpty {
            let dest = pasteDestination(in: current, sources: urls)
            transfer(op: .copy, sources: urls, dest: dest)
            return
        }

        let dest = pasteDestination(in: current)

        // Magic paste: save clipboard image as PNG or clipboard text as .json/.md/.txt
        if let pngData = pb.data(forType: .png)
            ?? (NSImage(pasteboard: pb).flatMap { image -> Data? in
                guard let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff) else { return nil }
                return rep.representation(using: .png, properties: [:])
            }) {
            do {
                let created = try FileService.createFileFromClipboardPNG(pngData, in: dest)
                undoStack.record(.create([created]), label: "粘贴图片")
                notifyDirectories([dest])
                current.selection = [created]
                show(L("已粘贴剪贴板图片：\(created.lastPathComponent)", "Pasted image: \(created.lastPathComponent)"))
            } catch {
                show(error.localizedDescription)
            }
            return
        }

        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                let created = try FileService.createFileFromClipboardText(text, in: dest)
                undoStack.record(.create([created]), label: "粘贴文本")
                notifyDirectories([dest])
                current.selection = [created]
                show(L("已粘贴剪贴板文本：\(created.lastPathComponent)", "Pasted text: \(created.lastPathComponent)"))
            } catch {
                show(error.localizedDescription)
            }
            return
        }

        show("剪贴板里没有文件")
    }

    /// Finder-style Option-Command-V: move files currently on the clipboard into the active directory.
    func pasteMove(sources overrideURLs: [URL]? = nil) {
        if let overrideURLs {
            guard !overrideURLs.isEmpty else { show("剪贴板里没有文件"); return }
            let dest = pasteDestination(in: current, sources: overrideURLs)
            transfer(op: .move, sources: overrideURLs, dest: dest)
            return
        }
        if let owner = Self.cutOwner {
            if owner.clipboardChange == NSPasteboard.general.changeCount, !owner.cut.isEmpty {
                let dest = pasteDestination(in: current, sources: owner.cut)
                transfer(op: .move, sources: owner.cut, dest: dest)
                return
            }
            cancelCut()
        }
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
        guard !urls.isEmpty else { show("剪贴板里没有文件"); return }
        let dest = pasteDestination(in: current, sources: urls)
        transfer(op: .move, sources: urls, dest: dest)
    }

    func copyPaths(asURL: Bool = false) {
        let urls = current.selectedEntries.map(\.url)
        copyPaths(urls.isEmpty ? [current.url] : urls, asURL: asURL)
    }

    func copyPaths(_ urls: [URL], asURL: Bool = false) {
        let text = urls.map { asURL ? $0.absoluteString : $0.path }.joined(separator: "\n")
        cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        show("已复制路径")
    }

    func preview(_ urls: [URL]) {
        guard let first = urls.first else { return }
        previewURLs = urls
        previewItem = first
    }

    func editPath(in pane: PaneModel? = nil) {
        let pane = pane ?? current
        focus(pane)
        pane.editText = pane.url.path
        pane.editingPath = true
    }

    func followTarget() {
        guard let target = current.selectedEntries.first?.targetPath else { return }
        let url = URL(fileURLWithPath: target).standardizedFileURL
        current.navigate(url.deletingLastPathComponent())
        current.selection = [url]
    }

    func create(folder: Bool) {
        do {
            let url = try folder ? FileService.createFolder(in: current.url) : FileService.createFile(in: current.url)
            undoStack.record(.create([url.standardizedFileURL]), label: folder ? "新建文件夹" : "新建文件")
            notifyDirectories([url.deletingLastPathComponent()])
            current.selection = [url]
            current.renaming = url
            current.renameText = url.lastPathComponent
        } catch {
            show(error.localizedDescription)
        }
    }

    func createFromTemplate(_ template: FileService.FileTemplate) {
        do {
            let url = try FileService.createFile(in: current.url, template: template)
            undoStack.record(.create([url.standardizedFileURL]), label: "新建\(template.title)")
            notifyDirectories([url.deletingLastPathComponent()])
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
            if dest.standardizedFileURL.path != url.standardizedFileURL.path {
                undoStack.record(.rename([(from: url.standardizedFileURL, to: dest.standardizedFileURL)]), label: "重命名")
                ActivityLogStore.shared.log(
                    category: .rename,
                    title: "重命名 \(url.lastPathComponent)",
                    detail: "→ \(dest.lastPathComponent)"
                )
            }
            notifyDirectories([dest.deletingLastPathComponent()])
            current.selection = [dest]
        } catch {
            ActivityLogStore.shared.log(
                category: .rename,
                title: "重命名失败：\(url.lastPathComponent)",
                detail: error.localizedDescription,
                status: .failed
            )
            show(error.localizedDescription)
        }
    }

    /// Commits the active inline rename and immediately moves the rename editor to the next/previous item (Tab / Shift+Tab).
    func commitRenameAndAdvance(by delta: Int) {
        guard let currentURL = current.renaming else { return }
        let visibleBefore = current.visible
        let currentIndex = visibleBefore.firstIndex(where: { $0.url == currentURL })
        commitRename()
        guard let currentIndex else { return }
        let nextIndex = currentIndex + delta
        guard visibleBefore.indices.contains(nextIndex) else { return }
        let nextEntry = visibleBefore[nextIndex]
        current.selection = [nextEntry.url]
        current.renameText = nextEntry.name
        current.renaming = nextEntry.url
        current.scrollTarget = nextEntry.url
    }

    func startBatchRename() {
        let entries = current.selectedEntries
        guard entries.count >= 2 else {
            show("请选择 2 个或更多项目进行批量重命名")
            return
        }
        batchRename = BatchRenameRequest(entries: entries)
    }

    func applyBatchRename(_ pairs: [(from: URL, to: URL)]) {
        guard !pairs.isEmpty else { return }
        let pane = current
        Task {
            do {
                let applied = try await Task.detached(priority: .userInitiated) {
                    try FileService.applyBatchRename(pairs)
                }.value
                guard !applied.isEmpty else { return }
                undoStack.record(.rename(applied), label: "批量重命名")
                ActivityLogStore.shared.log(
                    category: .rename,
                    title: "批量重命名 \(applied.count) 项",
                    detail: pane.url.path
                )
                let folders = applied.flatMap { [$0.from.deletingLastPathComponent(), $0.to.deletingLastPathComponent()] }
                notifyDirectories(folders)
                pane.selection = Set(applied.map(\.to))
                show(L("已重命名 \(applied.count) 项", "Renamed \(applied.count) item(s)"))
            } catch {
                ActivityLogStore.shared.log(
                    category: .rename,
                    title: "批量重命名失败",
                    detail: error.localizedDescription,
                    status: .failed
                )
                show(error.localizedDescription)
            }
        }
    }

    func trashSelection() {
        guard current.renaming == nil else { return }
        trashURLs(current.selectedEntries.map(\.url))
    }

    func trashURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let result = FileService.trash(urls)
        if !result.trashed.isEmpty {
            FinderSound.play(.moveToTrash)
            let pairs = result.trashed.compactMap { original -> (original: URL, trashed: URL)? in
                guard let trashedURL = result.trashedDestinations[original] else { return nil }
                trashedOriginals[trashedURL] = original
                return (original: original, trashed: trashedURL)
            }
            if !pairs.isEmpty {
                undoStack.record(.trash(pairs), label: "移到废纸篓")
            }
            ActivityLogStore.shared.log(
                category: .delete,
                title: "移到废纸篓 \(result.trashed.count) 项",
                detail: result.trashed.map(\.lastPathComponent).joined(separator: ", ")
            )
            current.selection.subtract(result.trashed)
            let folders = result.trashed.map { $0.deletingLastPathComponent() } + Array(result.trashedDestinations.values.map { $0.deletingLastPathComponent() })
            notifyDirectories(folders)
            dropStack.pruneMissing()
        }
        if !result.failed.isEmpty {
            let message: String
            if result.trashed.isEmpty {
                message = result.failed.count == 1
                    ? result.failed[0].error.localizedDescription
                    : "移到废纸篓失败（\(result.failed.count) 项）：\(result.failed[0].error.localizedDescription)"
            } else {
                message = "已移到废纸篓 \(result.trashed.count) 项，\(result.failed.count) 项失败"
            }
            ActivityLogStore.shared.log(
                category: .delete,
                title: "移到废纸篓失败（\(result.failed.count) 项）",
                detail: result.failed[0].error.localizedDescription,
                status: .failed
            )
            show(message)
        }
    }

    func undoLastAction() {
        guard undoStack.canUndo else { return }
        Task {
            do {
                let result = try await undoStack.undo()
                ActivityLogStore.shared.log(category: .undo, title: "撤销\(result.label)")
                notifyDirectories(result.affectedFolders)
                show(L("已撤销\(result.label)", "Undid \(L(result.label))"))
            } catch {
                ActivityLogStore.shared.log(category: .undo, title: "撤销失败", detail: error.localizedDescription, status: .failed)
                show(L("无法撤销：", "Cannot undo: ") + error.localizedDescription)
            }
        }
    }

    func redoLastAction() {
        guard undoStack.canRedo else { return }
        Task {
            do {
                let result = try await undoStack.redo()
                ActivityLogStore.shared.log(category: .undo, title: "重做\(result.label)")
                notifyDirectories(result.affectedFolders)
                show(L("已重做\(result.label)", "Redid \(L(result.label))"))
            } catch {
                ActivityLogStore.shared.log(category: .undo, title: "重做失败", detail: error.localizedDescription, status: .failed)
                show(L("无法重做：", "Cannot redo: ") + error.localizedDescription)
            }
        }
    }

    func putBackFromTrash(_ urls: [URL]) {
        let pairs = urls.compactMap { trashed -> (from: URL, to: URL)? in
            guard let original = trashedOriginals[trashed.standardizedFileURL] else { return nil }
            return (from: trashed.standardizedFileURL, to: original.standardizedFileURL)
        }
        guard !pairs.isEmpty else {
            show("未记录所选项目的原始位置")
            return
        }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let fm = FileManager.default
                    for pair in pairs {
                        if fm.fileExists(atPath: pair.to.path) {
                            throw FileError.failed("原位置已有同名项目：\(pair.to.lastPathComponent)")
                        }
                        try fm.moveItem(at: pair.from, to: pair.to)
                    }
                }.value
                for pair in pairs {
                    trashedOriginals.removeValue(forKey: pair.from)
                }
                let folders = pairs.flatMap { [$0.from.deletingLastPathComponent(), $0.to.deletingLastPathComponent()] }
                notifyDirectories(folders)
                show(L("已放回原处 \(pairs.count) 项", "Put back \(pairs.count) item(s)"))
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func emptyTrash() {
        let trashURL = FileService.home.appendingPathComponent(".Trash")
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    let fm = FileManager.default
                    let items = try fm.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil)
                    for item in items {
                        try fm.removeItem(at: item)
                    }
                }.value
                trashedOriginals.removeAll()
                FinderSound.play(.emptyTrash)
                notifyDirectories([trashURL])
                show("已清倒废纸篓")
            } catch {
                show(L("清倒废纸篓失败：", "Failed to empty Trash: ") + error.localizedDescription)
            }
        }
    }

    func searchCurrent() {
        let q = current.filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { show("先在筛选框输入名字"); return }
        current.search()
    }

    func reveal(_ url: URL) {
        current.navigate(url.deletingLastPathComponent())
        current.selection = [url]
    }

    func reloadAll() {
        panes.forEach { $0.reload() }
        refreshPlaces()
    }

    func refreshPlaces() {
        refreshSidebarFavoriteExistence()
        guard placesTask == nil else { return }
        placesTask = Task { [weak self] in
            let locationsTask = Task.detached(priority: .utility) {
                (FileService.favorites(), FileService.volumes(), FileService.recents())
            }
            let tagsTask = Task { await FileService.tagGroups() }

            let (favorites, volumes, recents) = await locationsTask.value
            guard let self else { return }
            self.favorites = favorites
            self.volumes = volumes
            self.recents = recents
            let tagResult = await tagsTask.value
            self.tagGroups = tagResult.groups
            self.allTagGroups = tagResult.allGroups
            if let notice = tagResult.notice {
                self.show(notice)
            }
            self.placesTask = nil
        }
    }

    func addPane(at url: URL? = nil) {
        let pane = PaneModel(url: url ?? current.url)
        pane.view = current.view
        pane.iconSize = current.iconSize
        pane.compactRows = current.compactRows
        pane.showHidden = current.showHidden
        attach(pane)
        focus(paneCount - 1)
        pane.reload()
    }

    func closePane() {
        guard paneCount > 1 else { return }
        let previous = active
        active = min(previous, paneCount - 2)
        panes.remove(at: previous)
        if paneCount <= 1 {
            syncBrowsing = false
        }
        save()
    }

    func swap() {
        guard let other = otherIndex() else { return }
        let previous = active
        panes.swapAt(previous, other)
        active = other
        lastOther = panes[previous].id
        save()
    }

    func syncOther() {
        guard let other = otherIndex() else { return }
        panes[other].navigate(current.url)
    }

    func editTags(for explicitURLs: [URL]? = nil) {
        let urls = explicitURLs ?? current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        Task {
            let tags = await Task.detached(priority: .utility) {
                let first = urls[0]
                let fallback = (try? first.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                return FileService.tagResourceNames(for: first, fallback: fallback)
            }.value
            self.tagEdit = TagEdit(urls: urls, tags: urls.count == 1 ? tags : [])
        }
    }

    func compareOther() {
        guard let other = otherIndex() else { return }
        let left = panes[min(active, other)]
        let right = panes[max(active, other)]
        comparison = ComparisonRequest(left: left.url, right: right.url, includeHidden: left.showHidden || right.showHidden)
    }

    func show(_ text: String) {
        let localized = L(text)
        toast = localized
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == localized { toast = nil }
        }
    }

    func scheduleSave() {
        guard initialized else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.saveDebounceNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.save()
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        guard initialized else { return }
        let data = snapshotWorkspace()
        guard let encoded = try? JSONEncoder.sorted.encode(data), encoded != layoutData else { return }
        layoutData = encoded
    }

    func snapshotWorkspace() -> SavedWorkspace {
        SavedWorkspace(
            panes: panes.map {
                SavedPane(
                    path: $0.url.path,
                    showHidden: $0.showHidden,
                    view: $0.view,
                    iconSize: $0.iconSize,
                    compactRows: $0.compactRows,
                    dateColumnWidth: $0.dateColumnWidth,
                    sizeColumnWidth: $0.sizeColumnWidth,
                    visibleColumns: Array($0.visibleColumns),
                    tabPaths: $0.tabs.count > 1 ? $0.tabs.map(\.url.path) : nil,
                    activeTabIndex: $0.tabs.count > 1 ? $0.activeTabIndex : nil,
                    calculateFolderSizes: $0.calculateFolderSizes
                )
            },
            paneCount: paneCount,
            active: active,
            iconSize: iconSize,
            showSidebar: showSidebar,
            showPathBar: showPathBar,
            showStatus: showStatus,
            showToolbar: showToolbar,
            showInspector: showInspector,
            rightPanelModule: rightPanelModule,
            showDropStack: showDropStack,
            showBottomDrawer: showBottomDrawer,
            bottomDrawerModule: bottomDrawerModule,
            splitOrientation: splitOrientation
        )
    }

    func rememberLastWindow() {
        if saveTask != nil {
            save()
        }
        guard let layoutData else { return }
        UserDefaults.standard.set(layoutData, forKey: "xfinder.workspace")
    }
}

struct TransferTarget: Identifiable {
    let id = UUID()
    let op: TransferOp
    let sources: [URL]
    let defaultPane: UUID
}

struct DirectoryContents: Sendable {
    let entries: [FileEntry]
    let freeSpace: Int64?
    let breadcrumb: [Place]
}

struct ConflictRequest: Identifiable {
    let id = UUID()
    let op: TransferOp
    let sources: [URL]
    let dest: URL
    let items: [NameConflict]
}

private extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
