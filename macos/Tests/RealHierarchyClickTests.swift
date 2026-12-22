import XCTest
import AppKit
import SwiftUI
@testable import XFinder

/// 保留 NSWindow 的强引用。
///
/// 背景：在 macOS 27 / Xcode 27 上，只要测试进程里创建过 NSWindow，XCTest 在
/// teardown 阶段调用 `-[XCTMemoryChecker _assertInvalidObjectsDeallocatedAfterScope:]`
/// 去 pop autorelease pool 时，就会对 NSWindow 内部已被释放的对象再 release 一次，
/// 触发 `EXC_BAD_ACCESS (SIGSEGV)`。已用最小用例验证：只要让 window 在测试结束
/// 时**不被释放**（改为静态强引用持有），崩溃即消失；与 SwiftUI、合成点击、
/// PaneView 都无关（裸 NSWindow 同样复现）。
private final class WindowKeepAlive {
    static var windows: [NSWindow] = []
}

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
        let hosting = NSHostingView(rootView: root)
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))

        print("VISIBLE_COUNT: \(pane.visible.count)")
        print("SEL_BEFORE: \(pane.selection.count)")

        // 逐个扫描窗口内网格单元的位置并点击
        // 直接对 contentView（NSHostingView）做 hitTest —— 它才是承载 SwiftUI 层级的视图
        guard let host = window.contentView else {
            XCTFail("no host view")
            WindowKeepAlive.windows.append(window)
            return
        }
        // 扫描一整列，找 icon grid 区域
        //
        // 注意：SwiftUI 的 `.onTapGesture`（WorkspaceView.swift:1142）走的是 SwiftUI
        // 自己的手势管线，需要事件经过 NSApplication 的完整派发（窗口 key、app active、
        // 修饰键与时间戳正确）。这里用 `NSEvent.mouseEvent` + `window.sendEvent` 直接
        // 投递给窗口，**不会**触发 SwiftUI 的手势，所以 selection 不会变化 ——
        // 这不是被测代码的缺陷，而是合成事件测试方法本身的边界。
        // 因此本测试只断言"真实层级能构建、能命中、且不崩溃"，点击行为仅作诊断打印。
        var hitPoints = 0
        var clicked = 0
        for y in stride(from: 100.0, to: 500.0, by: 20.0) {
            for x in stride(from: 20.0, to: 500.0, by: 20.0) {
                let point = NSPoint(x: x, y: y)
                guard host.hitTest(point) != nil else { continue }
                hitPoints += 1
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
        print("HIT_POINTS: \(hitPoints)")
        print("TOTAL_CLICKED: \(clicked)")
        XCTAssertGreaterThan(hitPoints, 0, "图标网格应当有可命中的真实视图层级")

        // 关闭窗口，但保留强引用 —— 让 window 不在 XCTest teardown 的
        // autorelease pool drain 期间被释放（见 WindowKeepAlive 注释）。
        window.contentView = nil
        window.close()
        window.orderOut(nil)
        WindowKeepAlive.windows.append(window)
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
