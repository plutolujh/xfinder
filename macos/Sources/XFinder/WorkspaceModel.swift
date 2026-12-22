import AppKit
import Combine
import Foundation

struct SavedPane: Codable {
    var path: String
    var showHidden: Bool
    var view: String
    var iconSize: Double?
    var compactRows: Bool?
    var dateColumnWidth: Double?
    var sizeColumnWidth: Double?
}

struct SavedWorkspace: Codable {
    var panes: [SavedPane]
    var paneCount: Int
    var active: Int
    var iconSize: Double
    var showSidebar: Bool
    var showPathBar: Bool
    var showStatus: Bool
    var showToolbar: Bool?
    var showInspector: Bool?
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
    @Published var searchHits: [FileEntry]? { didSet { sortEntries() } }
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
    /// 列表视图列宽（可拖拽调整）
    @Published var dateColumnWidth: Double = 85 { didSet { onLayoutChange?() } }
    @Published var sizeColumnWidth: Double = 52 { didSet { onLayoutChange?() } }
    @Published var error: String?
    @Published var loading = false
    @Published var editingPath = false
    @Published var editText = ""
    @Published var renaming: URL?
    @Published var renameText = ""
    @Published private(set) var visible: [FileEntry] = []
    @Published private(set) var freeSpace: Int64?
    @Published private(set) var breadcrumb: [Place] = []

    var onLocationChange: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    private var sorted: [FileEntry] = []
    private var rowIndices: [URL: Int] = [:]
    private var readTask: Task<DirectoryContents, Error>?
    private var searchTask: Task<[FileEntry], Never>?
    private var sortTask: Task<([FileEntry], [URL: Int]), Never>?
    private var filterTask: Task<[FileEntry], Never>?
    private var pendingReload = false
    private var lastClickedURL: URL?
    private var lastClickTime: TimeInterval = 0

    private var history: [URL]
    private var hist = 0


    init(url: URL) {
        self.url = url.standardizedFileURL
        history = [url.standardizedFileURL]
        let view = UserDefaults.standard.string(forKey: "xfinder.defaultView") ?? "list"
        self.view = view
        iconSize = Self.defaultSize(for: view)
        compactRows = UserDefaults.standard.bool(forKey: "xfinder.defaultCompactRows")
    }

    private static func defaultSize(for view: String) -> Double {
        let value = UserDefaults.standard.double(forKey: "xfinder.defaultIconSize." + view)
        return value > 0 ? value : (view == "icon" ? 48 : 18)
    }

    var canBack: Bool { hist > 0 }
    var canForward: Bool { hist < history.count - 1 }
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

