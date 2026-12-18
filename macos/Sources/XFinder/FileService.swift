import Foundation
import Dispatch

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
    var id: URL { url }
}

struct Place: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL
    var id: URL { url }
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
            ("家目录", home),
            ("桌面", home.appendingPathComponent("Desktop")),
            ("文稿", home.appendingPathComponent("Documents")),
            ("下载", home.appendingPathComponent("Downloads")),
            ("应用程序", URL(fileURLWithPath: "/Applications")),
        ]
        var places = pairs.map { Place(name: $0.0, url: $0.1.standardizedFileURL) }
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: cloud.path) {
            places.append(Place(name: "iCloud 云盘", url: cloud.standardizedFileURL))
        }
        return places
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeIsReadOnlyKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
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
                ejectable: values?.volumeIsEjectable == true || values?.volumeIsRemovable == true
            )
        }
    }

    private static let entryKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey,
        .contentModificationDateKey, .localizedTypeDescriptionKey, .isHiddenKey,
    ]
    private static let ioQueue = DispatchQueue(label: "app.xfinder.file-operations", qos: .userInitiated)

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
            throw FileError.unreadable(url.path)
        }
        var entries: [FileEntry] = []
        entries.reserveCapacity(urls.count)
        for item in urls {
            try Task.checkCancellation()
            if let entry = entry(at: item) { entries.append(entry) }
        }
        return entries
    }

    static func entry(at url: URL) -> FileEntry? {
        guard let values = try? url.resourceValues(forKeys: entryKeys) else { return nil }
        let isLink = values.isSymbolicLink ?? false
        let isAlias = values.isAliasFile ?? false
        var target: URL?
        if isLink, let path = try? fm.destinationOfSymbolicLink(atPath: url.path) {
            target = path.hasPrefix("/") ? URL(fileURLWithPath: path) : url.deletingLastPathComponent().appendingPathComponent(path)
        } else if isAlias {
            target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
        }
        var directory = values.isDirectory ?? false
        if let target {
            var resolvedDirectory: ObjCBool = false
            fm.fileExists(atPath: target.path, isDirectory: &resolvedDirectory)
            directory = resolvedDirectory.boolValue
        }
        return FileEntry(
            url: url.standardizedFileURL,
            name: url.lastPathComponent,
            isDirectory: directory,
            isSymlink: isLink,
            targetPath: target?.standardizedFileURL.path,
            size: Int64(values.fileSize ?? 0),
            modified: values.contentModificationDate ?? .distantPast,
            kind: isAlias ? "替身" : kindLabel(name: url.lastPathComponent, isDirectory: directory, isLink: isLink, system: values.localizedTypeDescription),
            hidden: values.isHidden == true || url.lastPathComponent.hasPrefix(".")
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

    static func transferInBackground(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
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

    static func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) throws {
        let dest = dest.resolvingSymlinksInPath()
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: dest.path, isDirectory: &directory), directory.boolValue else {
            throw FileError.notDirectory(dest.path)
        }
        let sources = sources.filter { op != .move || !sameDirectory($0.deletingLastPathComponent(), dest) }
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
                    try transfer(op: op, sources: children, dest: target, policy: .keep)
                    if op == .move { try fm.removeItem(at: source) }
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
                    continue
                }
            }
            if op == .move {
                try fm.moveItem(at: source, to: target)
            } else {
                try fm.copyItem(at: source, to: target)
            }
        }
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
        if dest.path != url.path && fm.fileExists(atPath: dest.path) {
            throw FileError.failed("已经有同名项目")
        }
        try fm.moveItem(at: url, to: dest)
        return dest
    }

    static func trash(_ urls: [URL]) throws {
        for url in urls {
            try fm.trashItem(at: url, resultingItemURL: nil)
        }
    }

    static func search(root: URL, query: String) -> [FileEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty, root.path != "/" else { return [] }
        let skip: Set<String> = [".git", "node_modules", "__pycache__", ".venv"]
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
            if skip.contains(item.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            if item.lastPathComponent.lowercased().contains(needle), let entry = entry(at: item) {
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

    private static func sameDirectory(_ first: URL, _ second: URL) -> Bool {
        first.resolvingSymlinksInPath().path == second.resolvingSymlinksInPath().path ||
        relationship(of: first, to: second) == .same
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
