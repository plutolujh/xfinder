import AppKit
@preconcurrency import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SidebarMaterialBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

@MainActor
struct QuickLookPreviewHost: NSViewRepresentable {
    @Binding var item: URL?
    let items: [URL]

    func makeNSView(context: Context) -> PreviewPanelView {
        PreviewPanelView()
    }

    func updateNSView(_ view: PreviewPanelView, context: Context) {
        let changed = view.items != items || view.presentedItem != item
        view.items = items
        view.onClose = { item = nil }
        guard let item else {
            view.presentedItem = nil
            return
        }
        view.presentedItem = item

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.updateController()
        panel.dataSource = view
        panel.delegate = view
        if changed { panel.reloadData() }
        panel.currentPreviewItemIndex = max(0, view.items.firstIndex(of: item) ?? 0)
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
        } else if changed {
            panel.refreshCurrentPreviewItem()
        }
    }

    @MainActor
    final class PreviewPanelView: NSView, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
        var items: [URL] = []
        var presentedItem: URL?
        var onClose: (() -> Void)?

        override var acceptsFirstResponder: Bool { true }

        override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
            true
        }

        override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
            panel.dataSource = self
            panel.delegate = self
        }

        override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
            panel.dataSource = nil
            panel.delegate = nil
        }

        func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
            items.count
        }

        func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
            items[index] as NSURL
        }

        func windowWillClose(_ notification: Notification) {
            guard notification.object as? QLPreviewPanel != nil else { return }
            onClose?()
        }
    }
}

