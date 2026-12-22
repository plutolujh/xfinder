import Foundation
import Dispatch
import Darwin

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

struct FileEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let targetPath: String?
    let size: Int64
    let modified: Date
    let kind: String
    let hidden: Bool

    var id: URL { url }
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
        case .iCloudDrive: "iCloud 云盘"
        case .home: "家目录"
        case .disk: "Macintosh HD"
        case .airDrop: "隔空投送"
        case .network: "网络"
        case .trash: "废纸篓"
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
    let notice: String?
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
            name = parts.joined(separator: "\n")
            color = .gray
        }
    }

    var resourceName: String {
        "\(name)\n\(color.finderLabelNumber)"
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
    let failed: [(url: URL, error: Error)]
}

struct NameConflict: Identifiable, Hashable, Sendable {
    let source: URL
    let destination: URL
    let isDirectory: Bool
    var id: String { destination.path }
    var name: String { source.lastPathComponent }
}

enum FileError: LocalizedError {
    case missing(String)
    case notDirectory(String)
    case unreadable(String)
    case insideItself
    case conflict([NameConflict])
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missing(let name): return "找不到 \(name)"
        case .notDirectory: return "这是文件，不是文件夹"
        case .unreadable(let name): return "没有权限查看 \(name)"
        case .insideItself: return "不能把文件夹放进它自己里面"
        case .conflict: return "已有同名项目"
        case .failed(let message): return message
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

