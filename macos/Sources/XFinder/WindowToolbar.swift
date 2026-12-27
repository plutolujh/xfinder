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
        private var titleVisibilityObservation: NSKeyValueObservation?

        init(model: WorkspaceModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            titleVisibilityObservation?.invalidate()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            titleVisibilityObservation?.invalidate()
            titleVisibilityObservation = nil
            guard let window else { return }
            XFinderAppDelegate.registerWorkspaceWindow(window)
            WindowToolbar.installTitlebarDoubleClickMonitorIfNeeded()
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            AppPreferences.shared.applyWindowTheme(to: window)

            // On macOS 15 (Sequoia), NavigationSplitView resets titleVisibility to .visible
            // during its async toolbar setup pass. Keep it hidden and ensure Back/Forward
            // stays pinned to the leading navigational slot of the detail toolbar.
            titleVisibilityObservation = window.observe(\.titleVisibility, options: [.new]) { [weak self] win, _ in
                Task { @MainActor [weak self, weak win] in
                    guard let self, let win else { return }
                    self.enforceToolbarLayout(on: win)
                }
            }

            enforceToolbarLayout(on: window)
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.enforceToolbarLayout(on: window)
            }
        }

        func update() {
            guard let window else { return }
            enforceToolbarLayout(on: window)
        }

        private func enforceToolbarLayout(on window: NSWindow) {
            if window.titleVisibility != .hidden {
                window.titleVisibility = .hidden
            }
            guard let toolbar = window.toolbar else { return }
            if !toolbar.allowsUserCustomization { toolbar.allowsUserCustomization = true }
            if !toolbar.autosavesConfiguration { toolbar.autosavesConfiguration = true }
            if let model, toolbar.isVisible != model.showToolbar {
                toolbar.isVisible = model.showToolbar
            }
            for item in toolbar.items {
                let raw = item.itemIdentifier.rawValue
                if raw == "navigation" || raw.hasSuffix(".navigation") || raw.hasSuffix(":navigation") {
                    if !item.isNavigational {
                        item.isNavigational = true
                    }
                    let navTitle = L("导航", "Navigation")
                    if item.label != navTitle { item.label = navTitle }
                    if item.paletteLabel != navTitle { item.paletteLabel = navTitle }
                } else if raw == "history" || raw.hasSuffix(".history") || raw.hasSuffix(":history") {
                    let historyTitle = L("撤销 / 重做", "Undo / Redo")
                    if item.label != historyTitle { item.label = historyTitle }
                    if item.paletteLabel != historyTitle { item.paletteLabel = historyTitle }
                }
            }
        }
    }
}
