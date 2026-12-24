import Foundation
import Dispatch

enum SpotlightTagQuery {
    private static let tagAttribute = "kMDItemUserTags"
    private static let processQueue = DispatchQueue(label: "app.xfinder.spotlight-query", qos: .utility)

    static func allTagResources() async throws -> [String] {
        let urls = try await queryURLs(matching: "\(tagAttribute) == \"*\"")
        return try await Task.detached(priority: .utility) {
            var resources: [String] = []
            resources.reserveCapacity(urls.count)
            for (index, url) in urls.enumerated() {
                if index.isMultiple(of: 128) {
                    try Task.checkCancellation()
                }
                resources.append(contentsOf: FileService.tagResourceNames(
                    for: url,
                    fallback: (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                ))
            }
            return resources
        }.value
    }

    static func taggedURLs(named name: String) async throws -> [URL] {
        try await queryURLs(matching: mdfindQuery(named: name))
    }

    static func searchURLs(
        in root: URL,
        query: String,
        includeContent: Bool = false,
        timeoutSeconds: Double = 12
    ) async throws -> [URL] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let predicate = mdfindSearchQuery(for: trimmed, includeContent: includeContent)
        try Task.checkCancellation()
        let runner = MdfindRunner(
            arguments: ["-onlyin", root.standardizedFileURL.path, "-0", predicate],
            timeoutSeconds: timeoutSeconds
        )
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                runner.start(on: processQueue, continuation: continuation)
            }
        } onCancel: {
            runner.cancel()
        }
    }

    static func mdfindSearchQuery(for query: String, includeContent: Bool) -> String {
        let hasWildcard = query.contains("*") || query.contains("?")
        let nameMatch: String
        if hasWildcard {
            let escaped = escapeMdfindWildcard(query)
            nameMatch = "kMDItemFSName == \"\(escaped)\"cd"
        } else {
            let escaped = escapeMdfindLiteral(query)
            nameMatch = "kMDItemFSName == \"*\(escaped)*\"cdw"
        }
        guard includeContent else { return nameMatch }
        let contentQuery = hasWildcard
            ? query.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "?", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            : query
        guard !contentQuery.isEmpty else { return nameMatch }
        let escapedContent = escapeMdfindLiteral(contentQuery)
        return "(\(nameMatch) || kMDItemTextContent == \"*\(escapedContent)*\"cdw)"
    }

    static func mdfindQuery(named name: String) -> String {
        let escapedName = escapeMdfindLiteral(name)
        return "\(tagAttribute) == \"\(escapedName)*\""
    }

    private static func escapeMdfindWildcard(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func escapeMdfindLiteral(_ value: String) -> String {
        escapeMdfindWildcard(value)
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "?", with: "\\?")
    }

    private static func queryURLs(matching query: String, timeoutSeconds: Double = 15) async throws -> [URL] {
        try Task.checkCancellation()
        let runner = MdfindRunner(arguments: ["-0", query], timeoutSeconds: timeoutSeconds)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                runner.start(on: processQueue, continuation: continuation)
            }
        } onCancel: {
            runner.cancel()
        }
    }
}

private final class MdfindRunner: @unchecked Sendable {
    private let arguments: [String]
    private let timeoutSeconds: Double
    private let lock = NSLock()
    private var continuation: CheckedContinuation<[URL], Error>?
    private var process: Process?
    private var outputHandle: FileHandle?
    private var outputURL: URL?
    private var timeoutWork: DispatchWorkItem?
    private var finished = false
    private var cancelledBeforeStart = false

    init(arguments: [String], timeoutSeconds: Double) {
        self.arguments = arguments
        self.timeoutSeconds = timeoutSeconds
    }

    func start(on queue: DispatchQueue, continuation: CheckedContinuation<[URL], Error>) {
        lock.lock()
        if cancelledBeforeStart {
            finished = true
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()

        queue.async { [self] in
            launch(on: queue)
        }
    }

    func cancel() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        if continuation == nil {
            cancelledBeforeStart = true
            lock.unlock()
            return
        }
        let runningProcess = process
        let cont = finishLocked()
        lock.unlock()

        if let runningProcess, runningProcess.isRunning {
            runningProcess.terminate()
        }
        cont?.resume(throwing: CancellationError())
    }

    private func launch(on queue: DispatchQueue) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        lock.unlock()

        let fileManager = FileManager.default
        let tempURL = fileManager.temporaryDirectory
            .appendingPathComponent("xfinder-spotlight-\(UUID().uuidString)")
        guard fileManager.createFile(atPath: tempURL.path, contents: nil) else {
            complete(with: .failure(SpotlightTagQueryError.couldNotCreateOutput))
            return
        }

        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: tempURL)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            complete(with: .failure(error))
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        proc.arguments = arguments
        proc.standardOutput = handle
        proc.standardError = FileHandle.nullDevice

        let timeout = DispatchWorkItem { [weak self] in
            self?.handleTimeout()
        }

        lock.lock()
        if finished {
            lock.unlock()
            try? handle.close()
            try? fileManager.removeItem(at: tempURL)
            return
        }
        self.outputURL = tempURL
        self.outputHandle = handle
        self.process = proc
        self.timeoutWork = timeout
        lock.unlock()

        proc.terminationHandler = { [weak self] terminated in
            self?.handleTermination(status: terminated.terminationStatus)
        }

        do {
            try proc.run()
            queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeout)
        } catch {
            complete(with: .failure(error))
        }
    }

    private func handleTimeout() {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        let runningProcess = process
        let cont = finishLocked()
        lock.unlock()

        if let runningProcess, runningProcess.isRunning {
            runningProcess.terminate()
        }
        cont?.resume(throwing: SpotlightTagQueryError.timedOut)
    }

    private func handleTermination(status: Int32) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        let tempURL = outputURL
        let handle = outputHandle
        outputHandle = nil
        timeoutWork?.cancel()
        timeoutWork = nil
        process = nil
        lock.unlock()

        try? handle?.close()

        guard status == 0 else {
            complete(with: .failure(SpotlightTagQueryError.queryFailed(status)))
            return
        }

        guard let tempURL else {
            complete(with: .failure(SpotlightTagQueryError.couldNotCreateOutput))
            return
        }

        do {
            let data = try Data(contentsOf: tempURL)
            let urls = String(decoding: data, as: UTF8.self)
                .split(separator: "\0")
                .map { URL(fileURLWithPath: String($0)).standardizedFileURL }
            complete(with: .success(urls))
        } catch {
            complete(with: .failure(error))
        }
    }

    private func complete(with result: Result<[URL], Error>) {
        lock.lock()
        let cont = finishLocked()
        lock.unlock()
        cont?.resume(with: result)
    }

    private func finishLocked() -> CheckedContinuation<[URL], Error>? {
        guard !finished else { return nil }
        finished = true
        timeoutWork?.cancel()
        timeoutWork = nil
        try? outputHandle?.close()
        outputHandle = nil
        if let tempURL = outputURL {
            outputURL = nil
            try? FileManager.default.removeItem(at: tempURL)
        }
        process = nil
        let cont = continuation
        continuation = nil
        return cont
    }
}

private enum SpotlightTagQueryError: LocalizedError {
    case couldNotCreateOutput
    case queryFailed(Int32)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .couldNotCreateOutput:
            "无法创建 Spotlight 查询结果临时文件"
        case .queryFailed(let status):
            "Spotlight 查询失败（mdfind 退出码 \(status)）"
        case .timedOut:
            "Spotlight 标签查询超时"
        }
    }
}
