import AppKit
import SwiftUI

struct DiskUsageItem: Identifiable, Equatable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isDirectory: Bool
    let bytes: Int64
    let itemCount: Int
}

struct DiskUsageReport: Equatable, Sendable {
    let root: URL
    let totalBytes: Int64
    let totalItems: Int
    let items: [DiskUsageItem]
}

struct DiskUsageRequest: Identifiable {
    let id = UUID()
    let root: URL
}

enum DiskUsageScanner {
    static func scan(root: URL) throws -> DiskUsageReport {
        let fm = FileManager.default
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .totalFileSizeKey, .fileSizeKey]
        let children = try fm.contentsOfDirectory(at: resolvedRoot, includingPropertiesForKeys: keys, options: [])

        var items: [DiskUsageItem] = []
        var totalBytes: Int64 = 0
        var totalItems = 0

        for child in children {
            try Task.checkCancellation()
            let values = try? child.resourceValues(forKeys: Set(keys))
            let isSymlink = values?.isSymbolicLink == true
            let isDirectory = (values?.isDirectory == true) && !isSymlink
            let isPackage = values?.isPackage == true

            let bytes: Int64
            let count: Int
            if isSymlink {
                bytes = 0
                count = 1
            } else if isDirectory {
                let metrics = try subtreeMetrics(at: child, fm: fm)
                bytes = metrics.bytes
                count = max(1, metrics.count)
            } else {
                bytes = Int64(values?.totalFileSize ?? values?.fileSize ?? 0)
                count = 1
            }
            totalBytes += bytes
            totalItems += count
            items.append(DiskUsageItem(
                url: child.standardizedFileURL,
                name: child.lastPathComponent,
                isDirectory: isDirectory && !isPackage,
                bytes: bytes,
                itemCount: count
            ))
        }

        items.sort { a, b in
            if a.bytes != b.bytes { return a.bytes > b.bytes }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return DiskUsageReport(root: resolvedRoot, totalBytes: totalBytes, totalItems: totalItems, items: items)
    }

    private static func subtreeMetrics(at directory: URL, fm: FileManager) throws -> (bytes: Int64, count: Int) {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: keys, options: []) else {
            return (0, 0)
        }
        var bytes: Int64 = 0
        var count = 0
        while let next = enumerator.nextObject() as? URL {
            if count.isMultiple(of: 256) { try Task.checkCancellation() }
            count += 1
            let values = try? next.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values?.isRegularFile == true {
                bytes += Int64(values?.totalFileSize ?? values?.fileSize ?? 0)
            }
        }
        return (bytes, count)
    }
}

@MainActor
struct DiskUsageSheet: View {
    let initialRoot: URL
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var currentRoot: URL
    @State private var report: DiskUsageReport?
    @State private var scanning = false
    @State private var error: String?
    @State private var scanTask: Task<Void, Never>?

    init(initialRoot: URL) {
        let normalized = initialRoot.standardizedFileURL
        self.initialRoot = normalized
        _currentRoot = State(initialValue: normalized)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.xaxis").foregroundStyle(Color.accentColor)
                Text(L("目录占用空间分析")).font(.headline)
                Spacer()
                Button(L("上一级")) {
                    let parent = currentRoot.deletingLastPathComponent().standardizedFileURL
                    if parent.path != currentRoot.path {
                        currentRoot = parent
                        startScan()
                    }
                }
                .disabled(currentRoot.path == "/" || currentRoot.path == initialRoot.path)
                if scanning {
                    ProgressView().controlSize(.small)
                }
                Button(L("重新扫描")) { startScan() }.disabled(scanning)
                Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                FullPath(text: currentRoot.path)
                if let report {
                    Text(L("总计 \(FileService.formatBytes(report.totalBytes)) · \(report.totalItems) 项", "Total \(FileService.formatBytes(report.totalBytes)) · \(report.totalItems) items"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }

            Divider()

            if scanning && report == nil {
                ProgressView(L("正在扫描目录空间占用…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                VStack(spacing: 8) {
                    Text(error).foregroundStyle(.red)
                    Button(L("重试")) { startScan() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report, report.items.isEmpty {
                Text(L("此目录为空")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(report.items) { item in
                            usageRow(item: item, totalBytes: max(1, report.totalBytes))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 680, height: 480)
        .onAppear { startScan() }
        .onDisappear { scanTask?.cancel() }
    }

    private func usageRow(item: DiskUsageItem, totalBytes: Int64) -> some View {
        let ratio = min(1.0, max(0.0, Double(item.bytes) / Double(totalBytes)))
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: item.isDirectory ? .medium : .regular))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.isDirectory {
                        Text(L("\(item.itemCount) 项", "\(item.itemCount) items")).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f%%", ratio * 100))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                    Text(FileService.formatBytes(item.bytes))
                        .font(.caption.monospacedDigit().weight(.medium))
                        .frame(width: 72, alignment: .trailing)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.07))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(ratio >= 0.45 ? Color.orange : (ratio >= 0.2 ? Color.accentColor : Color.teal))
                            .frame(width: max(ratio > 0 ? 3 : 0, geo.size.width * ratio))
                    }
                }
                .frame(height: 6)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if item.isDirectory {
                    currentRoot = item.url
                    startScan()
                }
            }
            HStack(spacing: 4) {
                Button(L("打开")) {
                    if item.isDirectory {
                        model.current.navigate(item.url)
                    } else {
                        model.current.navigate(item.url.deletingLastPathComponent())
                        model.current.selection = [item.url]
                    }
                    dismiss()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                Button { trashItem(item) } label: {
                    Image(systemName: "trash").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(L("移到废纸篓"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    private func startScan() {
        scanTask?.cancel()
        scanning = true
        error = nil
        let target = currentRoot
        if report?.root != target.resolvingSymlinksInPath().standardizedFileURL {
            report = nil
        }
        scanTask = Task {
            let result = await Task.detached(priority: .utility) {
                Result { try DiskUsageScanner.scan(root: target) }
            }.value
            guard !Task.isCancelled else { return }
            scanning = false
            switch result {
            case .success(let scanned): report = scanned
            case .failure(let err): error = err.localizedDescription
            }
        }
    }

    private func trashItem(_ item: DiskUsageItem) {
        let target = item.url
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileManager.default.trashItem(at: target, resultingItemURL: nil) }
            }.value
            switch result {
            case .success:
                ActivityLogStore.shared.log(category: .delete, title: "从空间分析移到废纸篓：\(item.name)", detail: target.path)
                model.notifyDirectories([target.deletingLastPathComponent()])
                startScan()
            case .failure(let err):
                model.show("无法移到废纸篓：\(err.localizedDescription)")
            }
        }
    }
}
