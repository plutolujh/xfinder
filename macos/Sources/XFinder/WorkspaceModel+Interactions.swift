import AppKit
import Foundation
import UniformTypeIdentifiers

enum PreferredTerminalApp: String, CaseIterable, Identifiable, Sendable {
    static let defaultsKey = "xfinder.preferredTerminal"

    case terminal
    case iterm2
    case warp
    case ghostty

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .terminal: return "Terminal"
        case .iterm2: return "iTerm2"
        case .warp: return "Warp"
        case .ghostty: return "Ghostty"
        }
    }

    var bundleIdentifier: String? {
        switch self {
        case .terminal: return "com.apple.Terminal"
        case .iterm2: return "com.googlecode.iterm2"
        case .warp: return "dev.warp.Warp-Stable"
        case .ghostty: return "com.mitchellh.ghostty"
        }
    }

    var isInstalled: Bool {
        guard let bundleIdentifier else { return false }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
    }

    static var current: PreferredTerminalApp {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
                  let app = PreferredTerminalApp(rawValue: raw) else {
                return .terminal
            }
            return app
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }
}

@MainActor
enum FinderSound {
    enum Effect: String {
        case moveToTrash = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/move to trash.aif"
        case emptyTrash = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/empty trash.aif"
    }

    private static var cache: [Effect: NSSound] = [:]

    private static var isUIAudioEnabled: Bool {
        guard let value = UserDefaults(suiteName: "com.apple.systemsound")?.object(forKey: "com.apple.sound.uiaudio.enabled") as? NSNumber
            ?? UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? NSNumber else {
            return true
        }
        return value.boolValue
    }

    static func play(_ effect: Effect) {
        guard AppPreferences.shared.playTrashSound, isUIAudioEnabled else { return }
        let sound: NSSound?
        if let cached = cache[effect] {
            sound = cached
        } else if let loaded = NSSound(contentsOfFile: effect.rawValue, byReference: true) {
            cache[effect] = loaded
            sound = loaded
        } else {
            sound = nil
        }
        guard let sound else { return }
        sound.stop()
        sound.play()
    }
}

struct EncryptedZipRequest: Identifiable {
    let id = UUID()
    let urls: [URL]
    let directory: URL
}

extension WorkspaceModel {
    static let directoryProxy = UTType(exportedAs: "app.xfinder.directory-proxy")
    static let fileDrag = UTType(exportedAs: "app.xfinder.file-drag")
    static let sidebarFavoriteDrag = UTType(exportedAs: "app.xfinder.sidebar-favorite")
    static let sidebarSectionDrag = UTType(exportedAs: "app.xfinder.sidebar-section")

    func sidebarFavoriteProvider(for favorite: SidebarFavorite) -> NSItemProvider {
        let provider = NSItemProvider()
        let payload = Data(favorite.id.uuidString.utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.sidebarFavoriteDrag.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(payload, nil)
            return nil
        }
        return provider
    }

    func sidebarSectionProvider(for section: SidebarSection) -> NSItemProvider {
        let provider = NSItemProvider()
        do {
            let payload = try JSONEncoder().encode(section)
            provider.registerDataRepresentation(
                forTypeIdentifier: Self.sidebarSectionDrag.identifier,
                visibility: .ownProcess
            ) { completion in
                completion(payload, nil)
                return nil
            }
        } catch {
            show("无法拖动侧栏分组：" + error.localizedDescription)
        }
        return provider
    }

