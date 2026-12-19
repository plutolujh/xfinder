import Foundation

enum SpotlightTagQuery {
    private static let tagAttribute = "kMDItemUserTags"

    static func allTagResources() async throws -> [String] {
        let urls = try await queryURLs(matching: "\(tagAttribute) == \"*\"", priority: .utility)
        return urls.flatMap { url in
            let fallback = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
            return FileService.tagResourceNames(for: url, fallback: fallback)
        }
    }

    static func taggedURLs(named name: String) async throws -> [URL] {
        try await queryURLs(matching: mdfindQuery(named: name), priority: .userInitiated)
    }

    static func mdfindQuery(named name: String) -> String {
        let escapedName = name
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "?", with: "\\?")
        return "\(tagAttribute) == \"\(escapedName)*\""
    }

    private static func queryURLs(matching query: String, priority: TaskPriority) async throws -> [URL] {
        try await Task.detached(priority: priority) {
            try runMdfind(query)
        }.value
    }

    private static func runMdfind(_ query: String) throws -> [URL] {
        let fileManager = FileManager.default
        let outputURL = fileManager.temporaryDirectory
            .appendingPathComponent("xfinder-spotlight-\(UUID().uuidString)")
        guard fileManager.createFile(atPath: outputURL.path, contents: nil) else {
            throw SpotlightTagQueryError.couldNotCreateOutput
        }
        defer { try? fileManager.removeItem(at: outputURL) }

        let output = try FileHandle(forWritingTo: outputURL)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-0", query]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            try? output.close()
            throw error
        }

        let deadline = DispatchTime.now().uptimeNanoseconds + 15_000_000_000
        while process.isRunning {
            if Task.isCancelled {
                process.terminate()
                process.waitUntilExit()
                try? output.close()
                throw CancellationError()
            }
            if DispatchTime.now().uptimeNanoseconds >= deadline {
                process.terminate()
                process.waitUntilExit()
                try? output.close()
                throw SpotlightTagQueryError.timedOut
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        process.waitUntilExit()
        try output.close()

        guard process.terminationStatus == 0 else {
            throw SpotlightTagQueryError.queryFailed(process.terminationStatus)
        }
        let data = try Data(contentsOf: outputURL)
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\0")
            .map { URL(fileURLWithPath: String($0)).standardizedFileURL }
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