    nonisolated private static func ordered(_ source: [FileEntry], foldersFirst: Bool, key: String, ascending: Bool) -> ([FileEntry], [URL: Int]) {
        let rows = source.sorted { a, b in
            if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
            let order: ComparisonResult
            switch key {
            case "size":
                order = a.size == b.size ? .orderedSame : (a.size < b.size ? .orderedAscending : .orderedDescending)
            case "mtime": order = a.modified.compare(b.modified)
            case "kind": order = a.kind.localizedStandardCompare(b.kind)
            default: order = a.name.localizedStandardCompare(b.name)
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
        if showHidden && (query.isEmpty || isSearch) {
            visible = sorted
            finishReloadIfNeeded()
            return
        }
        let source = sorted
        if source.count < 500 {
            visible = Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch)
            finishReloadIfNeeded()
            return
        }
        let task = Task.detached(priority: .userInitiated) {
            Self.filtered(source, query: query, showHidden: showHidden, isSearch: isSearch)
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
        isSearch: Bool
    ) -> [FileEntry] {
        var result: [FileEntry] = []
        result.reserveCapacity(source.count)
        for (index, entry) in source.enumerated() {
            if index.isMultiple(of: 256), Task.isCancelled { return [] }
            if (showHidden || !entry.hidden) &&
                (query.isEmpty || isSearch || entry.name.localizedCaseInsensitiveContains(query)) {
                result.append(entry)
            }
        }
        return result
    }

    var selectedEntries: [FileEntry] {
        guard !selection.isEmpty else { return [] }
        return selection.compactMap { rowIndices[$0] }.sorted().map { sorted[$0] }
    }

    func reload() {
        readTask?.cancel()
        let target = url
        pendingReload = true
        loading = true
        error = nil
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
                    self.selection.formIntersection(contents.entries.map(\.url))
                }
                self.entries = contents.entries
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

    func search() {
        searchTask?.cancel()
        let root = url
        let query = filter
        let task = Task.detached(priority: .utility) { FileService.search(root: root, query: query) }
        searchTask = task
        Task { [weak self] in
            let hits = await task.value
            guard let self, !task.isCancelled, self.filter == query else { return }
            self.searchHits = hits
            self.selection = []
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        if searchHits != nil { searchHits = nil }
    }

    deinit {
        readTask?.cancel()
        searchTask?.cancel()
        sortTask?.cancel()
        filterTask?.cancel()
    }

    func navigate(_ next: URL, push: Bool = true) {
        let next = next.standardizedFileURL
        clearSearch()
        filter = ""
        editingPath = false
        renaming = nil
        selection = []
        if next.path != url.path {
            freeSpace = nil
            breadcrumb = []
            entries = []
        }
        if push && next != url {
            history = Array(history.prefix(hist + 1))
            history.append(next)
            hist = history.count - 1
        }
        url = next
        onLocationChange?()
        reload()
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
    @Published var showToolbar = true
    @Published private(set) var transferLabel: String?
    @Published var transferTarget: TransferTarget?
    @Published var comparison: ComparisonRequest?
    @Published var active = 0
    private var lastOther: UUID?
    private var initialized = false
    private static var didOpenFirstWindow = false
    private static let saveDebounceNanoseconds: UInt64 = 250_000_000
    private var placesTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?

    deinit {
        saveTask?.cancel()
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
    @Published var cut: [URL] = []
    private static weak var cutOwner: WorkspaceModel?
    private var clipboardChange = -1
    @Published var conflict: ConflictRequest?
    @Published var toast: String?
    @Published var favorites: [Place] = []
    @Published private(set) var sidebarFavorites: [SidebarFavorite] = []
    @Published private(set) var sidebarFavoriteGroups: [String] = []
    @Published private(set) var sidebarSectionOrder: [SidebarSection] = []
    @Published var volumes: [VolumeInfo] = []
    @Published var recents: [Place] = []
    @Published var tagGroups: [TagGroup] = []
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
        attach(PaneModel(url: FileService.home))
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
    }

    func removeSidebarFavorite(_ id: UUID) {
        sidebarFavorites.removeAll { $0.id == id }
        persistSidebarPreferences()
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

    func openTag(_ tag: TagGroup) {
        tagSearchTask?.cancel()
        tagSearchID = UUID()
        let requestID = tagSearchID
        let pane = current
        pane.clearSearch()
        pane.filter = ""
        let origin = pane.url
        let task = Task.detached(priority: .userInitiated) {
            await FileService.taggedItems(tag)
        }
        tagSearchTask = task
        Task { [weak self] in
            let result = await task.value
            guard let self, !task.isCancelled, self.tagSearchID == requestID,
                  pane.url == origin, pane.filter.isEmpty else { return }
            pane.searchHits = result.entries
            pane.selection = []
            var notices = [result.notice].compactMap { $0 }
            if result.truncated {
                notices.append("常用位置标签补充扫描已达到每个位置 5,000 项的上限")
            }
            if !notices.isEmpty {
                self.show(notices.joined(separator: "；"))
            }
            self.tagSearchTask = nil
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
        let firstWindow = !Self.didOpenFirstWindow
        Self.didOpenFirstWindow = true
        let restored = data ?? (firstWindow ? UserDefaults.standard.data(forKey: "xfinder.workspace") : nil)
        if let restored, let saved = try? JSONDecoder().decode(SavedWorkspace.self, from: restored),
           !saved.panes.isEmpty {
            panes = []
            for item in saved.panes.prefix(max(1, saved.paneCount)) {
                let pane = PaneModel(url: URL(fileURLWithPath: item.path))
                pane.showHidden = item.showHidden
                pane.view = item.view
                pane.iconSize = item.iconSize ?? (item.view == "icon" ? max(20, saved.iconSize) : saved.iconSize)
                pane.compactRows = item.compactRows ?? false
                pane.dateColumnWidth = item.dateColumnWidth ?? pane.dateColumnWidth
                pane.sizeColumnWidth = item.sizeColumnWidth ?? pane.sizeColumnWidth
                attach(pane)
            }
            active = min(max(0, saved.active), paneCount - 1)
            showSidebar = saved.showSidebar
            showPathBar = saved.showPathBar
            showStatus = saved.showStatus
            showToolbar = saved.showToolbar ?? true
            showInspector = saved.showInspector ?? false
        }
        refreshPlaces()
        panes.forEach { $0.reload() }
        save()
    }

    private func attach(_ pane: PaneModel) {
        pane.onLocationChange = { [weak self] in
            self?.objectWillChange.send()
            self?.save()
        }
        pane.onLayoutChange = { [weak self] in
            self?.scheduleSave()
        }
        panes.append(pane)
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
        guard transferLabel == nil else { show("此窗口已有传输任务"); return }
        let label = op == .move ? "移动" : "复制"
        transferLabel = "\(label) \(sources.count) 项到 \(dest.path)"
        Task {
            defer { transferLabel = nil }
            do {
                let didTransfer = try await FileService.transferInBackground(
                    op: op,
                    sources: sources,
                    dest: dest,
                    policy: policy
                )
                guard didTransfer else {
                    if op == .move && sources.allSatisfy({ FileService.sameDirectory($0.deletingLastPathComponent(), dest) }) {
                        show("文件已在目标文件夹中")
                    } else if policy == .skip {
                        show("已跳过所有同名项目")
                    } else {
                        show("没有需要\(label)的项目")
                    }
                    return
                }
                if op == .move, let owner = Self.cutOwner, owner.cut == sources { owner.cancelCut() }
                show("已\(label)")
            } catch FileError.conflict(let items) {
                conflict = ConflictRequest(op: op, sources: sources, dest: dest, items: items)
                return
            } catch {
                show(error.localizedDescription)
            }
            let folders = [dest] + sources.map { $0.deletingLastPathComponent() }
            notifyDirectories(folders)
        }
    }

    func sendToOther(_ op: TransferOp) {
        let sources = current.selectedEntries.map(\.url)
        guard !sources.isEmpty else { show("先选择文件"); return }
        guard let other = otherIndex() else { show("请先添加一个目录栏"); return }
        if paneCount == 2 {
            transfer(op: op, sources: sources, dest: panes[other].url)
        } else {
            transferTarget = TransferTarget(op: op, sources: sources, defaultPane: panes[other].id)
        }
    }

    private func notifyDirectories(_ folders: [URL]) {
        NotificationCenter.default.post(name: .xfinderFilesChanged, object: nil, userInfo: ["folders": folders])
    }

    func reloadAffected(_ folders: [URL]) {
        let paths = Set(folders.map(\.path))
        for pane in panes where paths.contains(pane.url.path) {
            pane.reload()
            if pane.searchHits != nil { pane.search() }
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
        show("待移动 \(urls.count) 项")
    }

    func copySelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls.map { $0 as NSURL })
        show("已拷贝 \(urls.count) 项")
    }

    func cancelCut() {
        if let owner = Self.cutOwner {
            owner.cut = []
            Self.cutOwner = nil
        }
    }

    func paste() {
        if let owner = Self.cutOwner {
            if owner.clipboardChange == NSPasteboard.general.changeCount {
                transfer(op: .move, sources: owner.cut, dest: current.url)
                return
            }
            cancelCut()
        }
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
            .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
        guard !urls.isEmpty else { show("剪贴板里没有文件"); return }
        transfer(op: .copy, sources: urls, dest: current.url)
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
            notifyDirectories([dest.deletingLastPathComponent()])
            current.selection = [dest]
        } catch {
            show(error.localizedDescription)
        }
    }

    func trashSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { return }
        let result = FileService.trash(urls)
        if !result.trashed.isEmpty {
            current.selection.subtract(result.trashed)
            notifyDirectories(result.trashed.map { $0.deletingLastPathComponent() })
        }
        if !result.failed.isEmpty {
            if result.trashed.isEmpty {
                let message = result.failed.count == 1
                    ? result.failed[0].error.localizedDescription
                    : "移到废纸篓失败（\(result.failed.count) 项）：\(result.failed[0].error.localizedDescription)"
                show(message)
            } else {
                show("已移到废纸篓 \(result.trashed.count) 项，\(result.failed.count) 项失败")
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

    func editTags() {
        let urls = current.selectedEntries.map(\.url)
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
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == text { toast = nil }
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
        let data = SavedWorkspace(
            panes: panes.map {
                SavedPane(
                    path: $0.url.path,
                    showHidden: $0.showHidden,
                    view: $0.view,
                    iconSize: $0.iconSize,
                    compactRows: $0.compactRows,
                    dateColumnWidth: $0.dateColumnWidth,
                    sizeColumnWidth: $0.sizeColumnWidth
                )
            },
            paneCount: paneCount,
            active: active,
            iconSize: iconSize,
            showSidebar: showSidebar,
            showPathBar: showPathBar,
            showStatus: showStatus,
            showToolbar: showToolbar,
            showInspector: showInspector
        )
        guard let encoded = try? JSONEncoder.sorted.encode(data), encoded != layoutData else { return }
        layoutData = encoded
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
