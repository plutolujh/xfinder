import Foundation
import SwiftUI

struct ComparisonRequest: Identifiable {
    let id = UUID()
    let left: URL
    let right: URL
    let includeHidden: Bool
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
}

extension FileService {
    static func compareDirectories(_ request: ComparisonRequest) throws -> [ComparisonRow] {
        let left = try directorySnapshot(request.left, includeHidden: request.includeHidden)
        let right = try directorySnapshot(request.right, includeHidden: request.includeHidden)
        let paths = Set(left.keys).union(right.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return try paths.map { path in
            try Task.checkCancellation()
            let difference: ComparisonRow.Difference
            switch (left[path], right[path]) {
            case (.some(let first), .some(let second)): difference = first == second ? .same : .modified
            case (.some, .none): difference = .leftOnly
            default: difference = .rightOnly
            }
            return ComparisonRow(id: path, difference: difference)
        }
    }

    private struct FileStamp: Equatable {
        let directory: Bool
        let size: Int
        let modified: Date?
    }

    private static func directorySnapshot(_ root: URL, includeHidden: Bool) throws -> [String: FileStamp] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let options: FileManager.DirectoryEnumerationOptions = includeHidden
            ? [.skipsPackageDescendants]
            : [.skipsHiddenFiles, .skipsPackageDescendants]
        var failure: Error?
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: options, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw FileError.unreadable(root.path) }
        let prefix = root.path == "/" ? "/" : root.path + "/"
        var result: [String: FileStamp] = [:]
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            guard url.path.hasPrefix(prefix) else { continue }
            let values = try url.resourceValues(forKeys: keys)
            let directory = values.isDirectory == true
            result[String(url.path.dropFirst(prefix.count))] = FileStamp(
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
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [ComparisonRow]?
    @State private var differences: [ComparisonRow] = []
    @State private var error: String?
    @State private var onlyDifferences = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("比较目录").font(.headline)
            Text("左侧  " + request.left.path).textSelection(.enabled)
            Text("右侧  " + request.right.path).textSelection(.enabled)
            if let error {
                Text(error).foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else if let rows {
                Toggle("只显示差异", isOn: $onlyDifferences)
                let shown = onlyDifferences ? differences : rows
                if shown.isEmpty {
                    Text(onlyDifferences ? "没有发现差异" : "两个目录均为空")
                        .foregroundStyle(.secondary).frame(maxHeight: .infinity)
                } else {
                    List(shown) { row in
                        HStack {
                            Text(row.id).font(.system(.body, design: .monospaced))
                                .lineLimit(1).truncationMode(.middle).help(row.id)
                            Spacer()
                            Text(row.difference.rawValue).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ProgressView("正在读取目录").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 380)
        .task {
            let request = request
            let task = Task.detached(priority: .utility) { try FileService.compareDirectories(request) }
            let result = await withTaskCancellationHandler(operation: { await task.result }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let rows):
                self.rows = rows
                differences = rows.filter { $0.difference != .same }
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }
}
