import XCTest
import AppKit
import SwiftUI
@testable import XFinder

/// 决定性诊断：用真实的 PaneView 层级 + 合成鼠标事件，
/// 定位"点击文件/文件夹无响应"的真正阻塞点。
@MainActor
final class RealHierarchyClickTests: XCTestCase {
    func testRealIconGridClick() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("xftest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for i in 0..<4 {
            try FileManager.default.createDirectory(
                at: dir.appendingPathComponent("folder\(i)"), withIntermediateDirectories: true)
        }

        let model = WorkspaceModel()
        let pane = PaneModel(url: dir)
        pane.view = "icon"
        pane.reload()

        // 等加载完成
        let deadline = Date().addingTimeInterval(3)
        while pane.visible.isEmpty && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(pane.visible.isEmpty, "目录应加载出条目")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        let root = PaneView(pane: pane, index: 0)
            .environmentObject(model)
            .frame(width: 900, height: 600)
        window.contentView = NSHostingView(rootView: root)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))

        print("VISIBLE_COUNT: \(pane.visible.count)")
        print("SEL_BEFORE: \(pane.selection.count)")

        // 逐个扫描窗口内网格单元的位置并点击
        // 用 hostView.hitTest 找到第一个图标的实际位置
        guard let host = window.contentView?.subviews.first else {
            XCTFail("no host view"); return
        }
        // 扫描一整列，找 icon grid 区域
        var clicked = 0
        for y in stride(from: 100.0, to: 500.0, by: 20.0) {
            for x in stride(from: 20.0, to: 500.0, by: 20.0) {
                let point = NSPoint(x: x, y: y)
                guard host.hitTest(point) != nil else { continue }
                pane.selection = []
                sendClick(window: window, at: point, clickCount: 1)
                RunLoop.current.run(until: Date().addingTimeInterval(0.03))
                if !pane.selection.isEmpty {
                    clicked += 1
                    print("CLICK_SELECTED at (\(x),\(y)) -> \(pane.selection.count) 项")
                    if clicked >= 1 { break }
                }
            }
            if clicked >= 1 { break }
        }
        print("TOTAL_CLICKED: \(clicked)")
        window.close()
    }

    private func sendClick(window: NSWindow, at point: NSPoint, clickCount: Int) {
        for phase in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let e = NSEvent.mouseEvent(with: phase, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: clickCount, pressure: 1.0) else { continue }
            window.sendEvent(e)
        }
    }
}
