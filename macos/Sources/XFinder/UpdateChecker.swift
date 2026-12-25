import AppKit
import Foundation

struct GitHubReleaseAsset: Decodable, Equatable, Sendable {
    let name: String
    let browserDownloadURL: URL
    let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    init(name: String, browserDownloadURL: URL, size: Int64 = 0) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.browserDownloadURL = try container.decode(URL.self, forKey: .browserDownloadURL)
        self.size = try container.decodeIfPresent(Int64.self, forKey: .size) ?? 0
    }
}

struct GitHubRelease: Decodable, Equatable, Sendable {
    let tagName: String
    let htmlURL: URL
    let body: String?
    let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case assets
    }

    init(tagName: String, htmlURL: URL, body: String? = nil, assets: [GitHubReleaseAsset] = []) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.body = body
        self.assets = assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = try container.decode(String.self, forKey: .tagName)
        self.htmlURL = try container.decode(URL.self, forKey: .htmlURL)
        self.body = try container.decodeIfPresent(String.self, forKey: .body)
        self.assets = try container.decodeIfPresent([GitHubReleaseAsset].self, forKey: .assets) ?? []
    }

    var preferredZipAsset: GitHubReleaseAsset? {
        let zips = assets.filter { asset in
            asset.name.lowercased().hasSuffix(".zip") && asset.browserDownloadURL.scheme == "https"
        }
        if let preferred = zips.first(where: { $0.name.lowercased().contains("xfinder") && $0.name.lowercased().contains("mac") }) {
            return preferred
        }
        if let preferred = zips.first(where: { $0.name.lowercased().contains("xfinder") }) {
            return preferred
        }
        return zips.first
    }
}

enum UpdateChecker {
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest"
    )!

    static func latestRelease() async throws -> GitHubRelease {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              response.statusCode == 200 else {
            throw UpdateCheckerError.invalidResponse
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard release.htmlURL.scheme == "https", release.htmlURL.host == "github.com" else {
            throw UpdateCheckerError.invalidRelease
        }
        return release
    }

    static func isNewerVersion(_ latest: String, than current: String) -> Bool {
        normalizedVersion(latest).compare(
            normalizedVersion(current),
            options: [.numeric, .caseInsensitive]
        ) == .orderedDescending
    }

    private static func normalizedVersion(_ version: String) -> String {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first == "v" || trimmed.first == "V"
            ? String(trimmed.dropFirst())
            : trimmed
    }
}

enum UpdateCheckerError: LocalizedError {
    case invalidResponse
    case invalidRelease
    case noZipAsset
    case downloadFailed
    case extractionFailed
    case invalidBundle(String)
    case codeSignatureInvalid

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return L("GitHub 返回了无效响应，请稍后重试。", "GitHub returned an invalid response. Please try again later.")
        case .invalidRelease:
            return L("Release 信息不完整或下载页面地址无效。", "Release metadata or download URL is invalid.")
        case .noZipAsset:
            return L("此版本未附带 macOS ZIP 安装包，请从 Release 页面手动下载。", "No macOS ZIP asset found in this release. Please download from the Release page.")
        case .downloadFailed:
            return L("下载更新包失败，请检查网络连接。", "Failed to download the update archive. Check your network connection.")
        case .extractionFailed:
            return L("解压更新包失败。", "Failed to extract the update archive.")
        case .invalidBundle(let detail):
            return L("更新包校验失败：\(detail)", "Update bundle validation failed: \(detail)")
        case .codeSignatureInvalid:
            return L("更新包签名校验未通过，已取消安装。", "Code signature verification failed; update cancelled.")
        }
    }
}

