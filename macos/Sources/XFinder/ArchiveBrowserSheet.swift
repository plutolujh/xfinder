import AppKit
import SwiftUI

struct ArchiveEntry: Identifiable, Equatable, Sendable {
    var id: String { path }
    let path: String
    let name: String
    let size: Int64
    let isDirectory: Bool
}

struct ArchiveBrowseRequest: Identifiable {
    let id = UUID()
    let url: URL
}

private final class CaptureBuffer: @unchecked Sendable {
    var data = Data()
}

private final class CancellableProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func attach(_ proc: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return false }
        process = proc
        return true
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let proc = process
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

enum ArchiveBrowserService {
    private static let queue = DispatchQueue(label: "app.xfinder.archive-browser", qos: .userInitiated, attributes: .concurrent)

    static func escapeTarPattern(_ path: String) -> String {
        var result = ""
        result.reserveCapacity(path.count)
        for char in path {
            if char == "\\" || char == "*" || char == "?" || char == "[" || char == "]" {
                result.append("\\")
            }
            result.append(char)
        }
        return result
    }

    static func isSafeArchiveEntryPath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else { return false }
        return !trimmed.split(separator: "/").contains("..")
    }

    static func parseTarVerboseOutput(_ output: String) -> [ArchiveEntry] {
        output.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            return line.isEmpty ? nil : parseLine(line)
        }
    }

    private static func parseLine(_ line: String) -> ArchiveEntry? {
        // mode links user group size mon day time/year path...
        var index = line.startIndex
        var tokens: [Substring] = []
        while tokens.count < 8, index < line.endIndex {
            while index < line.endIndex, line[index].isWhitespace { index = line.index(after: index) }
            guard index < line.endIndex else { break }
            let start = index
            while index < line.endIndex, !line[index].isWhitespace { index = line.index(after: index) }
            tokens.append(line[start..<index])
        }
        guard tokens.count == 8 else { return nil }
        while index < line.endIndex, line[index].isWhitespace { index = line.index(after: index) }
        guard index < line.endIndex else { return nil }
        var rawPath = String(line[index...])
        if tokens[0].hasPrefix("l"), let arrow = rawPath.range(of: " -> ") {
            rawPath = String(rawPath[..<arrow.lowerBound])
        }
        guard !rawPath.isEmpty else { return nil }
        let isDirectory = tokens[0].hasPrefix("d") || rawPath.hasSuffix("/")
        let trimmed = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
        let name = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        return ArchiveEntry(path: rawPath, name: name, size: Int64(tokens[4]) ?? 0, isDirectory: isDirectory)
    }

    static func listEntries(in archiveURL: URL) async throws -> [ArchiveEntry] {
        let data = try await runCapture(executable: "/usr/bin/tar", arguments: ["-tvf", archiveURL.path])
        return parseTarVerboseOutput(String(decoding: data, as: UTF8.self))
    }

    static func extractEntries(_ paths: [String], from archiveURL: URL, to destination: URL) async throws -> [URL] {
        let unique = Array(Set(paths)).sorted()
        guard !unique.isEmpty else { return [] }
        for path in unique where !isSafeArchiveEntryPath(path) {
            throw FileError.failed("拒绝提取不安全的归档路径：\(path)")
        }
        let fm = FileManager.default
        let dest = destination.resolvingSymlinksInPath().standardizedFileURL
        let staging = fm.temporaryDirectory.appendingPathComponent("xfinder-extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let escaped = unique.map(escapeTarPattern)
        _ = try await runCapture(
            executable: "/usr/bin/tar",
            arguments: ["-xf", archiveURL.path, "-C", staging.path, "--"] + escaped
        )

        var extracted: [URL] = []
        for path in unique {
            let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
            let stagedURL = staging.appendingPathComponent(trimmed).standardizedFileURL
            guard FileService.isInside(stagedURL, of: staging), fm.fileExists(atPath: stagedURL.path) else { continue }
            let targetURL = dest.appendingPathComponent(trimmed).standardizedFileURL
            guard FileService.isInside(targetURL, of: dest) else { continue }
            let targetParent = targetURL.deletingLastPathComponent()
            try fm.createDirectory(at: targetParent, withIntermediateDirectories: true)
            let safeName = FileService.uniqueName(in: targetParent, name: targetURL.lastPathComponent)
            let finalURL = targetParent.appendingPathComponent(safeName).standardizedFileURL
            try fm.moveItem(at: stagedURL, to: finalURL)
            extracted.append(finalURL)
        }
        return extracted
    }

    static func runCapture(executable: String, arguments: [String]) async throws -> Data {
        let box = CancellableProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: executable)
                    process.arguments = arguments
                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    process.standardOutput = outPipe
                    process.standardError = errPipe
                    guard box.attach(process) else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    let outBox = CaptureBuffer()
                    let errBox = CaptureBuffer()
                    let group = DispatchGroup()
                    do { try process.run() } catch {
                        continuation.resume(throwing: error)
                        return
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    process.waitUntilExit()
                    group.wait()
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else if process.terminationStatus == 0 {
                        continuation.resume(returning: outBox.data)
                    } else {
                        let msg = String(decoding: errBox.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                        continuation.resume(throwing: FileError.failed(msg.isEmpty ? "归档命令执行失败（退出码 \(process.terminationStatus)）" : msg))
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }
}

@MainActor
struct ArchiveBrowserSheet: View {
    let archiveURL: URL
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [ArchiveEntry] = []
    @State private var selectedPaths: Set<String> = []
    @State private var filter = ""
    @State private var loading = true
    @State private var extracting = false
    @State private var error: String?

    private var filteredEntries: [ArchiveEntry] {
        let needle = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return entries }
        return entries.filter { $0.path.lowercased().contains(needle) }
    }

    var body: some View {
        let totalBytes = entries.reduce(Int64(0)) { $0 + ($1.isDirectory ? 0 : $1.size) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.zipper").foregroundStyle(Color.accentColor)
                Text(archiveURL.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if !loading {
                    Text(L("\(entries.count) 项 · \(FileService.formatBytes(totalBytes))", "\(entries.count) items · \(FileService.formatBytes(totalBytes))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            TextField(L("筛选归档内容…"), text: $filter).textFieldStyle(.roundedBorder)

            if loading {
                ProgressView(L("正在读取归档目录…")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredEntries.isEmpty {
                Text(entries.isEmpty ? L("归档为空") : L("没有匹配的项目"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredEntries, selection: $selectedPaths) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                            .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
                            .frame(width: 16)
                        Text(entry.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(entry.isDirectory ? L("目录") : FileService.formatBytes(entry.size))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .tag(entry.path)
                }
                .listStyle(.inset)
            }

            HStack(spacing: 8) {
                Button(L("全部解压到当前目录")) {
                    model.extractArchive(archiveURL)
                    dismiss()
                }
                .disabled(loading || extracting)
                Button(L("提取所选到当前目录")) { extractSelected() }
                    .disabled(selectedPaths.isEmpty || loading || extracting)
                Spacer()
                if extracting { ProgressView().controlSize(.small) }
                Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 640, height: 460)
        .task(id: archiveURL) {
            loading = true
            error = nil
            do { entries = try await ArchiveBrowserService.listEntries(in: archiveURL) }
            catch { self.error = error.localizedDescription }
            loading = false
        }
    }

    private func extractSelected() {
        let targets = Array(selectedPaths)
        let dest = model.current.url
        extracting = true
        Task {
            do {
                let extracted = try await ArchiveBrowserService.extractEntries(targets, from: archiveURL, to: dest)
                extracting = false
                model.notifyDirectories([dest])
                if !extracted.isEmpty { model.current.selection = Set(extracted) }
                ActivityLogStore.shared.log(
                    category: .archive,
                    title: "从 \(archiveURL.lastPathComponent) 提取 \(targets.count) 项",
                    detail: dest.path
                )
                model.show("已提取 \(targets.count) 项到当前目录")
                dismiss()
            } catch {
                extracting = false
                self.error = error.localizedDescription
                ActivityLogStore.shared.log(
                    category: .archive,
                    title: "提取归档项失败：\(archiveURL.lastPathComponent)",
                    detail: error.localizedDescription,
                    status: .failed
                )
            }
        }
    }
}
