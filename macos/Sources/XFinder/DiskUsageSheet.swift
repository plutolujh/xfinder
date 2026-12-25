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
    /// Virtual or duplicate-mount root paths to skip when scanning `/` so macOS APFS
    /// firmlinks (`/System/Volumes/Data`), mounted external drives (`/Volumes`), and `/dev`
    /// are never double-counted or mixed into the internal disk total.
    private static let skippedRootSubpaths: Set<String> = [
        "/.nofollow",
        "/.vol",
        "/.file",
        "/System/Volumes",
        "/Volumes",
        "/dev",
        "/net",
        "/home",
    ]

    static func shouldSkipPath(_ path: String, scanRootPath: String) -> Bool {
        if path == "/dev" || path.hasPrefix("/dev/") { return true }
        if scanRootPath == "/" && skippedRootSubpaths.contains(path) {
            return true
        }
        // Always skip /System/Volumes/Data when scanning /System so firmlinked user/app data isn't counted under /System
        if path == "/System/Volumes" && (scanRootPath == "/" || scanRootPath == "/System") {
            return true
        }
        return false
    }

    static func effectiveDiskBytes(allocated: Int64?, logical: Int64) -> Int64 {
        let safeLogical = max(0, logical)
        guard let allocated else { return safeLogical }
        // Using min(allocated, logical):
        // - Dataless iCloud / FileProvider files (allocated == 0) count as 0 bytes on disk
        // - Sparse files (Docker.raw, VM images) & APFS-compressed files count only real allocated blocks
        // - Small local files keep exact byte counts without 4 KB block padding inflation
        return min(max(0, allocated), safeLogical)
    }

    static func scan(root: URL) throws -> DiskUsageReport {
        let fm = FileManager.default
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let rootPath = resolvedRoot.path
        let keys: [URLResourceKey] = [
            .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
            .totalFileSizeKey, .fileSizeKey,
            .linkCountKey, .fileResourceIdentifierKey,
        ]
        let keySet = Set(keys)
        let children = try fm.contentsOfDirectory(at: resolvedRoot, includingPropertiesForKeys: keys, options: [])

        var seenHardLinks = Set<AnyHashable>()
        var items: [DiskUsageItem] = []
        var totalBytes: Int64 = 0
        var totalItems = 0

        for child in children {
            try Task.checkCancellation()
            let childStd = child.standardizedFileURL
            if shouldSkipPath(childStd.path, scanRootPath: rootPath) {
                continue
            }

            let values = try? child.resourceValues(forKeys: keySet)
            let isSymlink = values?.isSymbolicLink == true
            let isDirectory = (values?.isDirectory == true) && !isSymlink
            let isPackage = values?.isPackage == true

            let bytes: Int64
            let count: Int
            if isSymlink {
                bytes = 0
                count = 1
            } else if isDirectory {
                let metrics = try subtreeMetrics(
                    at: child,
                    scanRootPath: rootPath,
                    fm: fm,
                    seenHardLinks: &seenHardLinks
                )
                bytes = metrics.bytes
                count = max(1, metrics.count)
            } else {
                bytes = fileBytes(from: values, seenHardLinks: &seenHardLinks)
                count = 1
            }
            totalBytes += bytes
            totalItems += count
            items.append(DiskUsageItem(
                url: childStd,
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

    private static func fileBytes(from values: URLResourceValues?, seenHardLinks: inout Set<AnyHashable>) -> Int64 {
        guard let values else { return 0 }
        if (values.linkCount ?? 1) > 1, let fileID = values.fileResourceIdentifier as? NSObject {
            let key = AnyHashable(fileID)
            if !seenHardLinks.insert(key).inserted {
                return 0
            }
        }
        let allocated = (values.totalFileAllocatedSize ?? values.fileAllocatedSize).map(Int64.init)
        let logical = Int64(values.totalFileSize ?? values.fileSize ?? 0)
        return effectiveDiskBytes(allocated: allocated, logical: logical)
    }

    private static func subtreeMetrics(
        at directory: URL,
        scanRootPath: String,
        fm: FileManager,
        seenHardLinks: inout Set<AnyHashable>
    ) throws -> (bytes: Int64, count: Int) {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isSymbolicLinkKey, .isVolumeKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
            .totalFileSizeKey, .fileSizeKey,
            .linkCountKey, .fileResourceIdentifierKey,
        ]
        let keySet = Set(keys)
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: keys, options: []) else {
            return (0, 0)
        }
        var bytes: Int64 = 0
        var count = 0
        while let next = enumerator.nextObject() as? URL {
            if count.isMultiple(of: 256) { try Task.checkCancellation() }
            let path = next.path
            if shouldSkipPath(path, scanRootPath: scanRootPath) {
                enumerator.skipDescendants()
                continue
            }
            let values = try? next.resourceValues(forKeys: keySet)
            if values?.isSymbolicLink == true || values?.isVolume == true {
                enumerator.skipDescendants()
                continue
            }
            count += 1
            if values?.isRegularFile == true {
                bytes += fileBytes(from: values, seenHardLinks: &seenHardLinks)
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
                HStack(alignment: .top, spacing: 14) {
                    DiskUsageRingChart(
                        items: report.items,
                        totalBytes: max(1, report.totalBytes),
                        onSelect: { item in
                            if item.isDirectory {
                                currentRoot = item.url
                                startScan()
                            } else {
                                model.current.navigate(item.url.deletingLastPathComponent())
                                model.current.selection = [item.url]
                                dismiss()
                            }
                        }
                    )
                    .frame(width: 210)

                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(report.items) { item in
                                usageRow(item: item, totalBytes: max(1, report.totalBytes))
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 780, height: 500)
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
                FinderSound.play(.moveToTrash)
                ActivityLogStore.shared.log(category: .delete, title: "从空间分析移到废纸篓：\(item.name)", detail: target.path)
                model.notifyDirectories([target.deletingLastPathComponent()])
                startScan()
            case .failure(let err):
                model.show("无法移到废纸篓：\(err.localizedDescription)")
            }
        }
    }
}

@MainActor
private struct DiskUsageRingChart: View {
    let items: [DiskUsageItem]
    let totalBytes: Int64
    let onSelect: (DiskUsageItem) -> Void
    @State private var hoveredID: UUID?

    private static let palette: [Color] = [
        .blue, .orange, .teal, .purple, .pink, .green, .indigo, .gray,
    ]

    private struct Slice: Identifiable {
        let id = UUID()
        let item: DiskUsageItem?
        let label: String
        let bytes: Int64
        let startFraction: Double
        let endFraction: Double
        let color: Color
    }

    private var slices: [Slice] {
        let nonZero = items.filter { $0.bytes > 0 }
        guard !nonZero.isEmpty else { return [] }
        let top = Array(nonZero.prefix(7))
        let rest = nonZero.dropFirst(7)
        let restBytes = rest.reduce(Int64(0)) { $0 + $1.bytes }

        var result: [Slice] = []
        var cursor = 0.0
        for (idx, item) in top.enumerated() {
            let frac = Double(item.bytes) / Double(totalBytes)
            result.append(Slice(
                item: item,
                label: item.name,
                bytes: item.bytes,
                startFraction: cursor,
                endFraction: min(1.0, cursor + frac),
                color: Self.palette[idx % (Self.palette.count - 1)]
            ))
            cursor += frac
        }
        if restBytes > 0 {
            result.append(Slice(
                item: nil,
                label: L("其他 (\(rest.count) 项)", "Other (\(rest.count))"),
                bytes: restBytes,
                startFraction: cursor,
                endFraction: 1.0,
                color: .gray.opacity(0.6)
            ))
        }
        return result
    }

    var body: some View {
        let currentSlices = slices
        let activeSlice = currentSlices.first(where: { $0.id == hoveredID })
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 22)
                ForEach(currentSlices) { slice in
                    Circle()
                        .trim(from: slice.startFraction, to: max(slice.startFraction, slice.endFraction - 0.004))
                        .stroke(
                            slice.color.opacity(hoveredID == nil || hoveredID == slice.id ? 1.0 : 0.35),
                            style: StrokeStyle(lineWidth: hoveredID == slice.id ? 26 : 22, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.15), value: hoveredID)
                }
                VStack(spacing: 2) {
                    Text(FileService.formatBytes(activeSlice?.bytes ?? totalBytes))
                        .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(activeSlice?.label ?? L("总计", "Total"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 94)
                }
            }
            .frame(width: 152, height: 152)
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(currentSlices) { slice in
                    Button {
                        if let item = slice.item { onSelect(item) }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(slice.color)
                                .frame(width: 8, height: 8)
                            Text(slice.label)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(FileService.formatBytes(slice.bytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            hoveredID == slice.id ? Color.primary.opacity(0.08) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(slice.item == nil)
                    .onHover { isHovering in
                        hoveredID = isHovering ? slice.id : (hoveredID == slice.id ? nil : hoveredID)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
        )
    }
}
