import Foundation

struct GitRepoStatus: Equatable, Sendable {
    let rootPath: String
    let branch: String
    let ahead: Int
    let behind: Int
    let stagedCount: Int
    let unstagedCount: Int
    let untrackedCount: Int

    var changedCount: Int { stagedCount + unstagedCount + untrackedCount }

    var summaryText: String {
        var parts = [branch]
        if ahead > 0 { parts.append("↑\(ahead)") }
        if behind > 0 { parts.append("↓\(behind)") }
        if changedCount > 0 { parts.append("· \(changedCount)") }
        return parts.joined(separator: " ")
    }
}

private final class GitOutputBuffer: @unchecked Sendable {
    var data = Data()
}

private final class GitProcessBox: @unchecked Sendable {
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

enum GitService {
    private static let queue = DispatchQueue(label: "app.xfinder.git-status", qos: .utility, attributes: .concurrent)

    static func findGitRoot(startingAt url: URL) -> URL? {
        let fm = FileManager.default
        var cursor = url.standardizedFileURL
        while true {
            if fm.fileExists(atPath: cursor.appendingPathComponent(".git").path) { return cursor }
            let parent = cursor.deletingLastPathComponent().standardizedFileURL
            if parent.path == cursor.path { return nil }
            cursor = parent
        }
    }

    static func parsePorcelainV1(_ output: String, rootPath: String) -> GitRepoStatus? {
        let lines = output.components(separatedBy: .newlines)
        guard let header = lines.first(where: { $0.hasPrefix("## ") }) else { return nil }
        var branch = String(header.dropFirst(3))
        var ahead = 0
        var behind = 0

        if branch.hasSuffix("]"), let open = branch.range(of: " [") {
            let tracking = String(branch[open.upperBound..<branch.index(before: branch.endIndex)])
            branch = String(branch[..<open.lowerBound])
            for part in tracking.split(separator: ",") {
                let t = part.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("ahead "), let v = Int(t.dropFirst(6)) { ahead = v }
                else if t.hasPrefix("behind "), let v = Int(t.dropFirst(7)) { behind = v }
            }
        }
        if let dots = branch.range(of: "...") { branch = String(branch[..<dots.lowerBound]) }
        if branch.hasPrefix("No commits yet on ") { branch = String(branch.dropFirst("No commits yet on ".count)) }
        else if branch.hasPrefix("Initial commit on ") { branch = String(branch.dropFirst("Initial commit on ".count)) }
        else if branch.hasPrefix("HEAD (no branch)") { branch = "HEAD" }

        var staged = 0, unstaged = 0, untracked = 0
        for line in lines where !line.isEmpty && !line.hasPrefix("## ") {
            if line.hasPrefix("??") { untracked += 1; continue }
            let chars = Array(line.prefix(2))
            guard chars.count == 2 else { continue }
            if chars[0] != " " && chars[0] != "?" { staged += 1 }
            if chars[1] != " " && chars[1] != "?" { unstaged += 1 }
        }
        return GitRepoStatus(
            rootPath: rootPath, branch: branch, ahead: ahead, behind: behind,
            stagedCount: staged, unstagedCount: unstaged, untrackedCount: untracked
        )
    }

    static func status(at directory: URL) async -> GitRepoStatus? {
        guard let root = findGitRoot(startingAt: directory), !Task.isCancelled else { return nil }
        let rootPath = root.path
        let dirPath = directory.standardizedFileURL.path
        let processBox = GitProcessBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                    process.arguments = ["-C", dirPath, "status", "--porcelain=v1", "-b"]
                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    process.standardOutput = outPipe
                    process.standardError = errPipe
                    guard processBox.attach(process) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let box = GitOutputBuffer()
                    let group = DispatchGroup()
                    do { try process.run() } catch {
                        continuation.resume(returning: nil)
                        return
                    }
                    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timeout)
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        box.data = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        _ = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    process.waitUntilExit()
                    timeout.cancel()
                    group.wait()
                    guard !Task.isCancelled, process.terminationStatus == 0 else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: parsePorcelainV1(String(decoding: box.data, as: UTF8.self), rootPath: rootPath))
                }
            }
        } onCancel: {
            processBox.cancel()
        }
    }
}
