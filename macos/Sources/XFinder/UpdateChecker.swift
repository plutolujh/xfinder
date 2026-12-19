import Foundation

struct GitHubRelease: Decodable {
    let tagName: String
    let htmlURL: URL

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}

enum UpdateChecker {
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest"
    )!

    static func latestRelease() async throws -> GitHubRelease {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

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

private enum UpdateCheckerError: LocalizedError {
    case invalidResponse
    case invalidRelease

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "GitHub 返回了无效响应，请稍后重试。"
        case .invalidRelease:
            "Release 信息不完整或下载页面地址无效。"
        }
    }
}
