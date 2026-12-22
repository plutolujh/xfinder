import Foundation
import SwiftUI

struct ComparisonRequest: Identifiable {
    let id = UUID()
    let left: URL
    let right: URL
    let includeHidden: Bool
}

enum SyncDirection: String, Sendable {
    case leftToRight = "左 → 右"
    case rightToLeft = "右 → 左"
    case bidirectional = "双向合并"
}

struct ComparisonRow: Identifiable, Sendable {
    enum Difference: String, Sendable {
        case leftOnly = "仅左侧"
        case rightOnly = "仅右侧"
        case modified = "有差异"
        case same = "相同"
    }

    let id: String
    let difference: Difference
    let leftModified: Date?
    let rightModified: Date?
    let isDirectory: Bool

    init(
        id: String,
        difference: Difference,
        leftModified: Date? = nil,
        rightModified: Date? = nil,
        isDirectory: Bool = false
    ) {
        self.id = id
        self.difference = difference
        self.leftModified = leftModified
        self.rightModified = rightModified
        self.isDirectory = isDirectory
    }
}

extension FileService {
    static func compareDirectories(_ request: ComparisonRequest, compareContentHash: Bool = false) throws -> [ComparisonRow] {
        let leftRoot = request.left.resolvingSymlinksInPath().standardizedFileURL
        let rightRoot = request.right.resolvingSymlinksInPath().standardizedFileURL
        let left = try directorySnapshot(leftRoot, includeHidden: request.includeHidden)
        let right = try directorySnapshot(rightRoot, includeHidden: request.includeHidden)
        let paths = Set(left.keys).union(right.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return try paths.map { path in
            try Task.checkCancellation()
            let difference: ComparisonRow.Difference
            let leftStamp = left[path]
            let rightStamp = right[path]
            let isDir = (leftStamp?.directory ?? false) || (rightStamp?.directory ?? false)
            switch (leftStamp, rightStamp) {
            case (.some(let first), .some(let second)):
                if first.directory != second.directory {
                    difference = .modified
                } else if first.directory {
                    difference = .same
                } else if compareContentHash {
                    if first.size != second.size {
                        difference = .modified
                    } else {
                        let leftHash = try sha256(of: leftRoot.appendingPathComponent(path))
                        let rightHash = try sha256(of: rightRoot.appendingPathComponent(path))
                        difference = leftHash == rightHash ? .same : .modified
                    }
                } else {
                    difference = first == second ? .same : .modified
                }
            case (.some, .none):
                difference = .leftOnly
            default:
                difference = .rightOnly
            }
            return ComparisonRow(
                id: path,
                difference: difference,
                leftModified: leftStamp?.modified,
                rightModified: rightStamp?.modified,
                isDirectory: isDir
            )
        }
    }

    @discardableResult
    static func syncDirectories(
        _ request: ComparisonRequest,
        rows: [ComparisonRow],
        direction: SyncDirection
    ) throws -> Int {
        let leftRoot = request.left.resolvingSymlinksInPath().standardizedFileURL
        let rightRoot = request.right.resolvingSymlinksInPath().standardizedFileURL
        var syncedCount = 0

        for row in rows where row.difference != .same {
            try Task.checkCancellation()
            let leftURL = leftRoot.appendingPathComponent(row.id)
            let rightURL = rightRoot.appendingPathComponent(row.id)

            let copyLeftToRight: Bool
            let copyRightToLeft: Bool
            switch direction {
            case .leftToRight:
                copyLeftToRight = (row.difference == .leftOnly || row.difference == .modified)
                copyRightToLeft = false
            case .rightToLeft:
                copyLeftToRight = false
                copyRightToLeft = (row.difference == .rightOnly || row.difference == .modified)
            case .bidirectional:
                switch row.difference {
                case .leftOnly:
                    copyLeftToRight = true
                    copyRightToLeft = false
                case .rightOnly:
                    copyLeftToRight = false
                    copyRightToLeft = true
                case .modified:
                    let lDate = row.leftModified ?? .distantPast
                    let rDate = row.rightModified ?? .distantPast
                    copyLeftToRight = lDate >= rDate
                    copyRightToLeft = rDate > lDate
                case .same:
                    copyLeftToRight = false
                    copyRightToLeft = false
                }
            }

            if copyLeftToRight {
                try copySyncItem(from: leftURL, to: rightURL, isDirectory: row.isDirectory)
                syncedCount += 1
            } else if copyRightToLeft {
                try copySyncItem(from: rightURL, to: leftURL, isDirectory: row.isDirectory)
                syncedCount += 1
            }
        }
        return syncedCount
    }

    private static func copySyncItem(from source: URL, to destination: URL, isDirectory: Bool) throws {
        let parent = destination.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        if isDirectory {
            if !fm.fileExists(atPath: destination.path) {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            }
            return
        }
        if fm.fileExists(atPath: destination.path) {
            let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
            let replacement = staging.appendingPathComponent(destination.lastPathComponent)
            defer { try? fm.removeItem(at: staging) }
            try fm.copyItem(at: source, to: replacement)
            _ = try fm.replaceItemAt(destination, withItemAt: replacement, backupItemName: nil, options: [])
        } else {
            try fm.copyItem(at: source, to: destination)
        }
    }

    private struct FileStamp: Equatable {
        let directory: Bool
        let size: Int
        let modified: Date?
    }

    private static func directorySnapshot(_ root: URL, includeHidden: Bool) throws -> [String: FileStamp] {
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let options: FileManager.DirectoryEnumerationOptions = includeHidden
            ? [.skipsPackageDescendants]
            : [.skipsHiddenFiles, .skipsPackageDescendants]
        var failure: Error?
        guard let enumerator = fm.enumerator(at: resolvedRoot, includingPropertiesForKeys: Array(keys), options: options, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw FileError.unreadable(resolvedRoot.path) }
        let prefix = resolvedRoot.path == "/" ? "/" : resolvedRoot.path + "/"
        var result: [String: FileStamp] = [:]
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(prefix) else { continue }
            let values = try url.resourceValues(forKeys: keys)
            let directory = values.isDirectory == true
            result[String(path.dropFirst(prefix.count))] = FileStamp(
                directory: directory,
                size: directory ? 0 : values.fileSize ?? 0,
                modified: directory ? nil : values.contentModificationDate
            )
        }
        if let failure { throw failure }
        return result
    }
}

