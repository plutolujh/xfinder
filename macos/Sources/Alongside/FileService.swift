import Foundation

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
            .volumeNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeIsReadOnlyKey,
        ]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return VolumeInfo(
                url: url.standardizedFileURL,
                name: values?.volumeName ?? url.lastPathComponent,
                free: Int64(values?.volumeAvailableCapacity ?? 0),
                total: Int64(values?.volumeTotalCapacity ?? 0),
                readOnly: values?.volumeIsReadOnly ?? false
            )
        }
    }

    static func list(_ url: URL) throws -> [FileEntry] {
        let url = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw FileError.missing(url.lastPathComponent)
        }
        if !isDir.boolValue {
            throw FileError.notDirectory(url.path)
        }
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: url.path)
        } catch {
            throw FileError.unreadable(url.lastPathComponent)
        }
        return names.compactMap { entry(named: $0, in: url) }
    }

    static func entry(named name: String, in parent: URL) -> FileEntry? {
        let url = parent.appendingPathComponent(name)
        return entry(at: url)
    }

    static func entry(at url: URL) -> FileEntry? {
        let values = try? url.resourceValues(forKeys: [
            .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
            .localizedTypeDescriptionKey,
        ])
        let isLink = values?.isSymbolicLink ?? false
        var target: String?
        if isLink {
            target = try? fm.destinationOfSymbolicLink(atPath: url.path)
            if let target, !target.hasPrefix("/") {
                target = url.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL.path
            }
        }
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        return FileEntry(
            url: url.standardizedFileURL,
            name: url.lastPathComponent,
            isDirectory: isDirectory,
            isSymlink: isLink,
            targetPath: target,
            size: Int64(values?.fileSize ?? 0),
            modified: values?.contentModificationDate ?? .distantPast,
            kind: kindLabel(name: url.lastPathComponent, isDirectory: isDirectory, isLink: isLink, system: values?.localizedTypeDescription),
            hidden: url.lastPathComponent.hasPrefix(".")
        )
    }

    static func kindLabel(name: String, isDirectory: Bool, isLink: Bool, system: String?) -> String {
        if isLink && isDirectory { return "符号链接，文件夹" }
        if isLink { return "符号链接" }
        if isDirectory { return "文件夹" }
        if let system, !system.isEmpty { return system }
        return "文件"
    }

    static func resolveInput(_ raw: String, base: URL) throws -> URL {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("file://") {
            text = String(text.dropFirst("file://".count)).removingPercentEncoding ?? text
        }
        if text.count >= 2, let first = text.first, first == text.last, first == "\"" || first == "'" {
            text = String(text.dropFirst().dropLast())
        }
        text = text.replacingOccurrences(of: "\\ ", with: " ")
        if text.isEmpty { return base }
        if text.hasPrefix("~") {
            text = (text as NSString).expandingTildeInPath
        }
        let url: URL
        if text.hasPrefix("/") {
            url = URL(fileURLWithPath: text).standardizedFileURL
        } else {
            url = base.appendingPathComponent(text).standardizedFileURL
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw FileError.missing(url.lastPathComponent)
        }
        if isDir.boolValue { return url }
        return url.deletingLastPathComponent()
    }

    static func selectedFileIfAny(_ raw: String, base: URL) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("~") { text = (text as NSString).expandingTildeInPath }
        let url = text.hasPrefix("/") ? URL(fileURLWithPath: text) : base.appendingPathComponent(text)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return url.standardizedFileURL
    }

    static func breadcrumb(for url: URL) -> [(name: String, url: URL)] {
        let std = url.standardizedFileURL
        let home = self.home.standardizedFileURL
        let specials: [(URL, String)] = [
            (home.appendingPathComponent("Downloads"), "下载"),
            (home.appendingPathComponent("Documents"), "文稿"),
            (home.appendingPathComponent("Desktop"), "桌面"),
            (home, "家目录"),
        ]
        if let hit = specials.first(where: { std.path == $0.0.path || std.path.hasPrefix($0.0.path + "/") }) {
            var segs: [(String, URL)] = [(hit.1, hit.0)]
            let suffix = std.path.dropFirst(hit.0.path.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var current = hit.0
            if !suffix.isEmpty {
                for part in suffix.split(separator: "/") {
                    current = current.appendingPathComponent(String(part))
                    segs.append((String(part), current))
                }
            }
            return segs
        }
        var chain: [URL] = []
        var current = std
        while true {
            chain.append(current)
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return chain.reversed().map { item in
            (item.path == "/" ? "电脑" : item.lastPathComponent, item)
        }
    }

    static func siblings(of url: URL) -> [FileEntry] {
        let parent = url.deletingLastPathComponent()
        guard let entries = try? list(parent) else { return [] }
        return entries.filter(\.isDirectory).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func complete(prefix raw: String, base: URL) -> [URL] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("~") { text = (text as NSString).expandingTildeInPath }
        let expanded = text.hasPrefix("/") ? text : base.appendingPathComponent(text).path
        let dir: String
        let prefix: String
        if expanded.hasSuffix("/") {
            dir = expanded
            prefix = ""
        } else {
            dir = (expanded as NSString).deletingLastPathComponent
            prefix = (expanded as NSString).lastPathComponent
        }
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        return names
            .filter { prefix.isEmpty || $0.lowercased().hasPrefix(prefix.lowercased()) }
            .filter { prefix.hasPrefix(".") || !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .prefix(12)
            .map { URL(fileURLWithPath: dir).appendingPathComponent($0) }
    }

    static func conflicts(sources: [URL], dest: URL) -> [NameConflict] {
        sources.compactMap { source in
            let target = dest.appendingPathComponent(source.lastPathComponent)
            guard fm.fileExists(atPath: target.path) else { return nil }
            var isDir: ObjCBool = false
            fm.fileExists(atPath: source.path, isDirectory: &isDir)
            return NameConflict(source: source, destination: target, isDirectory: isDir.boolValue)
        }
    }

    static func transfer(op: TransferOp, sources: [URL], dest: URL, policy: ConflictPolicy) throws {
        let dest = dest.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dest.path, isDirectory: &isDir), isDir.boolValue else {
            throw FileError.notDirectory(dest.path)
        }
        for source in sources where isInside(dest, of: source) {
            throw FileError.insideItself
        }
        let found = conflicts(sources: sources, dest: dest)
        if !found.isEmpty && policy == .ask {
            throw FileError.conflict(found)
        }
        for source in sources {
            let name = source.lastPathComponent
            var target = dest.appendingPathComponent(name)
            if op == .move && source.deletingLastPathComponent().standardizedFileURL == dest {
                continue
            }
            if fm.fileExists(atPath: target.path) {
                switch policy {
                case .ask:
                    throw FileError.conflict(found)
                case .skip:
                    continue
                case .keep:
                    target = dest.appendingPathComponent(uniqueName(in: dest, name: name))
                case .merge:
                    var sourceIsDir: ObjCBool = false
                    var destIsDir: ObjCBool = false
                    fm.fileExists(atPath: source.path, isDirectory: &sourceIsDir)
                    fm.fileExists(atPath: target.path, isDirectory: &destIsDir)
                    if sourceIsDir.boolValue && destIsDir.boolValue {
                        let children = (try? fm.contentsOfDirectory(atPath: source.path)) ?? []
                        let childURLs = children.map { source.appendingPathComponent($0) }
                        try transfer(op: .copy, sources: childURLs, dest: target, policy: .keep)
                        if op == .move { try? fm.removeItem(at: source) }
                        continue
                    }
                    try? fm.removeItem(at: target)
                case .replace:
                    try fm.removeItem(at: target)
                }
            }
            if op == .move {
                do {
                    try fm.moveItem(at: source, to: target)
                } catch {
                    try fm.copyItem(at: source, to: target)
                    try fm.removeItem(at: source)
                }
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
        fm.createFile(atPath: url.path, contents: Data())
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
            if visited > 4000 || hits.count >= 200 { break }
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

    static func freeSpace(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }

    static func isReadOnly(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return values?.volumeIsReadOnly ?? false
    }

    static func uniqueName(in dir: URL, name: String) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        guard fm.fileExists(atPath: dir.appendingPathComponent(name).path) else { return name }
        var number = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            if !fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) { return candidate }
            number += 1
        }
    }

    static func isInside(_ child: URL, of parent: URL) -> Bool {
        let c = child.standardizedFileURL.path
        let p = parent.standardizedFileURL.path
        return c == p || c.hasPrefix(p + "/")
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
