import AppKit
import SwiftUI

@MainActor
struct WorkspaceView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @State private var about = false
    @State private var didSetInitialSidebarDivider = false

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                if model.showSidebar {
                    SidebarView()
                        .frame(minWidth: 140, idealWidth: 256, maxWidth: 400, maxHeight: .infinity)
                        .background {
                            InitialSidebarDivider(didSetInitialPosition: $didSetInitialSidebarDivider)
                                .frame(width: 0, height: 0)
                        }
                }
                directoryPanes
                if model.showInspector {
                    InspectorView(pane: model.current)
                        .frame(minWidth: 180, idealWidth: 235, maxWidth: 360, maxHeight: .infinity)
                }
            }
            if let transfer = model.transferLabel {
                HStack(spacing: 8) {
                    if let progress = model.transferProgress, progress.total > 1 {
                        ProgressView(value: Double(progress.completed), total: Double(progress.total))
                            .frame(width: 110)
                            .controlSize(.small)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(transfer).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button(L("取消")) { model.cancelTransfer() }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
                .padding(8)
                .background(.bar)
            }
            if model.showDropStack {
                DropStackBar(store: model.dropStack)
            }
            if model.showStatus { StatusBar(pane: model.current) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background {
            QuickLookPreviewHost(item: $model.previewItem, items: model.previewURLs)
                .frame(width: 0, height: 0)
        }
        .background(WindowKeys(handler: handleKey, onResign: model.rememberLastWindow).frame(width: 0, height: 0))
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.82), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.bottom, 36)
                    .allowsHitTesting(false)
            }
        }
        .background(WindowToolbar(model: model).frame(width: 0, height: 0))
        .sheet(isPresented: $model.showViewOptions) { ViewOptions(pane: model.current) }
        .sheet(item: $model.tagEdit) { TagsSheet(request: $0) }
        .sheet(item: $model.batchRename) { BatchRenameSheet(request: $0) }
        .sheet(item: $model.comparison) { DirectoryComparison(request: $0) }
        .sheet(item: $model.conflict) { ConflictSheet(request: $0) }
        .sheet(item: $model.transferTarget) { TransferTargetSheet(request: $0) }
        .sheet(isPresented: $model.showPaths) { PathsSheet(pane: model.current) }
        .sheet(isPresented: $model.showQuickOpen) { QuickOpenSheet() }
        .sheet(isPresented: $model.showActivityLog) { ActivityLogSheet() }
        .sheet(isPresented: $model.showWorkspacePresets) { WorkspacePresetsSheet() }
        .sheet(item: $model.diskUsageRequest) { DiskUsageSheet(initialRoot: $0.root) }
        .sheet(item: $model.duplicateRequest) { DuplicateFinderSheet(root: $0.root) }
        .sheet(item: $model.archiveBrowseRequest) { ArchiveBrowserSheet(archiveURL: $0.url) }
        .sheet(item: $model.encryptedZipRequest) { EncryptedZipSheet(request: $0) }
        .sheet(isPresented: $about) { ShortcutsSheet() }
        .onReceive(NotificationCenter.default.publisher(for: .xfinderAbout)) { note in
            if note.object as? WorkspaceModel === model { about = true }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            model.refreshPlaces()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            model.reloadAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xfinderFilesChanged)) { note in
            if let folders = note.userInfo?["folders"] as? [URL] { model.reloadAffected(folders) }
        }
    }

    @ViewBuilder
    private var directoryPanes: some View {
        if model.splitOrientation == .horizontal && model.paneCount > 1 {
            VSplitView {
                ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                    PaneView(pane: pane, index: index)
                        .frame(maxWidth: .infinity, minHeight: 180, idealHeight: 320, maxHeight: .infinity)
                }
            }
        } else {
            horizontalPanes
        }
    }

    @ViewBuilder
    private var horizontalPanes: some View {
        if model.paneCount == 1, let onlyPane = model.visiblePanes.first {
            PaneView(pane: onlyPane, index: 0)
                .frame(minWidth: 265, maxWidth: .infinity, maxHeight: .infinity)
        } else if model.paneCount <= 3 {
            // Native HSplitView without GeometryReader/ScrollView wrapper:
            // avoids per-frame SwiftUI subtree rebuilds during window zoom/resize.
            HSplitView {
                ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                    PaneView(pane: pane, index: index)
                        .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            GeometryReader { geometry in
                let minimum = CGFloat(model.paneCount * 265 + max(0, model.paneCount - 1))
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        HSplitView {
                            ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                                PaneView(pane: pane, index: index)
                                    .frame(minWidth: 265, idealWidth: 390, maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(width: max(minimum, geometry.size.width), height: geometry.size.height)
                        .overlay {
                            if minimum > geometry.size.width {
                                HStack(spacing: 1) {
                                    ForEach(model.panes) { pane in
                                        Color.clear.frame(width: 265).id(pane.id)
                                    }
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                    }
                    .onChange(of: model.current.id) { id in
                        if minimum > geometry.size.width { scroll.scrollTo(id) }
                    }
                }
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard model.conflict == nil, model.transferTarget == nil, model.comparison == nil, model.tagEdit == nil, model.batchRename == nil, !model.showPaths, !model.showViewOptions, !model.showQuickOpen, !model.showActivityLog,
              !model.showWorkspacePresets, !about, model.diskUsageRequest == nil, model.duplicateRequest == nil, model.archiveBrowseRequest == nil else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let editing = NSApp.keyWindow?.firstResponder is NSTextView
        if event.keyCode == 53 {
            model.cancelCut()
            if editing { return event }
            model.current.editingPath = false
            model.current.renaming = nil
            if model.current.searchHits != nil { model.current.clearSearch() }
            else {
                model.current.filter = ""
                model.current.activeFilters.removeAll()
            }
            return nil
        }
        guard !editing else { return event }
        if flags.contains(.command), flags.contains(.option), !flags.contains(.control), !flags.contains(.shift) {
            if event.charactersIgnoringModifiers?.lowercased() == "v" {
                model.pasteMove()
                return nil
            }
        }
        if flags.contains(.command), !flags.contains(.option), !flags.contains(.control) {
            let key = event.charactersIgnoringModifiers?.lowercased()
            if flags.contains(.shift), key == "z" {
                model.redoLastAction()
                return nil
            }
            if !flags.contains(.shift) {
                switch key {
                case "z": model.undoLastAction(); return nil
                case "k": model.showQuickOpen = true; return nil
                case "x": model.cutSelection(); return nil
                case "c": model.copySelection(); return nil
                case "v": model.paste(); return nil
                case "a": model.current.selection = Set(model.current.visible.map(\.url)); return nil
                case "w":
                    if model.current.tabs.count > 1 {
                        model.current.closeTab(model.current.activeTabID)
                        return nil
                    }
                    return event
                default: break
                }
                if event.keyCode == 125 { model.openSelected(); return nil }
                if event.keyCode == 51 { model.trashSelection(); return nil }
            }
        }
        if flags.contains(.command) || flags.contains(.option) || flags.contains(.control) { return event }

        let extend = flags.contains(.shift)
        let pane = model.current
        let isIconGrid = pane.view == "icon" && pane.searchHits == nil
        let isGallery = pane.view == "gallery" && pane.searchHits == nil
        let isColumn = pane.view == "column" && pane.searchHits == nil
        let isList = pane.view == "list" && pane.searchHits == nil
        switch event.keyCode {
        case 126: // Up arrow
            pane.moveSelection(by: isIconGrid ? -max(1, pane.iconGridColumns) : -1, extend: extend)
        case 125: // Down arrow
            pane.moveSelection(by: isIconGrid ? max(1, pane.iconGridColumns) : 1, extend: extend)
        case 123 where isIconGrid || isGallery: // Left arrow
            pane.moveSelection(by: -1, extend: extend)
        case 124 where isIconGrid || isGallery: // Right arrow
            pane.moveSelection(by: 1, extend: extend)
        case 123 where isList && !extend:
            pane.requestOutlineExpand(.collapse)
        case 124 where isList && !extend:
            pane.requestOutlineExpand(.expand)
        case 123 where isColumn:
            pane.goUp()
        case 124 where isColumn:
            if pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first, entry.isDirectory {
                pane.navigate(entry.targetPath.map { URL(fileURLWithPath: $0) } ?? entry.url)
            }
        case 49:
            let urls = pane.selectedEntries.map(\.url)
            guard !urls.isEmpty else { return event }
            model.preview(urls)
        case 36, 76, 120:
            if pane.selectedEntries.count >= 2 {
                model.startBatchRename()
                return nil
            }
            guard pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first else { return event }
            pane.renameText = entry.name
            pane.renaming = entry.url
        default:
            if let chars = event.characters,
               chars.count == 1,
               let scalar = chars.unicodeScalars.first,
               !CharacterSet.controlCharacters.contains(scalar),
               !CharacterSet.whitespacesAndNewlines.contains(scalar),
               pane.typeAhead(chars) != nil {
                return nil
            }
            return event
        }
        return nil
    }
}

extension Notification.Name {
    static let xfinderAbout = Notification.Name("xfinderAbout")
    static let xfinderFilesChanged = Notification.Name("xfinderFilesChanged")
}
