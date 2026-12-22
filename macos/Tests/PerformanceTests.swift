import XCTest
import Combine
@testable import XFinder

@MainActor
final class PerformanceTests: XCTestCase {
    let downloads = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    private var cancellables: Set<AnyCancellable> = []

    func testDirectoryLoadList() async throws {
        let pane = PaneModel(url: downloads)
        pane.view = "list"
        let exp = expectation(description: "reload")
        var start: CFAbsoluteTime = 0

        // 监听 loading 从 true 变为 false
        pane.$loading
            .dropFirst() // 跳过初始值
            .sink { loading in
                if !loading {
                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
                    print("LOAD_LIST_MS: \(elapsed)")
                    exp.fulfill()
                }
            }
            .store(in: &cancellables)

        start = CFAbsoluteTimeGetCurrent()
        pane.reload()
        await fulfillment(of: [exp], timeout: 5)
        cancellables.removeAll()
        XCTAssertLessThanOrEqual((CFAbsoluteTimeGetCurrent() - start) * 1000, 100, "列表模式加载 Downloads 应 ≤ 100ms")
    }

    func testDirectoryLoadIcon() async throws {
        let pane = PaneModel(url: downloads)
        pane.view = "icon"
        let exp = expectation(description: "reload")
        var start: CFAbsoluteTime = 0

        pane.$loading
            .dropFirst()
            .sink { loading in
                if !loading {
                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
                    print("LOAD_ICON_MS: \(elapsed)")
                    exp.fulfill()
                }
            }
            .store(in: &cancellables)

        start = CFAbsoluteTimeGetCurrent()
        pane.reload()
        await fulfillment(of: [exp], timeout: 5)
        cancellables.removeAll()
        XCTAssertLessThanOrEqual((CFAbsoluteTimeGetCurrent() - start) * 1000, 150, "图标模式加载 Downloads 应 ≤ 150ms")
    }

    func testLargeDirectoryFilteringResponsiveness() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-performance-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for index in 0..<10_000 {
            let name = String(format: "item-%05d.txt", index)
            let file = directory.appendingPathComponent(name)
            guard FileManager.default.createFile(atPath: file.path, contents: Data()) else {
                XCTFail("Could not create fixture \(name)")
                return
            }
        }

        let pane = PaneModel(url: directory)
        let loaded = expectation(description: "10,000 entries loaded and filtered")
        let visibleCancellable = pane.$visible
            .dropFirst()
            .filter { $0.count == 1_000 }
            .prefix(1)
            .sink { _ in loaded.fulfill() }

        pane.reload()
        let loadDeadline = Date().addingTimeInterval(30)
        while pane.visible.count != 10_000 && Date() < loadDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(pane.visible.count, 10_000, "The large directory should finish sorting")

        let start = CFAbsoluteTimeGetCurrent()
        pane.filter = "item-00"
        let submissionMilliseconds = (CFAbsoluteTimeGetCurrent() - start) * 1_000
        print("FILTER_SUBMISSION_10K_MS: \(submissionMilliseconds)")
        XCTAssertLessThan(submissionMilliseconds, 50, "Submitting a filter should not scan 10,000 rows on the main actor")

        await fulfillment(of: [loaded], timeout: 10)
        XCTAssertEqual(pane.visible.count, 1_000)
        withExtendedLifetime(visibleCancellable) {}
    }

    func testLayoutAdjustmentsDebounceSaveWithoutBroadcastingWorkspaceChange() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-layout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let initial = SavedWorkspace(
            panes: [SavedPane(path: tempDir.path, showHidden: false, view: "list", iconSize: 18, compactRows: false, dateColumnWidth: 85, sizeColumnWidth: 52)],
            paneCount: 1,
            active: 0,
            iconSize: 18,
            showSidebar: true,
            showPathBar: true,
            showStatus: true,
            showToolbar: true,
            showInspector: false
        )
        let model = WorkspaceModel()
        model.start(restoring: try JSONEncoder().encode(initial))
        let initialLayout = model.layoutData

        var changeCount = 0
        let subscription = model.objectWillChange.sink { _ in changeCount += 1 }
        defer { subscription.cancel() }

        model.current.dateColumnWidth = 120
        model.current.sizeColumnWidth = 80
        model.current.iconSize = 24

        XCTAssertEqual(changeCount, 0, "Resizing columns or icons should not broadcast WorkspaceModel.objectWillChange")
        XCTAssertEqual(model.layoutData, initialLayout, "Layout JSON encoding should be debounced")

        let deadline = Date().addingTimeInterval(2)
        while model.layoutData == initialLayout && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        let saved = try JSONDecoder().decode(SavedWorkspace.self, from: XCTUnwrap(model.layoutData))
        XCTAssertEqual(saved.panes.first?.dateColumnWidth, 120)
        XCTAssertEqual(saved.panes.first?.sizeColumnWidth, 80)
        XCTAssertEqual(saved.panes.first?.iconSize, 24)
    }
}