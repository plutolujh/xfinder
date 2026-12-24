import AppKit
import CryptoKit
import SwiftUI

struct DuplicateFileItem: Identifiable, Equatable, Sendable {
    var id: URL { url }
    let url: URL
    let modified: Date
}

struct DuplicateGroup: Identifiable, Equatable, Sendable {
    var id: String { sha256 }
    let sha256: String
    let fileSize: Int64
    let items: [DuplicateFileItem]

    var reclaimableBytes: Int64 {
        fileSize * Int64(max(0, items.count - 1))
    }
}

struct DuplicateScanReport: Equatable, Sendable {
    let root: URL
    let scannedFiles: Int
    let groups: [DuplicateGroup]

    var totalReclaimableBytes: Int64 {
        groups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
    }
}

struct DuplicateScanRequest: Identifiable {
    let id = UUID()
    let root: URL
}

enum DuplicateScanner {
    private static let skippedDirs: Set<String> = [".git", "node_modules", "__pycache__", ".venv", ".build", ".Trash"]

    /// Three-stage fast duplicate scan:
    /// 1) Group regular files by byte size (eliminates all unique-size files in O(N)).
    /// 2) Group same-size candidates by first-4KB partial SHA-256.
    /// 3) Compute full SHA-256 only for remaining collisions.
    static func scan(root: URL, minSize: Int64 = 1) throws -> DuplicateScanReport {
        let fm = FileManager.default
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
            .fileSizeKey, .contentModificationDateKey,
        ]
        guard let enumerator = fm.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) else {
            throw FileError.unreadable(root.path)
        }

        // Stage 1: Group by file size
        var bySize: [Int64: [DuplicateFileItem]] = [:]
        var scannedFiles = 0
        var counter = 0

        while let next = enumerator.nextObject() as? URL {
            counter += 1
            if counter.isMultiple(of: 256) { try Task.checkCancellation() }
            if skippedDirs.contains(next.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? next.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            guard values.isRegularFile == true, values.isDirectory != true else { continue }
            let size = Int64(values.fileSize ?? 0)
            guard size >= minSize else { continue }
            scannedFiles += 1
            let item = DuplicateFileItem(
                url: next.standardizedFileURL,
                modified: values.contentModificationDate ?? .distantPast
            )
            bySize[size, default: []].append(item)
        }

        // Stage 2: Partial 4KB hash for same-size buckets
        var partialCandidates: [(size: Int64, items: [DuplicateFileItem])] = []
        for (size, items) in bySize where items.count >= 2 {
            try Task.checkCancellation()
            var byPrefix: [String: [DuplicateFileItem]] = [:]
            for item in items {
                guard let prefixHash = partialSHA256(of: item.url, limit: 4096) else { continue }
                byPrefix[prefixHash, default: []].append(item)
            }
            for (_, bucket) in byPrefix where bucket.count >= 2 {
                partialCandidates.append((size: size, items: bucket))
            }
        }

        // Stage 3: Full SHA-256 verification
        var groups: [DuplicateGroup] = []
        for candidate in partialCandidates {
            try Task.checkCancellation()
            var byFullHash: [String: [DuplicateFileItem]] = [:]
            for item in candidate.items {
                guard let digest = try? FileService.sha256(of: item.url) else { continue }
                byFullHash[digest, default: []].append(item)
            }
            for (digest, matched) in byFullHash where matched.count >= 2 {
                let ordered = matched.sorted { a, b in
                    if a.modified != b.modified { return a.modified > b.modified }
                    return a.url.path.localizedStandardCompare(b.url.path) == .orderedAscending
                }
                groups.append(DuplicateGroup(sha256: digest, fileSize: candidate.size, items: ordered))
            }
        }

        groups.sort { a, b in
            if a.reclaimableBytes != b.reclaimableBytes { return a.reclaimableBytes > b.reclaimableBytes }
            return a.fileSize > b.fileSize
        }

        return DuplicateScanReport(root: resolvedRoot, scannedFiles: scannedFiles, groups: groups)
    }

    private static func partialSHA256(of url: URL, limit: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: limit)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
