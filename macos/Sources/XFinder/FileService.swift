import CryptoKit
import Foundation
import Dispatch
import Darwin
import SQLite3

enum ListColumn: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case modified = "mtime"
    case created = "ctime"
    case size = "size"
    case kind = "kind"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .modified: return L("修改日期")
        case .created: return L("创建日期")
        case .size: return L("大小")
        case .kind: return L("种类")
        }
    }
}

struct FolderMetrics: Sendable, Equatable {
    let totalBytes: Int64
    let itemCount: Int
}

enum TransferOp: String, Codable {
    case copy
    case move
}

enum ConflictPolicy: String, Codable {
    case ask
    case replace
    case skip
    case keep
    case merge
}

enum ICloudStatus: String, Hashable, Sendable {
    case none
    case notDownloaded
    case downloaded
    case current
}

struct FileEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let displayName: String
    let isDirectory: Bool
    let isPackage: Bool
    let isSymlink: Bool
    let targetPath: String?
    let size: Int64
    let modified: Date
    let created: Date
    let kind: String
    let hidden: Bool
    let tags: [FinderTag]
    let iCloudStatus: ICloudStatus

    var id: URL { url }

    init(
        url: URL,
        name: String,
        displayName: String? = nil,
        isDirectory: Bool,
        isPackage: Bool = false,
        isSymlink: Bool,
        targetPath: String?,
        size: Int64,
        modified: Date,
        created: Date = .distantPast,
        kind: String,
        hidden: Bool,
        tags: [FinderTag] = [],
        iCloudStatus: ICloudStatus = .none
    ) {
        self.url = url
        self.name = name
        self.displayName = displayName ?? name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymlink = isSymlink
        self.targetPath = targetPath
        self.size = size
        self.modified = modified
        self.created = created
        self.kind = kind
        self.hidden = hidden
        self.tags = tags
        self.iCloudStatus = iCloudStatus
    }
}

struct VolumeInfo: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let free: Int64
    let total: Int64
    let readOnly: Bool
    let ejectable: Bool
    let isNetwork: Bool
    var id: URL { url }
}

struct Place: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL
    var id: URL { url }
}

struct SidebarFavorite: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var url: URL
    var symbol: String
    var groupName: String

    init(id: UUID = UUID(), name: String, url: URL, symbol: String = "folder", groupName: String = "个人收藏") {
        self.id = id
        self.name = name
        self.url = url
        self.symbol = symbol
        self.groupName = groupName
    }
}

enum SidebarSection: Codable, Hashable, Identifiable, Sendable {
    case favoriteGroup(String)
    case recents
    case locations
    case network
    case tags

    var id: String {
        switch self {
        case .favoriteGroup(let name): "favorite:\(name)"
        case .recents: "recents"
        case .locations: "locations"
        case .network: "network"
        case .tags: "tags"
        }
    }
}

enum SidebarLocation: String, CaseIterable, Identifiable, Sendable {
    case iCloudDrive
    case home
    case disk
    case airDrop
    case network
    case trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iCloudDrive: return L("iCloud 云盘", "iCloud Drive")
        case .home: return L("家目录", "Home")
        case .disk:
            let name = FileManager.default.displayName(atPath: "/")
            return name.isEmpty || name == "/" ? "Macintosh HD" : name
        case .airDrop: return L("隔空投送", "AirDrop")
        case .network: return L("网络", "Network")
        case .trash: return L("废纸篓", "Trash")
        }
    }

    var url: URL? {
        let home = FileService.home
        return switch self {
        case .iCloudDrive:
            home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        case .home:
            home
        case .disk:
            URL(fileURLWithPath: "/")
        case .airDrop, .network:
            nil
        case .trash:
            home.appendingPathComponent(".Trash")
        }
    }

    var finderApplicationName: String? {
        switch self {
        case .airDrop: "AirDrop.app"
        case .network: "Network.app"
        default: nil
        }
    }

    var finderIconName: String {
        switch self {
        case .iCloudDrive: "SidebariCloud"
        case .home: "SidebarHomeFolder"
        case .disk: "SidebarInternalDisk"
        case .airDrop: "SidebarAirDrop"
        case .network: "SidebarNetwork"
        case .trash: "TrashIcon"
        }
    }
}

struct SidebarPreferences: Codable, Sendable {
    var favorites: [SidebarFavorite]
    var groups: [String]
    var sectionOrder: [SidebarSection]
    var defaultsVersion: Int

    init(
        favorites: [SidebarFavorite],
        groups: [String],
        sectionOrder: [SidebarSection] = [],
        defaultsVersion: Int = 1
    ) {
        self.favorites = favorites
        self.groups = groups
        self.sectionOrder = sectionOrder
        self.defaultsVersion = defaultsVersion
    }

    private enum CodingKeys: String, CodingKey {
        case favorites, groups, sectionOrder, defaultsVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favorites = try container.decode([SidebarFavorite].self, forKey: .favorites)
        groups = try container.decode([String].self, forKey: .groups)
        sectionOrder = try container.decodeIfPresent([SidebarSection].self, forKey: .sectionOrder) ?? []
        defaultsVersion = try container.decodeIfPresent(Int.self, forKey: .defaultsVersion) ?? 0
    }
}

struct TaggedItems: Sendable {
    let entries: [FileEntry]
    let truncated: Bool
    let notice: String?
}

struct TagGroupsResult: Sendable {
    let groups: [TagGroup]
    let allGroups: [TagGroup]
    let notice: String?

    init(groups: [TagGroup], allGroups: [TagGroup]? = nil, notice: String?) {
        self.groups = groups
        self.allGroups = allGroups ?? groups
        self.notice = notice
    }
}

/// 侧边栏标签分组（对应 Finder 的「标签」栏）
struct TagGroup: Identifiable, Hashable, Sendable {
    let name: String
    let color: TagColor
    let resourceName: String
    var id: String { resourceName }
}

enum TagColor: String, Hashable, Sendable, CaseIterable {
    case red, orange, yellow, green, blue, purple, gray

    var finderLabelNumber: Int {
        switch self {
        case .gray: return 1
        case .green: return 2
        case .purple: return 3
        case .blue: return 4
        case .yellow: return 5
        case .red: return 6
        case .orange: return 7
        }
    }

    var displayName: String {
        switch self {
        case .red: return "红色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .gray: return "灰色"
        }
    }

    var englishName: String {
        switch self {
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .gray: return "Gray"
        }
    }

    static func inferred(from name: String) -> TagColor? {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "红色", "red": return .red
        case "橙色", "orange": return .orange
        case "黄色", "yellow": return .yellow
        case "绿色", "green": return .green
        case "蓝色", "blue": return .blue
        case "紫色", "purple": return .purple
        case "灰色", "gray", "grey": return .gray
        default: return nil
        }
    }
}

struct FinderTag: Hashable, Sendable {
    let name: String
    let color: TagColor

    init(name: String, color: TagColor) {
        self.name = name
        self.color = color
    }

    init(resourceName: String) {
        var parts = resourceName.components(separatedBy: "\n")
        while parts.count > 1, parts.last == "0" {
            parts.removeLast()
        }
        if let number = parts.last.flatMap(Int.init), (1...7).contains(number), parts.count > 1 {
            name = parts.dropLast().joined(separator: "\n")
            switch number {
            case 2: color = .green
            case 3: color = .purple
            case 4: color = .blue
            case 5: color = .yellow
            case 6: color = .red
            case 7: color = .orange
            default: color = .gray
            }
        } else {
            let parsedName = parts.joined(separator: "\n")
            name = parsedName
            color = TagColor.inferred(from: parsedName) ?? .gray
        }
    }

    var resourceName: String {
        "\(name)\n\(color.finderLabelNumber)"
    }

    func matchesStandardColor(_ standardColor: TagColor) -> Bool {
        let lower = name.lowercased()
        return lower == standardColor.displayName.lowercased() || lower == standardColor.englishName.lowercased()
    }