@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()
    nonisolated static let expectedBundleID = "app.xfinder.files"
    static let fallbackVersion = "0.8.11"

    enum State: Equatable {
        case idle
        case checking
        case upToDate(current: String, latest: String)
        case available(release: GitHubRelease, current: String)
        case downloading(progress: Double, release: GitHubRelease)
        case verifying(release: GitHubRelease)
        case installing(release: GitHubRelease)
        case fallbackRevealed(url: URL, message: String)
        case failed(message: String)
    }

    @Published var state: State = .idle
    @Published var lastCheckedAt: Date?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? Self.fallbackVersion
    }

    var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }

    func checkForUpdates(silent: Bool = false) async {
        guard !isBusy else { return }
        if !silent {
            state = .checking
        }
        let current = currentVersion
        do {
            let release = try await UpdateChecker.latestRelease()
            lastCheckedAt = Date()
            if UpdateChecker.isNewerVersion(release.tagName, than: current) {
                state = .available(release: release, current: current)
            } else if !silent {
                state = .upToDate(current: current, latest: release.tagName)
            }
        } catch {
            if !silent {
                state = .failed(message: error.localizedDescription)
            }
        }
    }

    func downloadAndInstall(_ release: GitHubRelease) async {
        guard let asset = release.preferredZipAsset else {
            state = .failed(message: UpdateCheckerError.noZipAsset.localizedDescription)
            return
        }

        state = .downloading(progress: 0, release: release)
        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let zipDest = stagingDir.appendingPathComponent(asset.name)

            try await downloadFile(from: asset.browserDownloadURL, to: zipDest) { [weak self] progress in
                Task { @MainActor in
                    self?.state = .downloading(progress: progress, release: release)
                }
            }

            state = .verifying(release: release)
            let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let extractedApp = try await Task.detached(priority: .userInitiated) {
                try Self.extractAndVerifyApp(zipURL: zipDest, extractDir: extractDir)
            }.value

            let targetBundle = Bundle.main.bundleURL
            let canReplaceInPlace = targetBundle.pathExtension.lowercased() == "app"
                && FileManager.default.isWritableFile(atPath: targetBundle.deletingLastPathComponent().path)

            if !canReplaceInPlace {
                let downloads = FileService.home.appendingPathComponent("Downloads")
                let savedZip = downloads.appendingPathComponent(asset.name)
                try? FileManager.default.removeItem(at: savedZip)
                try FileManager.default.copyItem(at: zipDest, to: savedZip)
                try? FileManager.default.removeItem(at: stagingDir)
                NSWorkspace.shared.activateFileViewerSelecting([savedZip])
                state = .fallbackRevealed(
                    url: savedZip,
                    message: L(
                        "当前运行路径不可原地覆盖，已将安装包下载到「下载」文件夹并定位。",
                        "Current app location is not writable in place. Downloaded archive revealed in Downloads."
                    )
                )
                return
            }

            state = .installing(release: release)
            try Self.launchReplaceAndRelaunchHelper(
                newAppURL: extractedApp,
                targetAppURL: targetBundle,
                stagingDir: stagingDir
            )
            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: stagingDir)
            state = .failed(message: error.localizedDescription)
        }
    }

    private func downloadFile(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let helper = UpdateDownloadDelegate(destination: destination, onProgress: onProgress)
        try await helper.start(url: url)
    }

    private nonisolated static func extractAndVerifyApp(zipURL: URL, extractDir: URL) throws -> URL {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            throw UpdateCheckerError.extractionFailed
        }

        let fm = FileManager.default
        let enumerator = fm.enumerator(
            at: extractDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var foundApp: URL?
        while let item = enumerator?.nextObject() as? URL {
            if item.pathExtension.lowercased() == "app" {
                foundApp = item
                break
            }
        }
        guard let appURL = foundApp else {
            throw UpdateCheckerError.invalidBundle(L("未在压缩包中找到 xfinder.app", "xfinder.app not found in archive"))
        }

        guard let bundle = Bundle(url: appURL),
              bundle.bundleIdentifier == expectedBundleID else {
            let actual = Bundle(url: appURL)?.bundleIdentifier ?? "unknown"
            throw UpdateCheckerError.invalidBundle("Bundle ID mismatch (\(actual))")
        }

        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--verify", "--deep", "--strict", appURL.path]
        try codesign.run()
        codesign.waitUntilExit()
        guard codesign.terminationStatus == 0 else {
            throw UpdateCheckerError.codeSignatureInvalid
        }

        return appURL
    }

    private nonisolated static func launchReplaceAndRelaunchHelper(
        newAppURL: URL,
        targetAppURL: URL,
        stagingDir: URL
    ) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        PID="$1"
        NEW_APP="$2"
        TARGET_APP="$3"
        STAGING="$4"
        BACKUP="${TARGET_APP}.bak-${PID}"

        # Wait up to 15s for the current app process to exit cleanly
        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 75 ]; do
            sleep 0.2
            i=$((i + 1))
        done

        if [ -e "$TARGET_APP" ]; then
            mv "$TARGET_APP" "$BACKUP" || exit 1
        fi

        if mv "$NEW_APP" "$TARGET_APP"; then
            rm -rf "$BACKUP" "$STAGING"
            open -n "$TARGET_APP"
        else
            [ -e "$BACKUP" ] && mv "$BACKUP" "$TARGET_APP"
            rm -rf "$STAGING"
            exit 1
        fi
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "xfinder-updater", "\(pid)", newAppURL.path, targetAppURL.path, stagingDir.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?

    init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func start(url: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 300
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateCheckerError.downloadFailed
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            onProgress(1.0)
            finish(with: .success(()))
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
        }
    }

    private func finish(with result: Result<Void, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        session?.finishTasksAndInvalidate()
        session = nil
        cont.resume(with: result)
    }
}
