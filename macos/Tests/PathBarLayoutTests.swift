import XCTest
import AppKit
import SwiftUI
@testable import XFinder

/// 诊断：PathBar 的高度是否随选中状态变化。
/// 如果变化，点击文件时下方内容会整体位移（"位置跳动"）。
@MainActor
final class PathBarLayoutTests: XCTestCase {
    func testPathBarHeightIsStableAcrossSelectionChanges() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("xbarlayout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("alpha.txt")
        try Data("x".utf8).write(to: file)

        let model = WorkspaceModel()
        let pane = PaneModel(url: dir)
        pane.reload()

        let deadline = Date().addingTimeInterval(3)
        while pane.visible.isEmpty && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(pane.visible.isEmpty, "目录应加载出条目")

        let host = NSHostingView(
            rootView: PathBar(pane: pane, index: 0)
                .environmentObject(model)
                .frame(width: 420)
        )
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 200)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()

        let emptyHeight = host.fittingSize.height
        print("HEIGHT_EMPTY: \(emptyHeight)")

        pane.selection = [file]
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let selectedHeight = host.fittingSize.height
        print("HEIGHT_SELECTED: \(selectedHeight)")

        pane.selection = []
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let clearedHeight = host.fittingSize.height
        print("HEIGHT_CLEARED: \(clearedHeight)")

        XCTAssertEqual(emptyHeight, selectedHeight, accuracy: 0.5,
                       "选中文件后 PathBar 高度不应改变（否则下方内容位移）")
        XCTAssertEqual(emptyHeight, clearedHeight, accuracy: 0.5,
                       "取消选中后 PathBar 高度应回到初始值")
    }

    /// 进入路径编辑模式时，PathBar 高度也不能变（补全建议浮在内容之上）。
    func testPathBarHeightIsStableWhileEditingPath() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("xbaredit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let model = WorkspaceModel()
        let pane = PaneModel(url: dir)
        pane.reload()

        let deadline = Date().addingTimeInterval(3)
        while pane.visible.isEmpty && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }

        let host = NSHostingView(
            rootView: PathBar(pane: pane, index: 0)
                .environmentObject(model)
                .frame(width: 420)
        )
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 200)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let idleHeight = host.fittingSize.height

        model.editPath(in: pane)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let editingHeight = host.fittingSize.height

        print("HEIGHT_IDLE: \(idleHeight)  HEIGHT_EDITING: \(editingHeight)")

        XCTAssertEqual(idleHeight, editingHeight, accuracy: 0.5,
                       "进入路径编辑模式后 PathBar 高度不应改变（补全建议应浮在内容之上）")
    }
}
