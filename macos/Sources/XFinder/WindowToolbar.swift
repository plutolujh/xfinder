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
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            window.toolbar?.allowsUserCustomization = true
            window.toolbar?.autosavesConfiguration = true
            update()
        }

        func update() {
            guard let model, let window else { return }
            if let toolbar = window.toolbar {
                if !toolbar.allowsUserCustomization { toolbar.allowsUserCustomization = true }
                if !toolbar.autosavesConfiguration { toolbar.autosavesConfiguration = true }
                if toolbar.isVisible != model.showToolbar { toolbar.isVisible = model.showToolbar }
            }
        }
    }
}