private final class LocalKeyMonitorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor: Any?

    func replace(with newMonitor: Any?) {
        lock.lock()
        let old = monitor
        monitor = newMonitor
        lock.unlock()
        Self.remove(old)
    }

    deinit {
        lock.lock()
        let old = monitor
        monitor = nil
        lock.unlock()
        Self.remove(old)
    }

    private static func remove(_ monitor: Any?) {
        guard let monitor else { return }
        if Thread.isMainThread {
            NSEvent.removeMonitor(monitor)
        } else {
            DispatchQueue.main.async {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

@MainActor
struct WindowKeys: NSViewRepresentable {
    let handler: (NSEvent) -> NSEvent?
    let onResign: () -> Void

    func makeNSView(context: Context) -> EventView { EventView() }

    func updateNSView(_ view: EventView, context: Context) {
        view.handler = handler
        view.onResign = onResign
    }

    final class EventView: NSView {
        var handler: ((NSEvent) -> NSEvent?)?
        var onResign: (() -> Void)?
        private let monitorBox = LocalKeyMonitorBox()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            monitorBox.replace(with: nil)
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window, let handler = self.handler else { return event }
                return handler(event)
            }
            monitorBox.replace(with: monitor)
            NotificationCenter.default.addObserver(self, selector: #selector(rememberLayout(_:)), name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(rememberAtQuit(_:)), name: NSApplication.willTerminateNotification, object: nil)
        }

        deinit {
            monitorBox.replace(with: nil)
            NotificationCenter.default.removeObserver(self)
        }

        @objc private func rememberLayout(_ notification: Notification) { onResign?() }
        @objc private func rememberAtQuit(_ notification: Notification) { if window?.isKeyWindow == true { onResign?() } }
    }
}

@MainActor
struct InitialSidebarDivider: NSViewRepresentable {
    @Binding var didSetInitialPosition: Bool

    func makeNSView(context: Context) -> DividerPositionView {
        DividerPositionView()
    }

    func updateNSView(_ view: DividerPositionView, context: Context) {
        view.shouldSetInitialPosition = !didSetInitialPosition
        view.onSetInitialPosition = { didSetInitialPosition = true }
        view.needsLayout = true
    }

    final class DividerPositionView: NSView {
        var shouldSetInitialPosition = false
        var onSetInitialPosition: (() -> Void)?
        private var positionUpdateScheduled = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleInitialPosition()
        }

        override func layout() {
            super.layout()
            scheduleInitialPosition()
        }

        private func scheduleInitialPosition() {
            guard shouldSetInitialPosition, !positionUpdateScheduled else { return }
            positionUpdateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.contentView?.layoutSubtreeIfNeeded()
                self.positionUpdateScheduled = false
                self.setInitialPositionIfNeeded()
            }
        }

        private func setInitialPositionIfNeeded() {
            guard shouldSetInitialPosition, let window else { return }

            var ancestor = superview
            while let view = ancestor {
                if let splitView = view as? NSSplitView {
                    guard splitView.window === window,
                          splitView.isVertical,
                          splitView.subviews.count > 1,
                          splitView.bounds.width >= 256 else { return }
                    splitView.setPosition(256, ofDividerAt: 0)
                    shouldSetInitialPosition = false
                    let onSetInitialPosition = onSetInitialPosition
                    DispatchQueue.main.async { onSetInitialPosition?() }
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

@MainActor
struct EditableField: NSViewRepresentable {
    @Binding var text: String
    var selectLength: Int? = nil
    let onSubmit: () -> Void
    let onCancel: () -> Void
    var onComplete: () -> Bool = { false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(selectLength == nil ? "编辑完整路径" : "重新命名")
        let length = selectLength
        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            field.selectText(nil)
            if let length, let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: length)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != text {
            field.stringValue = text
            if let editor = field.currentEditor() {
                editor.string = text
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: EditableField
        init(_ owner: EditableField) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { owner.text = field.stringValue }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            if owner.selectLength != nil { owner.onCancel() }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.insertNewline(_:)) {
                owner.text = textView.string
                owner.onSubmit()
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                owner.onCancel()
                return true
            }
            if command == #selector(NSResponder.insertTab(_:)) { return owner.onComplete() }
            return false
        }
    }
}

@MainActor
enum FinderSidebarIcons {
    private static let resourceDirectory = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources"
    private static var cache: [String: NSImage] = [:]

    private static let fallbackSymbols: [String: String] = [
        "SidebariCloud": "icloud",
        "SidebarHomeFolder": "house",
        "SidebarInternalDisk": "internaldrive",
        "SidebarAirDrop": "airplayaudio",
        "SidebarNetwork": "network",
        "TrashIcon": "trash",
        "SidebarApplicationsFolder": "app.dashed",
        "SidebarMoviesFolder": "film",
        "SidebarDesktopFolder": "menubar.dock.rectangle",
        "SidebarDocumentsFolder": "doc",
        "SidebarDownloadsFolder": "arrow.down.circle",
    ]

    static func image(named name: String) -> NSImage {
        if let image = cache[name] { return image }
        let path = "\(resourceDirectory)/\(name).icns"
        let image: NSImage
        if let bundled = NSImage(contentsOfFile: path) {
            image = bundled
        } else if let symbol = fallbackSymbols[name],
                  let symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: name) {
            image = symbolImage
        } else {
            image = NSWorkspace.shared.icon(for: .folder)
        }
        cache[name] = image
        return image
    }
}

@MainActor
enum FileIconCache {
    static let images = NSCache<NSString, NSImage>()
    static let pathImages = NSCache<NSString, NSImage>()

    static func pathIcon(for path: String) -> NSImage {
        let key = path as NSString
        if let cached = pathImages.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        pathImages.setObject(image, forKey: key)
        return image
    }
}

@MainActor
enum TagColorSwatch {
    private static var cache: [TagColor: NSImage] = [:]

    static func nsColor(for color: TagColor) -> NSColor {
        switch color {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }

    static func image(for color: TagColor) -> NSImage {
        if let cached = cache[color] { return cached }
        let size = NSSize(width: 12, height: 12)
        let img = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(ovalIn: inset)
            let fill = nsColor(for: color)
            fill.setFill()
            path.fill()
            fill.blended(withFraction: 0.25, of: .black)?.setStroke()
            path.lineWidth = 0.6
            path.stroke()
            return true
        }
        img.isTemplate = false
        cache[color] = img
        return img
    }
}

@MainActor
private let customIconFolderPaths: Set<String> = {
    let home = FileService.home.standardizedFileURL.path
    return [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "/System/Applications/Utilities",
        "/Library",
        "/System",
        "/Users",
        home,
        "\(home)/Applications",
        "\(home)/Desktop",
        "\(home)/Documents",
        "\(home)/Downloads",
        "\(home)/Library",
        "\(home)/Movies",
        "\(home)/Music",
        "\(home)/Pictures",
        "\(home)/Public",
    ]
}()

@MainActor
func fileIcon(for entry: FileEntry) -> NSImage {
    if entry.isPackage || entry.url.pathExtension.lowercased() == "app" {
        return FileIconCache.pathIcon(for: entry.url.path)
    }
    if entry.isDirectory {
        if customIconFolderPaths.contains(entry.url.standardizedFileURL.path) {
            return FileIconCache.pathIcon(for: entry.url.path)
        }
        let key = "folder" as NSString
        if let image = FileIconCache.images.object(forKey: key) { return image }
        let image = NSWorkspace.shared.icon(for: .folder)
        FileIconCache.images.setObject(image, forKey: key)
        return image
    }

    let type = UTType(filenameExtension: entry.url.pathExtension) ?? .data
    let key = type.identifier as NSString
    if let image = FileIconCache.images.object(forKey: key) { return image }
    let image = NSWorkspace.shared.icon(for: type)
    FileIconCache.images.setObject(image, forKey: key)
    return image
}
