import AppKit
import SwiftUI

/// Lightweight window registrar for NavigationSplitView windows.
/// Never replaces `window.toolbar` so SwiftUI's AppKitWindowController keeps clean KVO ownership.
@MainActor
struct WindowToolbar: NSViewRepresentable {
    let model: WorkspaceModel

    func makeNSView(context: Context) -> Host { Host(model: model) }

    func updateNSView(_ host: Host, context: Context) { host.update() }

    static func shareSelection(for model: WorkspaceModel) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let view = window.contentView else { return }
        let selected = model.current.selectedEntries.map(\.url)
        let urls = selected.isEmpty ? [model.current.url] : selected
        let picker = NSSharingServicePicker(items: urls.map { $0 as NSURL })
        picker.show(
            relativeTo: CGRect(x: view.bounds.midX, y: view.isFlipped ? 0 : view.bounds.maxY, width: 1, height: 1),
            of: view,
            preferredEdge: .minY
        )
    }

    private static var titlebarDoubleClickMonitor: Any?

    static func installTitlebarDoubleClickMonitorIfNeeded() {
        guard titlebarDoubleClickMonitor == nil else { return }
        titlebarDoubleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard event.clickCount == 2,
                  let window = event.window,
                  XFinderAppDelegate.activeWorkspaceWindows.contains(where: { $0 === window }) else {
                return event
            }
            let pt = event.locationInWindow
            guard pt.y > window.contentLayoutRect.maxY else { return event }

            if let themeFrame = window.contentView?.superview,
               let hit = themeFrame.hitTest(themeFrame.convert(pt, from: nil)) {
                var cur: NSView? = hit
                while let v = cur {
                    if v is NSControl { return event }
                    cur = v.superview
                }
            }

            DispatchQueue.main.async {
                performTitlebarDoubleClick(on: window)
            }
            return nil
        }
    }

    static func performTitlebarDoubleClick(on window: NSWindow) {
        let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
        switch action {
        case "Minimize":
            window.performMiniaturize(nil)
        case "None":
            break
        default:
            window.performZoom(nil)
        }
    }

    final class Host: NSView {
        private weak var model: WorkspaceModel?

        init(model: WorkspaceModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            XFinderAppDelegate.registerWorkspaceWindow(window)
            WindowToolbar.installTitlebarDoubleClickMonitorIfNeeded()
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            window.toolbar?.allowsUserCustomization = true
            window.toolbar?.autosavesConfiguration = true
            AppPreferences.shared.applyWindowTheme(to: window)
            update()
        }

        func update() {
            guard let model, let window else { return }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            if let toolbar = window.toolbar {
                if !toolbar.allowsUserCustomization { toolbar.allowsUserCustomization = true }
                if !toolbar.autosavesConfiguration { toolbar.autosavesConfiguration = true }
                if toolbar.isVisible != model.showToolbar { toolbar.isVisible = model.showToolbar }
            }
        }
    }
}
