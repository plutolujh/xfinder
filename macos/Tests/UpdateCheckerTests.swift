import XCTest
@testable import XFinder

final class UpdateCheckerTests: XCTestCase {
    func testGitHubReleaseDecodesAPIFields() throws {
        let payload = """
        {"tag_name":"v0.3.0","html_url":"https://github.com/plutolujh/xfinder/releases/tag/v0.3.0"}
        """

        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(payload.utf8))

        XCTAssertEqual(release.tagName, "v0.3.0")
        XCTAssertEqual(release.htmlURL.absoluteString, "https://github.com/plutolujh/xfinder/releases/tag/v0.3.0")
    }

    func testVersionComparisonHandlesReleasePrefixAndNumericComponents() {
        XCTAssertTrue(UpdateChecker.isNewerVersion("v0.10.0", than: "0.9.9"))
        XCTAssertFalse(UpdateChecker.isNewerVersion("v0.2.0", than: "0.2.0"))
        XCTAssertFalse(UpdateChecker.isNewerVersion("0.1.9", than: "0.2.0"))
    }
}