    private static let entryKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey,
        .contentModificationDateKey, .localizedTypeDescriptionKey, .isHiddenKey,
    ]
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

    /// Reads indexed Finder tags and falls back to common folders only if Spotlight fails or returns empty.
    static func tagGroups() async -> TagGroupsResult {
        do {
            let indexedNames = try await SpotlightTagQuery.allTagResources()
            if !shouldScanTagFallback(spotlightSucceeded: true, spotlightResultCount: indexedNames.count) {
                return TagGroupsResult(groups: tagGroups(from: indexedNames), notice: nil)
            }
            let localNames = await Task.detached(priority: .utility) {
                fallbackTagResources()
            }.value
            return TagGroupsResult(groups: tagGroups(from: indexedNames + localNames), notice: nil)
        } catch is CancellationError {
            return TagGroupsResult(groups: [], notice: nil)
        } catch {
            let localNames = await Task.detached(priority: .utility) {
                fallbackTagResources()
            }.value
            return TagGroupsResult(
                groups: tagGroups(from: localNames),
                notice: "Spotlight 标签查询失败，仅显示常用位置的标签补充结果：\(error.localizedDescription)"
            )
        }
    }

    static func tagGroups(from resourceNames: [String]) -> [TagGroup] {
        var groups: [String: TagGroup] = [:]
        for resourceName in resourceNames {
            let tag = FinderTag(resourceName: resourceName)
            groups[resourceName] = TagGroup(name: tag.name, color: tag.color, resourceName: resourceName)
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

    static func tagResourceNames(for url: URL, fallback: [String]) -> [String] {
        let attribute = "com.apple.metadata:_kMDItemUserTags"
        let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return fallback }
        var data = Data(count: size)
        let readSize = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, attribute, buffer.baseAddress, size, 0, XATTR_NOFOLLOW)
        }
        guard readSize == size,
              let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else {
            return fallback
        }
        return names
    }

    static func taggedItems(_ tag: TagGroup) async -> TaggedItems {
        let roots = [home.appendingPathComponent("Desktop"),
                     home.appendingPathComponent("Documents"),
                     home.appendingPathComponent("Downloads"),
                     home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")]
        let keys = entryKeys.union([.tagNamesKey])
        var entries: [FileEntry] = []
        var seen = Set<String>()
        var truncated = false
        var notice: String?
        var spotlightSucceeded = false

        do {
            let indexedURLs = try await SpotlightTagQuery.taggedURLs(named: tag.name)
            spotlightSucceeded = true
            for item in indexedURLs {
                if Task.isCancelled { return TaggedItems(entries: entries, truncated: truncated, notice: nil) }
                guard seen.insert(item.path).inserted,
                      let values = try? item.resourceValues(forKeys: keys),
                      let names = values.tagNames,
                      tagResourceNames(for: item, fallback: names)
                        .contains(where: { FinderTag(resourceName: $0).name == tag.name }),
                      let entry = makeEntry(item: item, values: values) else { continue }
                entries.append(entry)
            }
        } catch is CancellationError {
            return TaggedItems(entries: entries, truncated: truncated, notice: nil)
        } catch {
            notice = "Spotlight 标签搜索失败，仅显示常用位置的补充结果：\(error.localizedDescription)"
        }

        guard shouldScanTagFallback(spotlightSucceeded: spotlightSucceeded, spotlightResultCount: entries.count) else {
            return TaggedItems(entries: entries, truncated: truncated, notice: notice)
        }

        for root in roots {
            guard !Task.isCancelled,
                  let walker = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var visited = 0
            while let item = walker.nextObject() as? URL {
                if Task.isCancelled { return TaggedItems(entries: entries, truncated: truncated, notice: notice) }
                if skippedTraversalDirectories.contains(item.lastPathComponent) {
                    walker.skipDescendants()
                    continue
                }
                visited += 1
                if visited > 5_000 {
                    truncated = true
                    break
                }
                let path = item.standardizedFileURL.path
                guard seen.insert(path).inserted,
                      let values = try? item.resourceValues(forKeys: keys),
                      let names = values.tagNames,
                      names.contains(where: { FinderTag(resourceName: $0).name == tag.name }),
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
        for item in urls {
            try Task.checkCancellation()
            // values 已在 contentsOfDirectory 调用时预取，直接用
            guard let values = try? item.resourceValues(forKeys: entryKeys) else { continue }
            let isLink = values.isSymbolicLink ?? false
            let isAlias = values.isAliasFile ?? false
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
            }
            entries.append(FileEntry(
                url: item.standardizedFileURL,
                name: item.lastPathComponent,
                isDirectory: directory,
                isSymlink: isLink,
                targetPath: target?.standardizedFileURL.path,
                size: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast,
                kind: isAlias ? "替身" : kindLabel(name: item.lastPathComponent, isDirectory: directory, isLink: isLink, system: values.localizedTypeDescription),
                hidden: values.isHidden == true || item.lastPathComponent.hasPrefix(".")
            ))
        }
        return entries
    }

    // 供 search 等仍需逐项构建的场景复用
    private static func makeEntry(item: URL, values: URLResourceValues) -> FileEntry? {
        let isLink = values.isSymbolicLink ?? false
        let isAlias = values.isAliasFile ?? false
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
        }
        return FileEntry(
            url: item.standardizedFileURL,
            name: item.lastPathComponent,
            isDirectory: directory,
            isSymlink: isLink,
            targetPath: target?.standardizedFileURL.path,
            size: Int64(values.fileSize ?? 0),
            modified: values.contentModificationDate ?? .distantPast,
            kind: isAlias ? "替身" : kindLabel(name: item.lastPathComponent, isDirectory: directory, isLink: isLink, system: values.localizedTypeDescription),
            hidden: values.isHidden == true || item.lastPathComponent.hasPrefix(".")
        )
    }

    static func kindLabel(name: String, isDirectory: Bool, isLink: Bool, system: String?) -> String {
        if isLink && isDirectory { return "符号链接，文件夹" }
        if isLink { return "符号链接" }
        if isDirectory { return "文件夹" }
        if let system, !system.isEmpty { return system }
        return "文件"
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

    static func transferInBackground(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) async throws -> Bool {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
            ioQueue.async {
                continuation.resume(with: Result { try transfer(op: op, sources: sources, dest: dest, policy: policy) })
            }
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
    static func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) throws -> Bool {
        let dest = dest.resolvingSymlinksInPath()
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: dest.path, isDirectory: &directory), directory.boolValue else {
            throw FileError.notDirectory(dest.path)
        }
        let sources = sources.filter { op != .move || !sameDirectory($0.deletingLastPathComponent(), dest) }
        guard !sources.isEmpty else { return false }
        let caseSensitive = (try? dest.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) ?? false
        var names: Set<String> = []
        var collisions: [NameConflict] = []
        for source in sources {
            guard exists(source) else { throw FileError.missing(source.path) }
            if isRegularDirectory(source) {
                let sourceDirectory = source.resolvingSymlinksInPath()
                let relation = relationship(of: sourceDirectory, to: dest)
                if relation != .other || isInside(dest, of: sourceDirectory) { throw FileError.insideItself }
            }
            let name = source.lastPathComponent
            let target = dest.appendingPathComponent(name)
            if !names.insert(caseSensitive ? name : name.lowercased()).inserted || exists(target) {
                collisions.append(NameConflict(source: source, destination: target, isDirectory: isRegularDirectory(source) && isRegularDirectory(target)))
            }
        }
        if policy == .ask, !collisions.isEmpty { throw FileError.conflict(collisions) }

        var didTransfer = false
        for source in sources {
            let name = source.lastPathComponent
            var target = dest.appendingPathComponent(name)
            if exists(target) {
                switch policy {
                case .ask:
                    throw FileError.conflict([NameConflict(source: source, destination: target, isDirectory: isRegularDirectory(source) && isRegularDirectory(target))])
                case .skip:
                    continue
                case .keep:
                    target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
                case .merge:
                    guard isRegularDirectory(source), isRegularDirectory(target),
                          !sameDirectory(source, target) else {
                        continue
                    }
                    let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                    let mergedChildren = try transfer(op: op, sources: children, dest: target, policy: .keep)
                    if op == .move {
                        try fm.removeItem(at: source)
                        didTransfer = true
                    } else {
                        didTransfer = didTransfer || mergedChildren
                    }
                    continue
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
            if op == .move {
                try fm.moveItem(at: source, to: target)
            } else {
                try fm.copyItem(at: source, to: target)
            }
            didTransfer = true
        }
        return didTransfer
    }

    static func createFolder(in parent: URL) throws -> URL {
        let name = uniqueName(in: parent, name: "未命名文件夹")
        let url = parent.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    static func createFile(in parent: URL) throws -> URL {
        let name = uniqueName(in: parent, name: "未命名.txt")
        let url = parent.appendingPathComponent(name)
        try Data().write(to: url, options: [.withoutOverwriting])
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
        var failed: [(url: URL, error: Error)] = []
        for url in urls {
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
                trashed.append(url)
            } catch {
                failed.append((url: url, error: error))
            }
        }
        return TrashResult(trashed: trashed, failed: failed)
    }

    static func search(root: URL, query: String) -> [FileEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty, root.path != "/" else { return [] }
        var hits: [FileEntry] = []
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var visited = 0
        while let item = walker.nextObject() as? URL {
            visited += 1
            if Task.isCancelled || visited > 4000 || hits.count >= 200 { break }
            let depth = item.path.dropFirst(root.path.count).split(separator: "/").count
            if depth > 4 {
                walker.skipDescendants()
                continue
            }
            if skippedTraversalDirectories.contains(item.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            if item.lastPathComponent.lowercased().contains(needle),
               let values = try? item.resourceValues(forKeys: entryKeys),
               let entry = makeEntry(item: item, values: values) {
                hits.append(entry)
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
        if value < 1024 { return "\(value) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var size = Double(value)
        var index = -1
        repeat {
            size /= 1024
            index += 1
        } while size >= 1024 && index < units.count - 1
        let digits = size >= 10 ? 0 : 1
        return String(format: "%.\(digits)f %@", size, units[index])
    }
}