    /// Re-encodes selected tag names using parsed colors so raw xattr suffixes never accumulate across edits.
    static func resolvedResourceNames(for names: [String], existing: [String], newTagColor: TagColor) -> [String] {
        let oldColors = Dictionary(
            existing.map { raw -> (String, TagColor) in
                let parsed = FinderTag(resourceName: raw)
                return (parsed.name, parsed.color)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return names.map { name in
            FinderTag(name: name, color: oldColors[name] ?? newTagColor).resourceName
        }
    }
}

struct TrashResult {
    let trashed: [URL]
    let trashedDestinations: [URL: URL]
    let failed: [(url: URL, error: Error)]
}

struct NameConflict: Identifiable, Hashable, Sendable {
    let source: URL
    let destination: URL
    let isDirectory: Bool
    var id: String { destination.path }
    var name: String { source.lastPathComponent }
}

struct TransferProgress: Sendable, Equatable {
    let completed: Int
    let total: Int
    let currentName: String
}

final class TransferCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

enum FileError: LocalizedError {
    case missing(String)
    case notDirectory(String)
    case unreadable(String)
    case insideItself
    case conflict([NameConflict])
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missing(let name): return L("找不到 \(name)", "Not found: \(name)")
        case .notDirectory: return L("这是文件，不是文件夹")
        case .unreadable(let name): return L("没有权限查看 \(name)", "No permission to read \(name)")
        case .insideItself: return L("不能把文件夹放进它自己里面")
        case .conflict: return L("已有同名项目")
        case .cancelled: return L("传输已取消")
        case .failed(let message): return L(message)
        }
    }
}

enum FileService {
    static let fm = FileManager.default

    static var home: URL { fm.homeDirectoryForCurrentUser }