    func open(_ entry: FileEntry, in pane: PaneModel) {
        focus(pane)
        let url = entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url
        if entry.isDirectory {
            pane.navigate(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func openSelected() {
        guard current.renaming == nil else { return }
        guard let entry = current.selectedEntries.first else { return }
        open(entry, in: current)
    }

    func applications(for url: URL) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: url)
            .sorted { $0.deletingPathExtension().lastPathComponent.localizedStandardCompare($1.deletingPathExtension().lastPathComponent) == .orderedAscending }
    }

    func open(_ urls: [URL], withApplication appURL: URL) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config) { [weak self] _, error in
            if let error {
                Task { @MainActor [weak self] in
                    self?.show("无法打开：" + error.localizedDescription)
                }
            }
        }
    }

    func openInPreferredEditor(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let editor = AppPreferences.shared.preferredEditor
        if let appURL = editor.installedAppURL {
            open(urls, withApplication: appURL)
        } else {
            for url in urls {
                NSWorkspace.shared.open(url)
            }
            show(L("未检测到 \(editor.displayName)，已使用默认应用打开", "\(editor.displayName) not installed; opened with default app"))
        }
    }

    func duplicateSelection() {
        let urls = current.selectedEntries.map(\.url)
        duplicateURLs(urls, selectInPane: true)
    }

    func duplicateURLs(_ urls: [URL], selectInPane: Bool = true) {
        guard !urls.isEmpty else { show("先选择文件"); return }
        let targetPane = current
        Task {
            do {
                let created = try await Task.detached(priority: .userInitiated) {
                    try FileService.duplicate(urls)
                }.value
                undoStack.record(.create(created), label: "复制副本")
                notifyDirectories(created.map { $0.deletingLastPathComponent() })
                if selectInPane {
                    targetPane.selection = Set(created)
                }
                show("已创建副本")
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func makeSymlinkSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        let targetPane = current
        Task {
            do {
                let created = try await Task.detached(priority: .userInitiated) {
                    try urls.map { try FileService.makeSymlink(for: $0) }
                }.value
                undoStack.record(.create(created), label: "制作替身")
                notifyDirectories(created.map { $0.deletingLastPathComponent() })
                targetPane.selection = Set(created)
                show("已制作替身")
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func compressSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        let firstParent = urls[0].deletingLastPathComponent().standardizedFileURL
        let allShareParent = urls.allSatisfy {
            FileService.sameDirectory($0.deletingLastPathComponent(), firstParent)
        }
        let targetDirectory = allShareParent ? firstParent : current.url
        compressURLs(urls, in: targetDirectory)
    }

    func compressURLs(_ urls: [URL], in directory: URL) {
        guard !urls.isEmpty else { show("先选择文件"); return }
        let targetPane = current
        transferLabel = "正在压缩 \(urls.count) 项…"
        let logID = ActivityLogStore.shared.log(
            category: .archive,
            title: "压缩 \(urls.count) 项",
            detail: "目录：\(directory.path)",
            status: .running
        )
        Task {
            defer { transferLabel = nil }
            do {
                let archive = try await FileService.compress(urls, in: directory)
                ActivityLogStore.shared.update(id: logID, status: .success, detail: archive.path)
                notifyDirectories([directory, targetPane.url])
                targetPane.selection = [archive]
                show(L("已压缩为 \(archive.lastPathComponent)", "Compressed to \(archive.lastPathComponent)"))
            } catch {
                ActivityLogStore.shared.update(id: logID, status: .failed, detail: error.localizedDescription)
                show(error.localizedDescription)
            }
        }
    }

    func requestEncryptedCompressSelection() {
        let urls = current.selectedEntries.map(\.url)
        guard !urls.isEmpty else { show("先选择文件"); return }
        let firstParent = urls[0].deletingLastPathComponent().standardizedFileURL
        let allShareParent = urls.allSatisfy {
            FileService.sameDirectory($0.deletingLastPathComponent(), firstParent)
        }
        let targetDirectory = allShareParent ? firstParent : current.url
        encryptedZipRequest = EncryptedZipRequest(urls: urls, directory: targetDirectory)
    }

    func compressWithPassword(_ urls: [URL], in directory: URL, password: String) {
        guard !urls.isEmpty else { show("先选择文件"); return }
        let targetPane = current
        transferLabel = "正在加密压缩 \(urls.count) 项…"
        let logID = ActivityLogStore.shared.log(
            category: .archive,
            title: "加密压缩 \(urls.count) 项",
            detail: "目录：\(directory.path)",
            status: .running
        )
        Task {
            defer { transferLabel = nil }
            do {
                let archive = try await FileService.compressWithPassword(urls, in: directory, password: password)
                ActivityLogStore.shared.update(id: logID, status: .success, detail: archive.path)
                notifyDirectories([directory, targetPane.url])
                targetPane.selection = [archive]
                show(L("已加密压缩为 \(archive.lastPathComponent)", "Encrypted archive: \(archive.lastPathComponent)"))
            } catch {
                ActivityLogStore.shared.update(id: logID, status: .failed, detail: error.localizedDescription)
                show(error.localizedDescription)
            }
        }
    }

    func extractArchive(_ url: URL) {
        let directory = url.deletingLastPathComponent()
        let targetPane = current
        transferLabel = "正在解压 \(url.lastPathComponent)…"
        let logID = ActivityLogStore.shared.log(
            category: .archive,
            title: "解压 \(url.lastPathComponent)",
            detail: url.path,
            status: .running
        )
        Task {
            defer { transferLabel = nil }
            do {
                let folder = try await FileService.extract(url)
                ActivityLogStore.shared.update(id: logID, status: .success, detail: folder.path)
                notifyDirectories([directory])
                targetPane.selection = [folder]
                show(L("已解压到 \(folder.lastPathComponent)", "Extracted to \(folder.lastPathComponent)"))
            } catch {
                ActivityLogStore.shared.update(id: logID, status: .failed, detail: error.localizedDescription)
                show(error.localizedDescription)
            }
        }
    }

    func toggleQuickTag(_ color: TagColor, on urls: [URL]? = nil) {
        let targets = urls ?? current.selectedEntries.map(\.url)
        guard !targets.isEmpty else { show("先选择文件"); return }
        let tagName = FileService.preferredTagName(for: color)
        let tag = FinderTag(name: tagName, color: color)
        let folders = targets.map { $0.deletingLastPathComponent() }
        Task {
            do {
                try await FileService.toggleTag(tag, on: targets)
                notifyDirectories(folders)
                refreshPlaces()
                show(L("已更新「\(tagName)」标签", "Updated \(tagName) tag"))
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func openTerminal(at url: URL) {
        let preferred = PreferredTerminalApp.current
        if let bundleID = preferred.bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { [weak self] _, error in
                if let error {
                    Task { @MainActor [weak self] in
                        self?.show(L("无法打开 \(preferred.displayName)：\(error.localizedDescription)", "Could not open \(preferred.displayName): \(error.localizedDescription)"))
                    }
                }
            }
            return
        }

        let quoted = "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let cmd = "cd " + quoted
        cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        show(L("已复制 cd 命令", "Copied cd command"))
    }

    func fileProvider(for entry: FileEntry, in pane: PaneModel) -> NSItemProvider {
        let urls = pane.selection.contains(entry.url) ? pane.selectedEntries.map(\.url) : [entry.url]
        return dragProvider(urls, type: Self.fileDrag)
    }

    func proxyProvider(for url: URL) -> NSItemProvider {
        dragProvider([url], type: Self.directoryProxy)
    }

    func dragProvider(for urls: [URL]) -> NSItemProvider {
        dragProvider(urls, type: Self.fileDrag)
    }

    private func dragProvider(_ urls: [URL], type: UTType) -> NSItemProvider {
        guard let first = urls.first else { return NSItemProvider() }
        let provider = NSItemProvider(object: first as NSURL)
        if let data = try? JSONEncoder().encode(urls) {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
                completion(data, nil)
                return nil
            }
        }
        return provider
    }

    private static let filePromiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "app.xfinder.filePromiseQueue"
        q.qualityOfService = .userInitiated
        return q
    }()

    static let acceptedDropTypes: [UTType] = {
        var types: [UTType] = [.fileURL, fileDrag, directoryProxy]
        for raw in NSFilePromiseReceiver.readableDraggedTypes {
            if let ut = UTType(raw), !types.contains(ut) {
                types.append(ut)
            }
        }
        return types
    }()

    func receiveFilePromises(_ receivers: [NSFilePromiseReceiver], into dest: URL) {
        guard !receivers.isEmpty else { return }
        let expectedTotal = receivers.reduce(0) { $0 + max(1, $1.fileNames.count) }
        var remaining = expectedTotal
        var receivedURLs: [URL] = []
        var firstError: Error?

        transferLabel = expectedTotal > 1
            ? L("正在接收 \(expectedTotal) 个文件…", "Receiving \(expectedTotal) files…")
            : L("正在接收文件…", "Receiving file…")

        for receiver in receivers {
            receiver.receivePromisedFiles(atDestination: dest, options: [:], operationQueue: Self.filePromiseQueue) { [weak self] fileURL, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error {
                        if firstError == nil { firstError = error }
                    } else {
                        receivedURLs.append(fileURL)
                    }
                    remaining = max(0, remaining - 1)
                    let done = expectedTotal - remaining
                    if expectedTotal > 1 && remaining > 0 {
                        self.transferLabel = L("正在接收文件 \(done)/\(expectedTotal)…", "Receiving files \(done)/\(expectedTotal)…")
                    }
                    self.reloadAffected([dest])
                    if remaining == 0 {
                        self.transferLabel = nil
                        if !receivedURLs.isEmpty, FileService.sameDirectory(self.current.url, dest) {
                            self.current.selection = Set(receivedURLs.map(\.standardizedFileURL))
                        }
                        if let firstError, receivedURLs.isEmpty {
                            self.show(L("接收文件失败：\(firstError.localizedDescription)", "Failed to receive files: \(firstError.localizedDescription)"))
                        }
                    }
                }
            }
        }
    }

    func acceptDrop(_ providers: [NSItemProvider], pane: PaneModel, into destination: URL? = nil) {
        guard let provider = providers.first else { return }
        let isProxy = provider.hasItemConformingToTypeIdentifier(Self.directoryProxy.identifier)
        let isInternal = provider.hasItemConformingToTypeIdentifier(Self.fileDrag.identifier)
        let dest = destination ?? pane.url
        if isProxy || isInternal {
            let type = isProxy ? Self.directoryProxy : Self.fileDrag
            let op: TransferOp = NSEvent.modifierFlags.contains(.option) ? .copy : .move
            let group = DispatchGroup()
            let results = DroppedURLs()
            for item in providers where item.hasItemConformingToTypeIdentifier(type.identifier) {
                group.enter()
                item.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data) else { return }
                    urls.forEach(results.append)
                }
            }
            group.notify(queue: .main) { [weak self, weak pane] in
                guard let self, let pane, self.panes.contains(where: { $0.id == pane.id }) else { return }
                var seen = Set<URL>()
                let urls = results.urls.filter { seen.insert($0.standardizedFileURL).inserted }
                guard !urls.isEmpty else { return }
                if isProxy, destination == nil, let first = urls.first {
                    self.focus(pane)
                    pane.navigate(first)
                } else {
                    self.transfer(op: op, sources: urls, dest: dest)
                }
            }
            return
        }

        let fileURLProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileURLProviders.isEmpty {
            let group = DispatchGroup()
            let results = DroppedURLs()
            for provider in fileURLProviders {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    results.append(url)
                }
            }
            group.notify(queue: .main) { [weak self] in
                self?.transfer(op: .copy, sources: results.urls, dest: dest)
            }
            return
        }

        // Fallback for remote / promised files (e.g. Universal Control, Screen Sharing, Mail, Photos).
        let promiseMetadataIDs = Set(NSFilePromiseReceiver.readableDraggedTypes)
        let group = DispatchGroup()
        let received = DroppedURLs()
        var startedAny = false
        for provider in providers {
            let loadType = provider.registeredTypeIdentifiers.first { !promiseMetadataIDs.contains($0) }
                ?? UTType.item.identifier
            startedAny = true
            group.enter()
            provider.loadFileRepresentation(forTypeIdentifier: loadType) { tempURL, _ in
                defer { group.leave() }
                guard let tempURL else { return }
                let uniqueName = FileService.uniqueName(in: dest, name: tempURL.lastPathComponent)
                let target = dest.appendingPathComponent(uniqueName)
                if (try? FileManager.default.copyItem(at: tempURL, to: target)) != nil {
                    received.append(target)
                }
            }
        }
        guard startedAny else { return }
        transferLabel = L("正在接收文件…", "Receiving files…")
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.transferLabel = nil
            let urls = received.urls
            if !urls.isEmpty {
                self.reloadAffected([dest])
                if FileService.sameDirectory(self.current.url, dest) {
                    self.current.selection = Set(urls.map(\.standardizedFileURL))
                }
            }
        }
    }
}

private final class DroppedURLs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        values.append(url)
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
