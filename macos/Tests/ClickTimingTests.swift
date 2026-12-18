import XCTest
@testable import XFinder

@MainActor
final class ClickTimingTests: XCTestCase {
    func testSingleClickDoesNotBecomeDoubleClickWhenSecondClickIsLateOrDifferent() {
        let pane = PaneModel(url: URL(fileURLWithPath: NSTemporaryDirectory()))
        let first = URL(fileURLWithPath: "/tmp/first")
        let second = URL(fileURLWithPath: "/tmp/second")

        XCTAssertFalse(pane.isDoubleClick(on: first, at: 1, interval: 0.5))
        XCTAssertFalse(pane.isDoubleClick(on: second, at: 1.1, interval: 0.5))
        XCTAssertFalse(pane.isDoubleClick(on: first, at: 2, interval: 0.5))
    }

    func testSecondClickOnSameItemWithinSystemIntervalIsDoubleClick() {
        let pane = PaneModel(url: URL(fileURLWithPath: NSTemporaryDirectory()))
        let item = URL(fileURLWithPath: "/tmp/item")

        XCTAssertFalse(pane.isDoubleClick(on: item, at: 1, interval: 0.5))
        XCTAssertTrue(pane.isDoubleClick(on: item, at: 1.1, interval: 0.5))
        XCTAssertFalse(pane.isDoubleClick(on: item, at: 1.2, interval: 0.5))
    }
}