    static func favorites() -> [Place] {
        let pairs: [(String, URL)] = [
            ("应用程序", URL(fileURLWithPath: "/Applications")),
            ("影片", home.appendingPathComponent("Movies")),
            ("桌面", home.appendingPathComponent("Desktop")),
            ("文稿", home.appendingPathComponent("Documents")),
            ("下载", home.appendingPathComponent("Downloads")),
        ]
        return pairs.map { Place(name: $0.0, url: $0.1.standardizedFileURL) }
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeIsReadOnlyKey,
            .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsLocalKey,
        ]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return VolumeInfo(
                url: url.standardizedFileURL,
                name: values?.volumeName ?? url.lastPathComponent,
                free: Int64(values?.volumeAvailableCapacity ?? 0),
                total: Int64(values?.volumeTotalCapacity ?? 0),
                readOnly: values?.volumeIsReadOnly ?? false,
                ejectable: values?.volumeIsEjectable == true || values?.volumeIsRemovable == true,
                isNetwork: values?.volumeIsLocal == false
            )
        }
    }

    private static let coreEntryKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey, .totalFileSizeKey,
        .contentModificationDateKey, .creationDateKey, .isHiddenKey, .tagNamesKey, .localizedNameKey,
        .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ]
    private static let entryKeys: Set<URLResourceKey> = coreEntryKeys.union([.localizedTypeDescriptionKey])
    private static let ioQueue = DispatchQueue(label: "app.xfinder.file-operations", qos: .userInitiated)

    // MARK: - 侧边栏数据源

    /// 「最近的项目」：读取 Finder 的 FXRecentFolders（书签形式）
    static func recents() -> [Place] {
        guard let defaults = UserDefaults(suiteName: "com.apple.finder"),
              let raw = defaults.array(forKey: "FXRecentFolders") as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        var places: [Place] = []
        for entry in raw {
            guard let data = entry["file-bookmark"] as? Data else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            guard fm.fileExists(atPath: url.path) else { continue }
            let normalized = url.standardizedFileURL
            guard seen.insert(normalized.path).inserted else { continue }
            let name = (entry["name"] as? String) ?? displayName(for: normalized)
            places.append(Place(name: name, url: normalized))
        }
        return places
    }

    private static let skippedTraversalDirectories: Set<String> = [".git", "node_modules", "__pycache__", ".venv"]

    static func shouldScanTagFallback(spotlightSucceeded: Bool, spotlightResultCount: Int) -> Bool {
        !spotlightSucceeded || spotlightResultCount == 0
    }

    /// Reads Finder's own sidebar favorite tag names (`com.apple.finder` -> `FavoriteTagNames`).
    static func finderFavoriteTagNames() -> [String] {
        guard let defaults = UserDefaults(suiteName: "com.apple.finder"),
              let raw = defaults.array(forKey: "FavoriteTagNames") as? [String] else {
            return []
        }
        var seen = Set<String>()
        return raw.compactMap { name -> String? in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
            return trimmed
        }
    }

    /// Checks whether the app currently has Full Disk Access to read macOS Daemon Containers (where Finder's KVS tag registry lives).
    static func hasFullDiskAccessForFinderTags() -> Bool {
        let daemonContainers = home.appendingPathComponent("Library/Daemon Containers")
        return (try? fm.contentsOfDirectory(atPath: daemonContainers.path)) != nil
    }

    /// Reads synced Finder tag definitions from:
    /// 1) Legacy `~/Library/SyncedPreferences/com.apple.finder.plist`
    /// 2) Modern macOS KVS SQLite (`~/Library/SyncedPreferences/com.apple.kvs/*.sqlite`
    ///    and `~/Library/Daemon Containers/*/Data/Library/SyncedPreferences/com.apple.kvs/*.sqlite`
    ///    or `~/Library/Daemon Containers/*/Data/com.apple.kvs/*.sqlite`), requiring Full Disk Access.
    static func finderSyncedTags() -> [FinderTag] {
        var tags: [FinderTag] = []

        // 1. Legacy plist path
        let legacyPlistURL = home.appendingPathComponent("Library/SyncedPreferences/com.apple.finder.plist")
        if let data = try? Data(contentsOf: legacyPlistURL),
           let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let values = root["values"] as? [String: Any],
           let tagDict = values["FinderTagDict"] as? [String: Any],
           let value = tagDict["value"] as? [String: Any],
           let rawTags = value["FinderTags"] as? [[String: Any]] {
            tags.append(contentsOf: parseFinderTagDictEntries(rawTags))
        }

        // 2. Modern SQLite KeyValueService paths
        var sqliteCandidates: [URL] = [
            home.appendingPathComponent("Library/SyncedPreferences/com.apple.kvs/com.apple.KeyValueService-Production.sqlite"),
        ]
        let daemonContainers = home.appendingPathComponent("Library/Daemon Containers")
        if let uuids = try? fm.contentsOfDirectory(at: daemonContainers, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for container in uuids {
                sqliteCandidates.append(
                    container.appendingPathComponent("Data/Library/SyncedPreferences/com.apple.kvs/com.apple.KeyValueService-Production.sqlite")
                )
                sqliteCandidates.append(
                    container.appendingPathComponent("Data/com.apple.kvs/com.apple.KeyValueService-Production.sqlite")
                )
            }
        }

        for dbURL in sqliteCandidates where fm.fileExists(atPath: dbURL.path) {
            tags.append(contentsOf: readFinderTagsFromKVSSQLite(at: dbURL))
        }
        return tags
    }

    static func parseFinderTagDictEntries(_ rawTags: [[String: Any]]) -> [FinderTag] {
        rawTags.compactMap { item -> FinderTag? in
            guard let name = item["n"] as? String else { return nil }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if let label = item["l"] as? Int, (1...7).contains(label) {
                return FinderTag(resourceName: "\(trimmed)\n\(label)")
            }
            return FinderTag(name: trimmed, color: TagColor.inferred(from: trimmed) ?? .gray)
        }
    }

    private static func readFinderTagsFromKVSSQLite(at url: URL) -> [FinderTag] {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }

        let candidateTables = ["ZSYDMANAGEDKEYVALUE", "ZSYSDMANAGEDKEYVALUE"]
        var results: [FinderTag] = []

        for table in candidateTables {
            let sql = "SELECT ZPLISTDATAVALUE FROM \(table) WHERE ZKEY = 'FinderTagDict' AND ZPLISTDATAVALUE IS NOT NULL;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { continue }
            defer { sqlite3_finalize(stmt) }

            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let blob = sqlite3_column_blob(stmt, 0) else { continue }
                let length = Int(sqlite3_column_bytes(stmt, 0))
                guard length > 0 else { continue }
                let data = Data(bytes: blob, count: length)
                guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) else { continue }
                if let dict = plist as? [String: Any] {
                    if let rawTags = dict["FinderTags"] as? [[String: Any]] {
                        results.append(contentsOf: parseFinderTagDictEntries(rawTags))
                    } else if let value = dict["value"] as? [String: Any],
                              let rawTags = value["FinderTags"] as? [[String: Any]] {
                        results.append(contentsOf: parseFinderTagDictEntries(rawTags))
                    }
                }
            }
            if !results.isEmpty { break }
        }
        return results
    }

    /// Resolves the exact tag name Finder uses for a standard color (e.g. "红色" or "Red"),
    /// so tags applied from xfinder merge cleanly into Finder's own tag group.
    static func preferredTagName(for color: TagColor) -> String {
        let favorites = finderFavoriteTagNames()
        if let matched = favorites.first(where: { TagColor.inferred(from: $0) == color }) {
            return matched
        }
        return L10n.language == .english ? color.englishName : color.displayName
    }

    /// Reads Finder's favorite tags, synced tags, and Spotlight-indexed tags so xfinder
    /// mirrors Finder's sidebar Tags and "All Tags…" using the exact same tag source.
    static func tagGroups() async -> TagGroupsResult {
        let favoriteNames = finderFavoriteTagNames()
        let syncedTags = finderSyncedTags()
        do {
            let indexedNames = try await SpotlightTagQuery.allTagResources()
            let resourceNames: [String]
            if !shouldScanTagFallback(spotlightSucceeded: true, spotlightResultCount: indexedNames.count) {
                resourceNames = indexedNames
            } else {
                let localNames = await Task.detached(priority: .utility) {
                    fallbackTagResources()
                }.value
                resourceNames = indexedNames + localNames
            }
            let merged = mergeFinderTagGroups(
                favoriteNames: favoriteNames,
                syncedTags: syncedTags,
                resourceNames: resourceNames
            )
            return TagGroupsResult(groups: merged.sidebar, allGroups: merged.all, notice: nil)
        } catch is CancellationError {
            return TagGroupsResult(groups: [], allGroups: [], notice: nil)
        } catch {
            let localNames = await Task.detached(priority: .utility) {
                fallbackTagResources()
            }.value
            let merged = mergeFinderTagGroups(
                favoriteNames: favoriteNames,
                syncedTags: syncedTags,
                resourceNames: localNames
            )
            return TagGroupsResult(
                groups: merged.sidebar,
                allGroups: merged.all,
                notice: L(
                    "Spotlight 标签查询失败，仅显示常用位置的标签补充结果：\(error.localizedDescription)",
                    "Spotlight tag query failed; showing fallback tags: \(error.localizedDescription)"
                )
            )
        }
    }

    static func mergeFinderTagGroups(
        favoriteNames: [String],
        syncedTags: [FinderTag],
        resourceNames: [String]
    ) -> (sidebar: [TagGroup], all: [TagGroup]) {
        var byKey: [String: TagGroup] = [:]

        func upsert(name: String, color: TagColor, resourceName: String) {
            let key = name.precomposedStringWithCanonicalMapping
            if let existing = byKey[key] {
                if existing.color == .gray && color != .gray {
                    byKey[key] = TagGroup(name: name, color: color, resourceName: resourceName)
                }
            } else {
                byKey[key] = TagGroup(name: name, color: color, resourceName: resourceName)
            }
        }

        for resourceName in resourceNames {
            let tag = FinderTag(resourceName: resourceName)
            upsert(name: tag.name, color: tag.color, resourceName: resourceName)
        }
        for synced in syncedTags {
            upsert(name: synced.name, color: synced.color, resourceName: synced.resourceName)
        }
        for favName in favoriteNames {
            let inferred = TagColor.inferred(from: favName) ?? .gray
            let tag = FinderTag(name: favName, color: inferred)
            upsert(name: tag.name, color: tag.color, resourceName: tag.resourceName)
        }

        var sidebar: [TagGroup] = []
        var usedKeys = Set<String>()
        for favName in favoriteNames {
            let key = favName.precomposedStringWithCanonicalMapping
            if let group = byKey[key], usedKeys.insert(key).inserted {
                sidebar.append(group)
            }
        }
        if sidebar.isEmpty {
            sidebar = byKey.values.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }

        let extraSorted = byKey
            .filter { !usedKeys.contains($0.key) }
            .values
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let all = sidebar + extraSorted
        return (sidebar, all)
    }

    static func tagGroups(from resourceNames: [String]) -> [TagGroup] {
        var groups: [String: TagGroup] = [:]
        for resourceName in resourceNames {
            let tag = FinderTag(resourceName: resourceName)
            let key = tag.name.precomposedStringWithCanonicalMapping
            if let existing = groups[key] {
                if existing.color == .gray && tag.color != .gray {
                    groups[key] = TagGroup(name: tag.name, color: tag.color, resourceName: resourceName)
                }
            } else {
                groups[key] = TagGroup(name: tag.name, color: tag.color, resourceName: resourceName)
            }
        }
        return groups.values.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            if comparison == .orderedSame {
                return $0.resourceName < $1.resourceName
            }
            return comparison == .orderedAscending
        }
    }

    private static func fallbackTagResources() -> [String] {
        var resourceNames = Set<String>()
        let roots = [home.appendingPathComponent("Desktop"),
                     home.appendingPathComponent("Documents"),
                     home.appendingPathComponent("Downloads")]
            + [home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")]
        for root in roots {
            guard !Task.isCancelled,
                  let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.tagNamesKey, .isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var visited = 0
            while let item = walker.nextObject() as? URL {
                if Task.isCancelled { return Array(resourceNames) }
                if skippedTraversalDirectories.contains(item.lastPathComponent) {
                    walker.skipDescendants()
                    continue
                }
                visited += 1
                if visited > 1500 { break }
                guard let values = try? item.resourceValues(forKeys: [.tagNamesKey]),
                      let names = values.tagNames, !names.isEmpty else { continue }
                resourceNames.formUnion(tagResourceNames(for: item, fallback: names))
            }
        }
        return Array(resourceNames)
    }

    static func tagResourceNames(for url: URL, fallback: @autoclosure () -> [String]) -> [String] {
        let attribute = "com.apple.metadata:_kMDItemUserTags"
        let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return fallback() }
        var data = Data(count: size)
        let readSize = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, attribute, buffer.baseAddress, size, 0, XATTR_NOFOLLOW)
        }
        guard readSize == size,
              let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else {
            return fallback()
        }
        return names
    }

    static func taggedItems(_ tag: TagGroup, extraRoots: [URL] = []) async -> TaggedItems {
        let targetName = tag.name.precomposedStringWithCanonicalMapping
        let standardRoots = [home.appendingPathComponent("Desktop"),
                             home.appendingPathComponent("Documents"),
                             home.appendingPathComponent("Downloads"),
                             home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")]
        let roots = extraRoots + standardRoots
        let keys = entryKeys.union([.tagNamesKey])
        var entries: [FileEntry] = []
        var seen = Set<String>()
        var truncated = false
        var notice: String?
        var spotlightSucceeded = false

        func loadValues(for url: URL) -> URLResourceValues? {
            (try? url.resourceValues(forKeys: keys))
                ?? (try? url.resourceValues(forKeys: coreEntryKeys))
        }

        func matchesTag(url: URL, values: URLResourceValues) -> Bool {
            let rawNames = tagResourceNames(for: url, fallback: values.tagNames ?? [])
            return rawNames.contains {
                FinderTag(resourceName: $0).name.precomposedStringWithCanonicalMapping == targetName
            }
        }

        do {
            let indexedURLs = try await SpotlightTagQuery.taggedURLs(named: tag.name)
            spotlightSucceeded = true
            for item in indexedURLs {
                if Task.isCancelled { return TaggedItems(entries: entries, truncated: truncated, notice: nil) }
                let path = item.standardizedFileURL.path
                guard seen.insert(path).inserted,
                      let values = loadValues(for: item),
                      matchesTag(url: item, values: values),
                      let entry = makeEntry(item: item, values: values) else { continue }
                entries.append(entry)
            }
        } catch is CancellationError {
            return TaggedItems(entries: entries, truncated: truncated, notice: nil)
        } catch {
            notice = L(
                "Spotlight 标签搜索失败，仅显示常用位置的补充结果：\(error.localizedDescription)",
                "Spotlight tag search failed; showing fallback results from common folders: \(error.localizedDescription)"
            )
        }

        // When Spotlight succeeds, don't walk Desktop/Documents/Downloads/iCloud on every empty tag click.
        // Only scan `extraRoots` (e.g. current folder, for freshly tagged items not yet indexed) when
        // Spotlight succeeded with 0 hits; run the full fallback scan only if Spotlight failed.
        let scanRoots: [URL]
        if !spotlightSucceeded {
            scanRoots = roots
        } else if entries.isEmpty && !extraRoots.isEmpty {
            scanRoots = extraRoots
        } else {
            return TaggedItems(entries: entries, truncated: truncated, notice: notice)
        }

        // Check xattr first in fallback scans to skip untagged files in microseconds without touching LaunchServices.
        func matchesTagXattrOnly(url: URL) -> Bool {
            let rawNames = tagResourceNames(for: url, fallback: [])
            guard !rawNames.isEmpty else { return false }
            return rawNames.contains {
                FinderTag(resourceName: $0).name.precomposedStringWithCanonicalMapping == targetName
            }
        }

        // Only scan home top-level when Spotlight itself failed.
        if !spotlightSucceeded,
           let homeItems = try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for item in homeItems {
                if Task.isCancelled { return TaggedItems(entries: entries, truncated: truncated, notice: notice) }
                guard matchesTagXattrOnly(url: item) else { continue }
                let path = item.standardizedFileURL.path
                guard seen.insert(path).inserted,
                      let values = loadValues(for: item),
                      let entry = makeEntry(item: item, values: values) else { continue }
                entries.append(entry)
            }
        }

        let perRootLimit = spotlightSucceeded ? 400 : 2_000
        for root in scanRoots {
            guard !Task.isCancelled,
                  let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var visited = 0
            while let item = walker.nextObject() as? URL {
                if Task.isCancelled { return TaggedItems(entries: entries, truncated: truncated, notice: notice) }
                if skippedTraversalDirectories.contains(item.lastPathComponent) {
                    walker.skipDescendants()
                    continue
                }
                visited += 1
                if visited > perRootLimit {
                    if !spotlightSucceeded { truncated = true }
                    break
                }
                guard matchesTagXattrOnly(url: item) else { continue }
                let path = item.standardizedFileURL.path
                guard seen.insert(path).inserted,
                      let values = loadValues(for: item),
                      let entry = makeEntry(item: item, values: values) else { continue }
                entries.append(entry)
            }
        }
        return TaggedItems(entries: entries, truncated: truncated, notice: notice)
    }

    static func list(_ url: URL) throws -> [FileEntry] {
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw FileError.missing(url.path)
        }
        guard isDirectory.boolValue else { throw FileError.notDirectory(url.path) }
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(entryKeys))
        } catch {
            let nsError = error as NSError
            let isPermissionError =
                (nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError) ||
                (nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EACCES) || nsError.code == Int(EPERM)))
            if isPermissionError {
                throw FileError.unreadable(url.path)
            }
            throw error
        }
        var entries: [FileEntry] = []
        entries.reserveCapacity(urls.count)
        var seenNames = Set<String>()
        for item in urls {
            try Task.checkCancellation()
            // values 已在 contentsOfDirectory 调用时预取；若可选元信息（如 LaunchServices localizedTypeDescription）不可用，降级到核心文件属性
            let values = (try? item.resourceValues(forKeys: entryKeys))
                ?? (try? item.resourceValues(forKeys: coreEntryKeys))
            guard let values, let entry = makeEntry(item: item, values: values) else { continue }
            seenNames.insert(entry.name.lowercased())
            entries.append(entry)
        }

        // Match macOS Finder's virtual merge of /System/Applications into /Applications
        // (and /System/Applications/Utilities into /Applications/Utilities).
        let normalizedPath = url.standardizedFileURL.path
        let mergedSystemPath: String?
        switch normalizedPath {
        case "/Applications":
            mergedSystemPath = "/System/Applications"
        case "/Applications/Utilities":
            mergedSystemPath = "/System/Applications/Utilities"
        default:
            mergedSystemPath = nil
        }
        if let mergedSystemPath {
            let systemURL = URL(fileURLWithPath: mergedSystemPath, isDirectory: true)
            if let systemURLs = try? fm.contentsOfDirectory(at: systemURL, includingPropertiesForKeys: Array(entryKeys)) {
                for item in systemURLs {
                    try Task.checkCancellation()
                    let key = item.lastPathComponent.lowercased()
                    guard !seenNames.contains(key) else { continue }
                    let values = (try? item.resourceValues(forKeys: entryKeys))
                        ?? (try? item.resourceValues(forKeys: coreEntryKeys))
                    guard let values, let entry = makeEntry(item: item, values: values) else { continue }
                    seenNames.insert(key)
                    entries.append(entry)
                }
            }
        }
        return entries
    }

    private static func makeEntry(item: URL, values: URLResourceValues) -> FileEntry? {
        let isLink = values.isSymbolicLink ?? false
        let isAlias = values.isAliasFile ?? false
        var isPackage = values.isPackage ?? false
        var target: URL?
        if isLink, let path = try? fm.destinationOfSymbolicLink(atPath: item.path) {
            target = path.hasPrefix("/") ? URL(fileURLWithPath: path) : item.deletingLastPathComponent().appendingPathComponent(path)
        } else if isAlias {
            target = try? URL(resolvingAliasFileAt: item, options: [.withoutUI, .withoutMounting])
        }
        var directory = values.isDirectory ?? false
        if let target {
            var resolvedDirectory: ObjCBool = false
            fm.fileExists(atPath: target.path, isDirectory: &resolvedDirectory)
            directory = resolvedDirectory.boolValue
            if directory, let targetValues = try? target.resourceValues(forKeys: [.isPackageKey]) {
                isPackage = targetValues.isPackage ?? false
            }
        }
        if directory && !isPackage && item.pathExtension.lowercased() == "app" {
            isPackage = true
        }
        if isPackage {
            directory = false
        }
        let rawTagNames = tagResourceNames(for: item, fallback: values.tagNames ?? [])
        let parsedTags = rawTagNames.map(FinderTag.init(resourceName:))
        let modifiedDate = values.contentModificationDate ?? .distantPast
        let itemSize: Int64
        if isPackage {
            let targetURL = target ?? item
            itemSize = cachedPackageSize(for: targetURL, modified: modifiedDate) ?? -1
        } else if directory {
            itemSize = -1
        } else {
            itemSize = Int64(values.totalFileSize ?? values.fileSize ?? 0)
        }
        let rawName = item.lastPathComponent
        let localized = values.localizedName
        let shownName: String
        if let localized, !localized.isEmpty, (directory || isPackage) {
            shownName = localized
        } else {
            shownName = rawName
        }
        let cloudStatus: ICloudStatus
        if values.isUbiquitousItem == true {
            switch values.ubiquitousItemDownloadingStatus {
            case .notDownloaded: cloudStatus = .notDownloaded
            case .downloaded: cloudStatus = .downloaded
            case .current: cloudStatus = .current
            default: cloudStatus = .none
            }
        } else {
            cloudStatus = .none
        }
        return FileEntry(
            url: item.standardizedFileURL,
            name: rawName,
            displayName: shownName,
            isDirectory: directory,
            isPackage: isPackage,
            isSymlink: isLink,
            targetPath: target?.standardizedFileURL.path,
            size: itemSize,
            modified: modifiedDate,
            created: values.creationDate ?? .distantPast,
            kind: isAlias ? L("替身", "Alias") : (isPackage && item.pathExtension.lowercased() == "app" && (values.localizedTypeDescription?.isEmpty ?? true) ? L("应用程序", "Application") : kindLabel(name: rawName, isDirectory: directory, isLink: isLink, system: values.localizedTypeDescription)),
            hidden: values.isHidden == true || rawName.hasPrefix("."),
            tags: parsedTags,
            iCloudStatus: cloudStatus
        )
    }

    static func kindLabel(name: String, isDirectory: Bool, isLink: Bool, system: String?) -> String {
        if isLink && isDirectory { return L("符号链接，文件夹", "Symlink Folder") }
        if isLink { return L("符号链接", "Symlink") }
        if isDirectory { return L("文件夹", "Folder") }
        if let system, !system.isEmpty { return system }
        return L("文件", "File")
    }

    private static func pathInput(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, let first = text.first, first == text.last, first == "\"" || first == "'" {
            text = String(text.dropFirst().dropLast())
        }
        if let url = URL(string: text), url.isFileURL,
           url.host == nil || url.host == "" || url.host == "localhost" {
            return url.path
        }
        text = text.replacingOccurrences(of: "\\ ", with: " ")
        return text.hasPrefix("~") ? (text as NSString).expandingTildeInPath : text
    }

    static func resolveInput(_ raw: String, base: URL) throws -> (directory: URL, selected: URL?) {
        let text = pathInput(raw)
        if text.isEmpty { return (base, nil) }
        let input = text.hasPrefix("/") ? URL(fileURLWithPath: text) : base.appendingPathComponent(text)
        let url = input.standardizedFileURL
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &directory) else {
            throw FileError.missing(url.path)
        }
        if directory.boolValue {
            return (url.resolvingSymlinksInPath(), nil)
        }
        if let values = try? url.resourceValues(forKeys: [.isAliasFileKey]), values.isAliasFile == true,
           let target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]),
           fm.fileExists(atPath: target.path, isDirectory: &directory), directory.boolValue {
            return (target.standardizedFileURL, nil)
        }
        return (url.deletingLastPathComponent(), url)
    }

    static func displayName(for url: URL) -> String {
        if url.path == "/" { return "电脑" }
        if url.path == home.path { return "个人" }
        if url.lastPathComponent == "com~apple~CloudDocs" { return "iCloud 云盘" }
        return fm.displayName(atPath: url.path)
    }

    static func breadcrumb(for url: URL) -> [Place] {
        var chain: [URL] = [url.standardizedFileURL]
        while let current = chain.last, current.path != "/" && current.path != home.path {
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path else { break }
            chain.append(parent)
        }
        return chain.reversed().map { Place(name: displayName(for: $0), url: $0) }
    }

    static func siblings(of url: URL) -> [Place] {
        let parent = url.deletingLastPathComponent()
        let keys = Set([URLResourceKey.isDirectoryKey, .localizedNameKey])
        guard let urls = try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
            return []
        }
        return urls.compactMap { child -> Place? in
            guard !Task.isCancelled,
                  let values = try? child.resourceValues(forKeys: keys), values.isDirectory == true else { return nil }
            return Place(name: values.localizedName ?? child.lastPathComponent, url: child)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func complete(prefix raw: String, base: URL) -> [URL] {
        let text = pathInput(raw)
        guard !text.isEmpty else { return [] }
        let expanded = text.hasPrefix("/") ? text : base.path + "/" + text
        let dir = expanded.hasSuffix("/") ? expanded : (expanded as NSString).deletingLastPathComponent
        let prefix = expanded.hasSuffix("/") ? "" : (expanded as NSString).lastPathComponent.lowercased()
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        return names.lazy
            .filter { $0.lowercased().hasPrefix(prefix) && (prefix.hasPrefix(".") || !$0.hasPrefix(".")) }
            .prefix(12)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { URL(fileURLWithPath: dir).appendingPathComponent($0) }
    }

    static func transferInBackground(
        op: TransferOp,
        sources: [URL],
        dest: URL,
        policy: ConflictPolicy,
        cancelToken: TransferCancelToken? = nil,
        onProgress: (@Sendable (TransferProgress) -> Void)? = nil
    ) async throws -> Bool {
        let token = cancelToken ?? TransferCancelToken()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                ioQueue.async {
                    continuation.resume(with: Result {
                        try transfer(
                            op: op,
                            sources: sources,
                            dest: dest,
                            policy: policy,
                            cancelToken: token,
                            onProgress: onProgress
                        )
                    })
                }
            }
        } onCancel: {
            token.cancel()
        }
    }

    private static func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path) || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private static func isRegularDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private static func relationship(of directory: URL, to item: URL) -> FileManager.URLRelationship {
        var relationship = FileManager.URLRelationship.other
        try? fm.getRelationship(&relationship, ofDirectoryAt: directory, toItemAt: item)
        return relationship
    }

    @discardableResult
    static func transfer(
        op: TransferOp,
        sources: [URL],
        dest: URL,
        policy: ConflictPolicy,
        cancelToken: TransferCancelToken? = nil,
        onProgress: (@Sendable (TransferProgress) -> Void)? = nil
    ) throws -> Bool {
        if cancelToken?.isCancelled == true { throw FileError.cancelled }
        let dest = dest.resolvingSymlinksInPath()
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: dest.path, isDirectory: &directory), directory.boolValue else {
            throw FileError.notDirectory(dest.path)
        }
        let sources = sources.filter {
            op != .move || (!sameDirectory($0.deletingLastPathComponent(), dest) && !sameDirectory($0, dest))
        }
        guard !sources.isEmpty else { return false }
        let caseSensitive = (try? dest.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) ?? false
        var names: Set<String> = []
        var collisions: [NameConflict] = []
        for source in sources {
            if cancelToken?.isCancelled == true { throw FileError.cancelled }
            guard exists(source) else { throw FileError.missing(source.path) }
            if isRegularDirectory(source) {
                let sourceDirectory = source.resolvingSymlinksInPath()
                let relation = relationship(of: sourceDirectory, to: dest)
                if relation != .other || isInside(dest, of: sourceDirectory) { throw FileError.insideItself }
            }
            let name = source.lastPathComponent
            let target = dest.appendingPathComponent(name)
            // Finder behavior: copying/Option-dragging an item into its own parent directory
            // creates a uniquely named duplicate instead of prompting a conflict error.
            let copyingIntoSameDirectory = op == .copy && sameDirectory(source.deletingLastPathComponent(), dest)
            if !copyingIntoSameDirectory, (!names.insert(caseSensitive ? name : name.lowercased()).inserted || exists(target)) {
                collisions.append(NameConflict(source: source, destination: target, isDirectory: isRegularDirectory(source) && isRegularDirectory(target)))
            }
        }
        if policy == .ask, !collisions.isEmpty { throw FileError.conflict(collisions) }

        var didTransfer = false
        let total = sources.count
        for (index, source) in sources.enumerated() {
            if cancelToken?.isCancelled == true { throw FileError.cancelled }
            let name = source.lastPathComponent
            onProgress?(TransferProgress(completed: index, total: total, currentName: name))
            var target = dest.appendingPathComponent(name)
            if exists(target) {
                if op == .copy && sameDirectory(source.deletingLastPathComponent(), dest) && (policy == .ask || policy == .keep) {
                    target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
                } else {
                    switch policy {
                    case .ask:
                        throw FileError.conflict([NameConflict(source: source, destination: target, isDirectory: isRegularDirectory(source) && isRegularDirectory(target))])
                    case .skip:
                        continue
                    case .keep:
                        target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
                    case .merge:
                        if isRegularDirectory(source), isRegularDirectory(target), !sameDirectory(source, target) {
                            let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                            let mergedChildren = try transfer(
                                op: op,
                                sources: children,
                                dest: target,
                                policy: .merge,
                                cancelToken: cancelToken,
                                onProgress: nil
                            )
                            if op == .move {
                                let remaining = (try? fm.contentsOfDirectory(atPath: source.path)) ?? []
                                if remaining.isEmpty {
                                    try fm.removeItem(at: source)
                                    didTransfer = true
                                } else {
                                    didTransfer = didTransfer || mergedChildren
                                }
                            } else {
                                didTransfer = didTransfer || mergedChildren
                            }
                            continue
                        } else if sameDirectory(source, target) {
                            continue
                        } else {
                            target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
                        }
                    case .replace:
                        guard !sameDirectory(source.deletingLastPathComponent(), dest) else {
                            throw FileError.failed("不能用文件替换自身。可选择保留两者。")
                        }
                        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
                        let replacement = staging.appendingPathComponent(name)
                        defer { try? fm.removeItem(at: staging) }
                        try fm.copyItem(at: source, to: replacement)
                        _ = try fm.replaceItemAt(target, withItemAt: replacement, backupItemName: nil, options: [])
                        if op == .move { try fm.removeItem(at: source) }
                        didTransfer = true
                        continue
                    }
                }
            }
            if op == .move {
                try fm.moveItem(at: source, to: target)
            } else {
                try fm.copyItem(at: source, to: target)
            }
            didTransfer = true
        }
        onProgress?(TransferProgress(completed: total, total: total, currentName: ""))
        return didTransfer
    }

    static func createFolder(in parent: URL) throws -> URL {
        let name = uniqueName(in: parent, name: "未命名文件夹")
        let url = parent.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    enum FileTemplate: String, CaseIterable, Identifiable, Sendable {
        case markdown
        case plainText
        case json
        case shellScript
        case swiftFile
        case pythonFile

        var id: String { rawValue }

        var title: String {
            switch self {
            case .markdown: return "Markdown (.md)"
            case .plainText: return L("纯文本 (.txt)", "Plain Text (.txt)")
            case .json: return "JSON (.json)"
            case .shellScript: return L("Shell 脚本 (.sh)", "Shell Script (.sh)")
            case .swiftFile: return "Swift (.swift)"
            case .pythonFile: return "Python (.py)"
            }
        }

        var defaultFilename: String {
            switch self {
            case .markdown: return "Notes.md"
            case .plainText: return "Untitled.txt"
            case .json: return "data.json"
            case .shellScript: return "script.sh"
            case .swiftFile: return "File.swift"
            case .pythonFile: return "script.py"
            }
        }

        var starterContent: String {
            switch self {
            case .markdown: return "# Title\n\n"
            case .plainText: return ""
            case .json: return "{\n  \n}\n"
            case .shellScript: return "#!/bin/zsh\nset -euo pipefail\n\n"
            case .swiftFile: return "import Foundation\n\n"
            case .pythonFile: return "#!/usr/bin/env python3\n\n"
            }
        }

        var isExecutable: Bool {
            self == .shellScript || self == .pythonFile
        }
    }

    static func createFile(in parent: URL) throws -> URL {
        let name = uniqueName(in: parent, name: "未命名.txt")
        let url = parent.appendingPathComponent(name)
        try Data().write(to: url, options: [.withoutOverwriting])
        return url
    }

    static func createFile(in parent: URL, template: FileTemplate) throws -> URL {
        let name = uniqueName(in: parent, name: template.defaultFilename)
        let url = parent.appendingPathComponent(name).standardizedFileURL
        try Data(template.starterContent.utf8).write(to: url, options: [.withoutOverwriting])
        if template.isExecutable {
            try? setPosixPermissions(0o755, of: url)
        }
        return url
    }

    static func createFileFromClipboardPNG(_ pngData: Data, in parent: URL, date: Date = Date()) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let baseName = "Clipboard \(formatter.string(from: date)).png"
        let name = uniqueName(in: parent, name: baseName)
        let url = parent.appendingPathComponent(name).standardizedFileURL
        try pngData.write(to: url, options: [.withoutOverwriting])
        return url
    }

    static func createFileFromClipboardText(_ text: String, in parent: URL, date: Date = Date()) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext: String
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let data = trimmed.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            ext = "json"
        } else if trimmed.hasPrefix("# ") || trimmed.contains("\n```") || trimmed.hasPrefix("```") {
            ext = "md"
        } else {
            ext = "txt"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let baseName = "Clipboard \(formatter.string(from: date)).\(ext)"
        let name = uniqueName(in: parent, name: baseName)
        let url = parent.appendingPathComponent(name).standardizedFileURL
        try Data(text.utf8).write(to: url, options: [.withoutOverwriting])
        return url
    }

    static func rename(_ url: URL, to name: String) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw FileError.failed("名字不能包含斜杠")
        }
        let dest = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        if dest.path == url.path {
            return url
        }
        let caseSensitive = (try? dest.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) ?? false
        if exists(dest) {
            if !caseSensitive, sameItem(url, dest) {
                guard Darwin.rename(url.path, dest.path) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                return dest
            }
            throw FileError.failed("已经有同名项目")
        }
        try fm.moveItem(at: url, to: dest)
        return dest
    }

    static func trash(_ urls: [URL]) -> TrashResult {
        var trashed: [URL] = []
        var trashedDestinations: [URL: URL] = [:]
        var failed: [(url: URL, error: Error)] = []
        for url in urls {
            do {
                var resulting: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                trashed.append(url)
                if let dest = resulting as URL? {
                    trashedDestinations[url] = dest.standardizedFileURL
                }
            } catch {
                failed.append((url: url, error: error))
            }
        }
        return TrashResult(trashed: trashed, trashedDestinations: trashedDestinations, failed: failed)
    }

    static func duplicate(_ urls: [URL]) throws -> [URL] {
        var created: [URL] = []
        for url in urls {
            guard exists(url) else { throw FileError.missing(url.path) }
            let parent = url.deletingLastPathComponent()
            let targetName = uniqueName(in: parent, name: url.lastPathComponent)
            let dest = parent.appendingPathComponent(targetName)
            try fm.copyItem(at: url, to: dest)
            created.append(dest.standardizedFileURL)
        }
        return created
    }

    static func makeSymlink(for url: URL) throws -> URL {
        guard exists(url) else { throw FileError.missing(url.path) }
        let parent = url.deletingLastPathComponent()
        let baseName = url.lastPathComponent + " 替身"
        let targetName = uniqueName(in: parent, name: baseName)
        let dest = parent.appendingPathComponent(targetName)
        try fm.createSymbolicLink(at: dest, withDestinationURL: url)
        return dest.standardizedFileURL
    }

    static func isExtractableArchive(_ url: URL) -> Bool {
        let lower = url.lastPathComponent.lowercased()
        return lower.hasSuffix(".zip")
            || lower.hasSuffix(".tar")
            || lower.hasSuffix(".tar.gz")
            || lower.hasSuffix(".tgz")
            || lower.hasSuffix(".tar.bz2")
            || lower.hasSuffix(".tar.xz")
    }

    static func compress(_ urls: [URL], in directory: URL) async throws -> URL {
        guard !urls.isEmpty else { throw FileError.failed("先选择要压缩的项目") }
        let baseName: String
        if urls.count == 1 {
            let item = urls[0]
            let isPackage = (try? item.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
                || item.pathExtension.lowercased() == "app"
            if isRegularDirectory(item) && !isPackage {
                baseName = item.lastPathComponent + ".zip"
            } else {
                let name = (item.lastPathComponent as NSString).deletingPathExtension
                baseName = (name.isEmpty ? item.lastPathComponent : name) + ".zip"
            }
        } else {
            baseName = "归档.zip"
        }
        let archiveName = uniqueName(in: directory, name: baseName)
        let archiveURL = directory.appendingPathComponent(archiveName).standardizedFileURL

        if urls.count == 1 {
            try await runTool(
                executable: "/usr/bin/ditto",
                arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, archiveURL.path]
            )
            return archiveURL
        }

        // Multiple items: stage hard/copied links in a temp directory so ditto produces a clean archive without extra paths
        let staging = fm.temporaryDirectory.appendingPathComponent("xfinder-zip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for url in urls {
            let target = staging.appendingPathComponent(uniqueName(in: staging, name: url.lastPathComponent))
            try fm.copyItem(at: url, to: target)
        }
        try await runTool(
            executable: "/usr/bin/ditto",
            arguments: ["-c", "-k", "--sequesterRsrc", staging.path, archiveURL.path]
        )
        return archiveURL
    }

    static func compressWithPassword(_ urls: [URL], in directory: URL, password: String) async throws -> URL {
        guard !urls.isEmpty else { throw FileError.failed("先选择要压缩的项目") }
        guard !password.isEmpty else { throw FileError.failed("密码不能为空") }
        let baseName: String
        if urls.count == 1 {
            let item = urls[0]
            let isPackage = (try? item.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
                || item.pathExtension.lowercased() == "app"
            if isRegularDirectory(item) && !isPackage {
                baseName = item.lastPathComponent + ".zip"
            } else {
                let name = (item.lastPathComponent as NSString).deletingPathExtension
                baseName = (name.isEmpty ? item.lastPathComponent : name) + ".zip"
            }
        } else {
            baseName = "归档.zip"
        }
        let archiveName = uniqueName(in: directory, name: baseName)
        let archiveURL = directory.appendingPathComponent(archiveName).standardizedFileURL

        let staging = fm.temporaryDirectory.appendingPathComponent("xfinder-ezip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        var itemNames: [String] = []
        for url in urls {
            let targetName = uniqueName(in: staging, name: url.lastPathComponent)
            try fm.copyItem(at: url, to: staging.appendingPathComponent(targetName))
            itemNames.append(targetName)
        }

        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.currentDirectoryURL = staging
            process.arguments = ["-q", "-r", "-P", password, archiveURL.path] + itemNames
            let stderrPipe = Pipe()
            process.standardError = stderrPipe
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let msg = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw FileError.failed(msg.isEmpty ? "加密压缩失败" : msg)
            }
        }.value
        return archiveURL
    }

    static func extract(_ archiveURL: URL) async throws -> URL {
        guard exists(archiveURL) else { throw FileError.missing(archiveURL.path) }
        let parent = archiveURL.deletingLastPathComponent()
        let lower = archiveURL.lastPathComponent.lowercased()
        var stem = archiveURL.lastPathComponent
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tar", ".zip"] where lower.hasSuffix(suffix) {
            stem = String(stem.dropLast(suffix.count))
            break
        }
        if stem.isEmpty { stem = "已解压" }
        let folderName = uniqueName(in: parent, name: stem)
        let dest = parent.appendingPathComponent(folderName, isDirectory: true).standardizedFileURL
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        do {
            if lower.hasSuffix(".zip") {
                try await runTool(executable: "/usr/bin/ditto", arguments: ["-x", "-k", archiveURL.path, dest.path])
            } else {
                try await runTool(executable: "/usr/bin/tar", arguments: ["-xf", archiveURL.path, "-C", dest.path])
            }
            return dest
        } catch {
            try? fm.removeItem(at: dest)
            throw error
        }
    }

    static func setTagResourceNames(_ tags: [String], on url: URL) throws {
        // 1. Try modern URLResourceValues API (macOS 26+)
        if #available(macOS 26.0, *) {
            do {
                var mutableUrl = url
                var values = URLResourceValues()
                values.tagNames = tags
                try mutableUrl.setResourceValues(values)
                return
            } catch {
                // Fall through to NSURL / xattr fallback
            }
        }
        // 2. Try NSURL.setResourceValues (macOS 13+)
        do {
            try (url as NSURL).setResourceValues([URLResourceKey.tagNamesKey: tags])
            return
        } catch let resourceError {
            // 3. Fallback to writing/removing Finder tag xattr directly via POSIX setxattr/removexattr
            let attribute = "com.apple.metadata:_kMDItemUserTags"
            if tags.isEmpty {
                let rc = removexattr(url.path, attribute, XATTR_NOFOLLOW)
                if rc == 0 || errno == ENOATTR {
                    return
                }
                throw resourceError
            }
            let data = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
            let rc = data.withUnsafeBytes { buffer in
                setxattr(url.path, attribute, buffer.baseAddress, data.count, 0, XATTR_NOFOLLOW)
            }
            if rc == 0 {
                return
            }
            throw resourceError
        }
    }

    static func toggleTag(_ tag: FinderTag, on urls: [URL]) async throws {
        try await Task.detached(priority: .utility) {
            for url in urls {
                let fallback = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                var existing = tagResourceNames(for: url, fallback: fallback).map(FinderTag.init(resourceName:))
                if existing.contains(where: { $0.name == tag.name }) {
                    existing.removeAll { $0.name == tag.name }
                } else {
                    existing.append(tag)
                }
                let encoded = existing.map(\.resourceName)
                try setTagResourceNames(encoded, on: url)
            }
        }.value
    }

    /// Renames a Finder tag across all local files carrying it. Returns the number of updated files.
    static func renameTag(from oldTag: TagGroup, to newName: String) async throws -> Int {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldTag.name else { return 0 }
        let items = await taggedItems(oldTag)
        let targetOld = oldTag.name.precomposedStringWithCanonicalMapping
        return try await Task.detached(priority: .utility) {
            var count = 0
            for entry in items.entries {
                let fallback = (try? entry.url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                var existing = tagResourceNames(for: entry.url, fallback: fallback).map(FinderTag.init(resourceName:))
                var changed = false
                for i in existing.indices {
                    if existing[i].name.precomposedStringWithCanonicalMapping == targetOld {
                        existing[i] = FinderTag(name: trimmed, color: existing[i].color)
                        changed = true
                    }
                }
                if changed {
                    try setTagResourceNames(existing.map(\.resourceName), on: entry.url)
                    count += 1
                }
            }
            return count
        }.value
    }

    /// Updates a Finder tag's color across all local files carrying it. Returns the number of updated files.
    static func recolorTag(_ tag: TagGroup, to newColor: TagColor) async throws -> Int {
        let items = await taggedItems(tag)
        let targetName = tag.name.precomposedStringWithCanonicalMapping
        return try await Task.detached(priority: .utility) {
            var count = 0
            for entry in items.entries {
                let fallback = (try? entry.url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                var existing = tagResourceNames(for: entry.url, fallback: fallback).map(FinderTag.init(resourceName:))
                var changed = false
                for i in existing.indices {
                    if existing[i].name.precomposedStringWithCanonicalMapping == targetName {
                        existing[i] = FinderTag(name: existing[i].name, color: newColor)
                        changed = true
                    }
                }
                if changed {
                    try setTagResourceNames(existing.map(\.resourceName), on: entry.url)
                    count += 1
                }
            }
            return count
        }.value
    }

    /// Removes a Finder tag from all local files carrying it. Returns the number of updated files.
    static func deleteTag(_ tag: TagGroup) async throws -> Int {
        let items = await taggedItems(tag)
        let targetName = tag.name.precomposedStringWithCanonicalMapping
        return try await Task.detached(priority: .utility) {
            var count = 0
            for entry in items.entries {
                let fallback = (try? entry.url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                var existing = tagResourceNames(for: entry.url, fallback: fallback).map(FinderTag.init(resourceName:))
                let before = existing.count
                existing.removeAll { $0.name.precomposedStringWithCanonicalMapping == targetName }
                if existing.count != before {
                    try setTagResourceNames(existing.map(\.resourceName), on: entry.url)
                    count += 1
                }
            }
            return count
        }.value
    }

    private static func runTool(executable: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            ioQueue.async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                let errPipe = Pipe()
                process.standardError = errPipe
                process.standardOutput = FileHandle.nullDevice
                process.terminationHandler = { proc in
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    if proc.terminationStatus == 0 {
                        continuation.resume()
                    } else {
                        let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                        continuation.resume(throwing: FileError.failed(msg.isEmpty ? "命令执行失败（退出码 \(proc.terminationStatus)）" : msg))
                    }
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func applyBatchRename(_ pairs: [(from: URL, to: URL)]) throws -> [(from: URL, to: URL)] {
        let actionable = pairs.filter { $0.from.standardizedFileURL.path != $0.to.standardizedFileURL.path }
        guard !actionable.isEmpty else { return [] }

        // Two-phase temporary rename prevents collisions when pairs form a cycle or chain (e.g. a->b, b->a).
        var staged: [(original: URL, temp: URL, final: URL)] = []
        staged.reserveCapacity(actionable.count)
        do {
            for pair in actionable {
                guard exists(pair.from) else { throw FileError.missing(pair.from.lastPathComponent) }
                let parent = pair.from.deletingLastPathComponent()
                let tempURL = parent.appendingPathComponent(".xfinder-rename-\(UUID().uuidString)")
                try fm.moveItem(at: pair.from, to: tempURL)
                staged.append((original: pair.from, temp: tempURL, final: pair.to))
            }
            var completed: [(from: URL, to: URL)] = []
            for item in staged {
                try fm.moveItem(at: item.temp, to: item.final)
                completed.append((from: item.original, to: item.final))
            }
            return completed
        } catch {
            // Roll back any staged items still at temporary paths
            for item in staged {
                if exists(item.temp), !exists(item.original) {
                    try? fm.moveItem(at: item.temp, to: item.original)
                }
            }
            throw error
        }
    }

    static func spotlightSearch(root: URL, query: String, includeContent: Bool) async -> [FileEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            let urls = try await SpotlightTagQuery.searchURLs(in: root, query: trimmed, includeContent: includeContent)
            if !urls.isEmpty {
                return await Task.detached(priority: .utility) {
                    var entries: [FileEntry] = []
                    entries.reserveCapacity(min(urls.count, 500))
                    var seen: Set<String> = []
                    for item in urls.prefix(500) {
                        if Task.isCancelled { return [] }
                        let path = item.standardizedFileURL.path
                        guard seen.insert(path).inserted else { continue }
                        let values = (try? item.resourceValues(forKeys: entryKeys))
                            ?? (try? item.resourceValues(forKeys: coreEntryKeys))
                        guard let values, let entry = makeEntry(item: item, values: values) else { continue }
                        entries.append(entry)
                    }
                    return entries
                }.value
            }
        } catch is CancellationError {
            return []
        } catch {
            // Fall through to local bounded traversal
        }
        return await Task.detached(priority: .utility) {
            search(root: root, query: trimmed)
        }.value
    }

    static func matchesSearchPattern(_ name: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if trimmed.contains("*") || trimmed.contains("?") {
            let normalizedName = name.precomposedStringWithCanonicalMapping
            let normalizedPattern = trimmed.precomposedStringWithCanonicalMapping
                .replacingOccurrences(of: "[", with: "\\[")
            return fnmatch(normalizedPattern, normalizedName, FNM_CASEFOLD) == 0
        }
        return name.localizedCaseInsensitiveContains(trimmed)
    }

    static func search(root: URL, query: String) -> [FileEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        guard !needle.isEmpty, resolvedRoot.path != "/" else { return [] }
        var hits: [FileEntry] = []
        guard let walker = fm.enumerator(at: resolvedRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var visited = 0
        let prefixCount = resolvedRoot.path.count
        while let item = walker.nextObject() as? URL {
            visited += 1
            if Task.isCancelled || visited > 4000 || hits.count >= 200 { break }
            let itemPath = item.resolvingSymlinksInPath().standardizedFileURL.path
            let depth = itemPath.hasPrefix(resolvedRoot.path)
                ? itemPath.dropFirst(prefixCount).split(separator: "/").count
                : 0
            if depth > 4 {
                walker.skipDescendants()
                continue
            }
            if skippedTraversalDirectories.contains(item.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            if matchesSearchPattern(item.lastPathComponent, query: needle) {
                let values = (try? item.resourceValues(forKeys: entryKeys))
                    ?? (try? item.resourceValues(forKeys: coreEntryKeys))
                if let values, let entry = makeEntry(item: item, values: values) {
                    hits.append(entry)
                }
            }
        }
        return hits
    }

    static func freeSpace(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        guard let capacity = values?.volumeAvailableCapacity else { return nil }
        return Int64(capacity)
    }

    static func isReadOnly(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return values?.volumeIsReadOnly ?? false
    }

    private static let packageSizeLock = NSLock()
    private static var packageSizeCache: [String: Int64] = [:]

    private static func packageSizeKey(for url: URL, modified: Date) -> String {
        "\(url.standardizedFileURL.path)|\(Int(modified.timeIntervalSinceReferenceDate))"
    }

    static func cachedPackageSize(for url: URL, modified: Date) -> Int64? {
        let key = packageSizeKey(for: url, modified: modified)
        packageSizeLock.lock()
        defer { packageSizeLock.unlock() }
        return packageSizeCache[key]
    }

    static func packageSize(at root: URL, modified: Date) throws -> Int64 {
        let key = packageSizeKey(for: root, modified: modified)
        packageSizeLock.lock()
        if let cached = packageSizeCache[key] {
            packageSizeLock.unlock()
            return cached
        }
        packageSizeLock.unlock()

        let metrics = try folderMetrics(at: root)
        packageSizeLock.lock()
        packageSizeCache[key] = metrics.totalBytes
        packageSizeLock.unlock()
        return metrics.totalBytes
    }

    static func folderMetrics(at root: URL) throws -> FolderMetrics {
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = fm.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileSizeKey, .fileSizeKey],
            options: []
        ) else {
            throw FileError.unreadable(root.path)
        }
        var totalBytes: Int64 = 0
        var count = 0
        for case let url as URL in enumerator {
            if count.isMultiple(of: 256) {
                try Task.checkCancellation()
            }
            count += 1
            if let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .totalFileSizeKey, .fileSizeKey]),
               values.isRegularFile == true {
                totalBytes += Int64(values.totalFileSize ?? values.fileSize ?? 0)
            }
        }
        return FolderMetrics(totalBytes: totalBytes, itemCount: count)
    }

    enum ChecksumAlgorithm: String, CaseIterable, Identifiable, Sendable {
        case md5 = "MD5"
        case sha1 = "SHA-1"
        case sha256 = "SHA-256"
        case sha512 = "SHA-512"

        var id: String { rawValue }
    }

    static func sha256(of url: URL) throws -> String {
        try checksum(of: url, algorithm: .sha256)
    }

    static func checksum(of url: URL, algorithm: ChecksumAlgorithm) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        switch algorithm {
        case .md5:
            var hasher = Insecure.MD5()
            try feedChunks(from: handle) { hasher.update(data: $0) }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        case .sha1:
            var hasher = Insecure.SHA1()
            try feedChunks(from: handle) { hasher.update(data: $0) }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        case .sha256:
            var hasher = SHA256()
            try feedChunks(from: handle) { hasher.update(data: $0) }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        case .sha512:
            var hasher = SHA512()
            try feedChunks(from: handle) { hasher.update(data: $0) }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    private static func feedChunks(from handle: FileHandle, update: (Data) -> Void) throws {
        var chunkIndex = 0
        while true {
            if chunkIndex.isMultiple(of: 16) {
                try Task.checkCancellation()
            }
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            update(chunk)
            chunkIndex += 1
        }
    }

    static func posixPermissions(of url: URL) -> UInt16? {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let number = attrs[.posixPermissions] as? NSNumber else { return nil }
        return number.uint16Value
    }

    static func setPosixPermissions(_ mode: UInt16, of url: URL) throws {
        try fm.setAttributes([.posixPermissions: NSNumber(value: mode)], ofItemAtPath: url.path)
    }

    static func isLocked(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable) ?? false
    }

    static func setLocked(_ locked: Bool, of url: URL) throws {
        var mutable = url
        var values = URLResourceValues()
        values.isUserImmutable = locked
        try mutable.setResourceValues(values)
    }

    static func uniqueName(in dir: URL, name: String) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        guard exists(dir.appendingPathComponent(name)) else { return name }
        var number = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            if !exists(dir.appendingPathComponent(candidate)) { return candidate }
            number += 1
        }
    }

    static func sameDirectory(_ first: URL, _ second: URL) -> Bool {
        first.resolvingSymlinksInPath().path == second.resolvingSymlinksInPath().path ||
        relationship(of: first, to: second) == .same
    }

    private static func sameItem(_ first: URL, _ second: URL) -> Bool {
        var firstStat = stat()
        var secondStat = stat()
        guard lstat(first.path, &firstStat) == 0, lstat(second.path, &secondStat) == 0 else {
            return false
        }
        return firstStat.st_dev == secondStat.st_dev && firstStat.st_ino == secondStat.st_ino
    }

    static func isInside(_ child: URL, of parent: URL) -> Bool {
        let c = child.standardizedFileURL.path
        let p = parent.standardizedFileURL.path
        return c == p || c.hasPrefix(p == "/" ? "/" : p + "/")
    }

    static func formatBytes(_ value: Int64) -> String {
        if value < 1000 { return "\(max(0, value)) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var size = Double(value)
        var index = -1
        repeat {
            size /= 1000
            index += 1
        } while size >= 1000 && index < units.count - 1
        let digits = size >= 10 ? 0 : 1
        return String(format: "%.\(digits)f %@", size, units[index])
    }
}