struct DuplicateFinderSheet: View {
    let root: URL
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var report: DuplicateScanReport?
    @State private var selectedForTrash: Set<URL> = []
    @State private var minSizeThreshold: Int64 = 1
    @State private var scanning = false
    @State private var error: String?
    @State private var scanTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc.fill").foregroundStyle(Color.accentColor)
                Text(L("重复文件查找", "Duplicate File Finder")).font(.headline)
                Spacer()
                if scanning { ProgressView().controlSize(.small) }
                Button(L("重新扫描")) { startScan() }.disabled(scanning)
                Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                FullPath(text: root.path)
                if let report {
                    Text(L(
                        "扫描 \(report.scannedFiles) 个文件 · \(report.groups.count) 组重复 · 可释放 \(FileService.formatBytes(report.totalReclaimableBytes))",
                        "\(report.scannedFiles) files · \(report.groups.count) groups · \(FileService.formatBytes(report.totalReclaimableBytes)) reclaimable"
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
            }

            if let report, !report.groups.isEmpty {
                HStack(spacing: 8) {
                    Button(L("智能勾选（保留最新）", "Auto-Select (Keep Newest)")) {
                        selectKeeping(newest: true)
                    }
                    Button(L("智能勾选（保留最早）", "Auto-Select (Keep Oldest)")) {
                        selectKeeping(newest: false)
                    }
                    Button(L("取消全选", "Clear Selection")) {
                        selectedForTrash.removeAll()
                    }
                    .disabled(selectedForTrash.isEmpty)
                    Spacer()
                    Picker(L("体积", "Min Size"), selection: $minSizeThreshold) {
                        Text(L("全部", "All")).tag(Int64(1))
                        Text("> 1 MB").tag(Int64(1_000_000))
                        Text("> 10 MB").tag(Int64(10_000_000))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
                .controlSize(.small)
            }

            Divider()

            if scanning && report == nil {
                ProgressView(L("正在三阶段哈希查重…", "Scanning for duplicate files…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                VStack(spacing: 8) {
                    Text(error).foregroundStyle(.red)
                    Button(L("重试")) { startScan() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report, report.groups.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.green)
                    Text(L("未发现重复文件", "No duplicate files found"))
                        .font(.headline)
                    Text(L("共检查了 \(report.scannedFiles) 个文件。", "Checked \(report.scannedFiles) files."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                let visibleGroups = report.groups.filter { $0.fileSize >= minSizeThreshold }
                if visibleGroups.isEmpty {
                    VStack(spacing: 6) {
                        Text(L("当前体积筛选下没有重复文件", "No duplicate groups match this size filter"))
                            .font(.subheadline.weight(.medium))
                        Button(L("显示全部", "Show All")) { minSizeThreshold = 1 }
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(visibleGroups) { group in
                            let allSelectedInGroup = !group.items.isEmpty && group.items.allSatisfy { selectedForTrash.contains($0.url) }
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    if let firstURL = group.items.first?.url {
                                        Image(nsImage: FileIconCache.pathIcon(for: firstURL.path))
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 16, height: 16)
                                    }
                                    Text(group.items.first?.url.lastPathComponent ?? "")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(L("\(group.items.count) 份 · 每份 \(FileService.formatBytes(group.fileSize))", "\(group.items.count) copies · \(FileService.formatBytes(group.fileSize)) each"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if allSelectedInGroup {
                                        Label(L("将删除全部副本！", "All copies selected!"), systemImage: "exclamationmark.triangle.fill")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.red)
                                    } else {
                                        Text(L("可省 \(FileService.formatBytes(group.reclaimableBytes))", "Save \(FileService.formatBytes(group.reclaimableBytes))"))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Color.orange)
                                    }
                                }

                                ForEach(group.items) { item in
                                    let isMarked = selectedForTrash.contains(item.url)
                                    HStack(spacing: 8) {
                                        Toggle("", isOn: Binding(
                                            get: { isMarked },
                                            set: { checked in
                                                if checked { selectedForTrash.insert(item.url) }
                                                else { selectedForTrash.remove(item.url) }
                                            }
                                        ))
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)
                                        .controlSize(.small)

                                        Text(relativePath(of: item.url))
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .help(item.url.path)

                                        Text(item.modified.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)

                                        Button(L("定位", "Reveal")) {
                                            model.reveal(item.url)
                                            dismiss()
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.caption)
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(allSelectedInGroup ? Color.red.opacity(0.65) : Color.clear, lineWidth: 1)
                            )
                        }
                    }
                }
                }
            }

            HStack {
                let selectedBytes = computeSelectedBytes()
                if !selectedForTrash.isEmpty {
                    Text(L(
                        "已选 \(selectedForTrash.count) 项 · 将释放 \(FileService.formatBytes(selectedBytes))",
                        "\(selectedForTrash.count) selected · \(FileService.formatBytes(selectedBytes))"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("移到废纸篓（可撤销）", "Move Selected to Trash")) {
                    trashSelected()
                }
                .disabled(selectedForTrash.isEmpty || scanning)
            }
        }
        .padding(16)
        .frame(width: 700, height: 500)
        .onAppear { startScan() }
        .onDisappear { scanTask?.cancel() }
    }

    private func relativePath(of url: URL) -> String {
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = rootPath == "/" ? "/" : rootPath + "/"
        if url.path.hasPrefix(prefix) {
            return String(url.path.dropFirst(prefix.count))
        }
        return url.path
    }

    private func selectKeeping(newest: Bool) {
        guard let report else { return }
        var next = Set<URL>()
        for group in report.groups {
            let sorted = group.items.sorted { a, b in
                newest ? (a.modified > b.modified) : (a.modified < b.modified)
            }
            for duplicate in sorted.dropFirst() {
                next.insert(duplicate.url)
            }
        }
        selectedForTrash = next
    }

    private func computeSelectedBytes() -> Int64 {
        guard let report else { return 0 }
        var sum: Int64 = 0
        for group in report.groups {
            let count = group.items.filter { selectedForTrash.contains($0.url) }.count
            sum += group.fileSize * Int64(count)
        }
        return sum
    }

    private func trashSelected() {
        let targets = Array(selectedForTrash)
        guard !targets.isEmpty else { return }
        selectedForTrash.removeAll()
        model.trashURLs(targets)
        startScan()
    }

    private func startScan() {
        scanTask?.cancel()
        scanning = true
        error = nil
        let target = root
        scanTask = Task {
            let result = await Task.detached(priority: .utility) {
                Result { try DuplicateScanner.scan(root: target) }
            }.value
            guard !Task.isCancelled else { return }
            scanning = false
            switch result {
            case .success(let scanned):
                report = scanned
                selectedForTrash.formIntersection(Set(scanned.groups.flatMap { $0.items.map(\.url) }))
            case .failure(let err):
                error = err.localizedDescription
            }
        }
    }
}
