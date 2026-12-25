import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DropStackStore: ObservableObject {
    static let defaultsKey = "xfinder.dropstack"

    @Published private(set) var items: [URL] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedPaths = defaults.stringArray(forKey: Self.defaultsKey) ?? []
        let fm = FileManager.default
        var seen = Set<String>()
        var loaded: [URL] = []
        for path in savedPaths {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard fm.fileExists(atPath: url.path), seen.insert(url.path).inserted else { continue }
            loaded.append(url)
        }
        self.items = loaded
    }

    func add(_ urls: [URL]) {
        let fm = FileManager.default
        var seen = Set(items.map(\.path))
        var changed = false
        for raw in urls where raw.isFileURL {
            let url = raw.standardizedFileURL
            guard fm.fileExists(atPath: url.path), seen.insert(url.path).inserted else { continue }
            items.append(url)
            changed = true
        }
        if changed { persist() }
    }

    func remove(_ url: URL) {
        let targetPath = url.standardizedFileURL.path
        let before = items.count
        items.removeAll { $0.standardizedFileURL.path == targetPath }
        if items.count != before { persist() }
    }

    func clear() {
        guard !items.isEmpty else { return }
        items.removeAll()
        persist()
    }

    func pruneMissing() {
        let fm = FileManager.default
        let filtered = items.filter { fm.fileExists(atPath: $0.path) }
        if filtered.count != items.count {
            items = filtered
            persist()
        }
    }

    private func persist() {
        defaults.set(items.map(\.path), forKey: Self.defaultsKey)
    }
}

@MainActor
struct DropStackBar: View {
    @ObservedObject var store: DropStackStore
    @ObservedObject private var prefs = AppPreferences.shared
    @EnvironmentObject private var model: WorkspaceModel
    @State private var isDropTargeted = false

    private let acceptedTypes: [UTType] = [
        .fileURL,
        WorkspaceModel.fileDrag,
        WorkspaceModel.directoryProxy,
    ]

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                Text("\(L("暂存篮")) (\(store.items.count))")
                    .font(.caption.weight(.semibold))
            }
            .fixedSize()

            if store.items.isEmpty {
                Text(L("拖入不同目录的文件到此处暂存，再批量复制、移动或打包"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.items, id: \.self) { url in
                            HStack(spacing: 5) {
                                Image(nsImage: FileIconCache.pathIcon(for: url.path))
                                    .resizable()
                                    .frame(width: 14, height: 14)
                                Text(url.lastPathComponent)
                                    .font(.caption)
                                    .lineLimit(1)
                                Button {
                                    store.remove(url)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(L("从暂存篮移除"))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                            .overlay(
                                Capsule().stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                            )
                            .help(url.path)
                            .onDrag { model.dragProvider(for: [url]) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 6) {
                Button(L("复制到当前栏")) {
                    model.transfer(op: .copy, sources: store.items, dest: model.current.url)
                }
                .disabled(store.items.isEmpty)
                Button(L("移动到当前栏")) {
                    model.transfer(op: .move, sources: store.items, dest: model.current.url)
                }
                .disabled(store.items.isEmpty)
                Button(L("压缩")) {
                    model.compressURLs(store.items, in: model.current.url)
                }
                .disabled(store.items.isEmpty)
                Button(L("清空")) {
                    store.clear()
                }
                .disabled(store.items.isEmpty)
                Button {
                    model.showDropStack = false
                    model.save()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help(L("隐藏暂存篮"))
            }
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Group {
                if let barColor = prefs.resolvedBarColor {
                    barColor
                } else {
                    Rectangle().fill(.bar)
                }
            }
        )
        .overlay(alignment: .top) { Divider() }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(1)
            }
        }
        .onDrop(of: acceptedTypes, isTargeted: $isDropTargeted) { providers in
            acceptDrop(providers)
        }
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        let valid = providers.filter { provider in
            acceptedTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
        }
        guard !valid.isEmpty else { return false }

        let group = DispatchGroup()
        let collected = DropStackCollector()

        for provider in valid {
            if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.fileDrag.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data) else { return }
                    collected.append(urls)
                }
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.directoryProxy.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.directoryProxy.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data) else { return }
                    collected.append(urls)
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    collected.append([url])
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collected.urls
            if !urls.isEmpty {
                store.add(urls)
            }
        }
        return true
    }
}

private final class DropStackCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []

    func append(_ urls: [URL]) {
        lock.lock()
        values.append(contentsOf: urls)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