@MainActor
struct DirectoryComparison: View {
    let request: ComparisonRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [ComparisonRow]?
    @State private var differences: [ComparisonRow] = []
    @State private var selectedIDs: Set<String> = []
    @State private var error: String?
    @State private var onlyDifferences = true
    @State private var compareContentHash = false
    @State private var syncing = false
    @State private var comparisonRunID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("比较与同步目录").font(.headline)
                Spacer()
                Toggle("按内容哈希 (SHA-256)", isOn: $compareContentHash)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .onChange(of: compareContentHash) { _ in comparisonRunID = UUID() }
            }
            Text("左侧  " + request.left.path).font(.caption).textSelection(.enabled)
            Text("右侧  " + request.right.path).font(.caption).textSelection(.enabled)

            if let error {
                Text(error).foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else if let rows {
                HStack(spacing: 12) {
                    Toggle("只显示差异（\(differences.count) 项）", isOn: $onlyDifferences)
                    Spacer()
                    if !differences.isEmpty {
                        Button("全选差异") { selectedIDs = Set(differences.map(\.id)) }
                            .buttonStyle(.borderless)
                        Button("清空勾选") { selectedIDs.removeAll() }
                            .buttonStyle(.borderless)
                    }
                }
                .font(.caption)

                let shown = onlyDifferences ? differences : rows
                if shown.isEmpty {
                    Text(onlyDifferences ? "没有发现差异" : "两个目录均为空")
                        .foregroundStyle(.secondary).frame(maxHeight: .infinity)
                } else {
                    List(shown) { row in
                        HStack(spacing: 8) {
                            if row.difference != .same {
                                Toggle("", isOn: Binding(
                                    get: { selectedIDs.contains(row.id) },
                                    set: { checked in
                                        if checked { selectedIDs.insert(row.id) }
                                        else { selectedIDs.remove(row.id) }
                                    }
                                ))
                                .labelsHidden()
                            } else {
                                Color.clear.frame(width: 16, height: 16)
                            }
                            Text(row.id).font(.system(.body, design: .monospaced))
                                .lineLimit(1).truncationMode(.middle).help(row.id)
                            Spacer()
                            Text(row.difference.rawValue)
                                .font(.caption)
                                .foregroundStyle(colorForDifference(row.difference))
                        }
                    }
                }
            } else {
                ProgressView("正在读取目录").frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack(spacing: 8) {
                if !differences.isEmpty {
                    let chosen = differences.filter { selectedIDs.contains($0.id) }
                    Button("同步 左 → 右") { performSync(chosen, direction: .leftToRight) }
                        .disabled(syncing || chosen.isEmpty)
                    Button("同步 右 → 左") { performSync(chosen, direction: .rightToLeft) }
                        .disabled(syncing || chosen.isEmpty)
                    Button("双向合并") { performSync(chosen, direction: .bidirectional) }
                        .disabled(syncing || chosen.isEmpty)
                }
                Spacer()
                if syncing { ProgressView().controlSize(.small) }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 420)
        .task(id: comparisonRunID) {
            rows = nil
            error = nil
            let req = request
            let useHash = compareContentHash
            let task = Task.detached(priority: .utility) {
                try FileService.compareDirectories(req, compareContentHash: useHash)
            }
            let result = await withTaskCancellationHandler(operation: { await task.result }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let loaded):
                self.rows = loaded
                let diffs = loaded.filter { $0.difference != .same }
                self.differences = diffs
                self.selectedIDs = Set(diffs.map(\.id))
            case .failure(let err):
                self.error = err.localizedDescription
            }
        }
    }

    private func colorForDifference(_ diff: ComparisonRow.Difference) -> Color {
        switch diff {
        case .leftOnly: return .blue
        case .rightOnly: return .orange
        case .modified: return .purple
        case .same: return .secondary
        }
    }

    private func performSync(_ chosen: [ComparisonRow], direction: SyncDirection) {
        guard !chosen.isEmpty else { return }
        syncing = true
        let req = request
        let logID = ActivityLogStore.shared.log(
            category: .sync,
            title: "同步目录（\(direction.rawValue)）",
            detail: "\(req.left.path) ↔ \(req.right.path)",
            status: .running
        )
        Task {
            defer { syncing = false }
            do {
                let count = try await Task.detached(priority: .userInitiated) {
                    try FileService.syncDirectories(req, rows: chosen, direction: direction)
                }.value
                ActivityLogStore.shared.update(id: logID, status: .success, detail: "已同步 \(count) 项")
                model.notifyDirectories([req.left, req.right])
                model.show("已同步 \(count) 项（\(direction.rawValue)）")
                comparisonRunID = UUID()
            } catch {
                ActivityLogStore.shared.update(id: logID, status: .failed, detail: error.localizedDescription)
                self.error = error.localizedDescription
            }
        }
    }
}
