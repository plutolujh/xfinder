import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SidebarView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var editingFavorite: SidebarFavorite?
    @State private var showingGroupPrompt = false
    @State private var groupName = ""
    @State private var groupToRename: String?
    @State private var dropTargetSection: SidebarSection?
    @State private var dropTargetEnd = false
    @State private var dropTargetFavorite: UUID?
    @State private var dropAfterFavorite = false
    @State private var draggingFavoriteID: UUID?
    @State private var hoveredRowID: String?
    @State private var hoveredGroup: String?
    @State private var activePopoverGroup: String?
    @State private var collapsedSections: Set<String> = []

    private let favoriteRowHeight: CGFloat = 26
    private let favoriteDropTypes: [UTType] = [
        .fileURL,
        WorkspaceModel.fileDrag,
        WorkspaceModel.directoryProxy,
        WorkspaceModel.sidebarFavoriteDrag,
    ]
    private var groupDropTypes: [UTType] { favoriteDropTypes + [WorkspaceModel.sidebarSectionDrag] }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(model.sidebarSectionOrder) { section in
                    sidebarSection(section)
                }
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 18)
                    .overlay(alignment: .top) {
                        if dropTargetEnd {
                            insertionIndicator
                        }
                    }
                    .contentShape(Rectangle())
                    .onDrop(of: [WorkspaceModel.sidebarSectionDrag], isTargeted: $dropTargetEnd) {
                        acceptSectionDrop($0, before: nil)
                    }
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .background(
            Group {
                if let sidebarBg = prefs.resolvedSidebarColor {
                    sidebarBg.ignoresSafeArea(.container, edges: .top)
                }
            }
        )
        .sheet(item: $editingFavorite) { favorite in
            SidebarFavoriteEditor(favorite: favorite, groups: model.sidebarFavoriteGroups) {
                model.updateSidebarFavorite($0)
            }
        }
        .alert(
            groupToRename == nil ? L("新建收藏夹组", "New Favorite Group") : L("重命名收藏夹组", "Rename Favorite Group"),
            isPresented: $showingGroupPrompt
        ) {
            TextField(L("组名称", "Group Name"), text: $groupName)
            Button(L("取消"), role: .cancel) { groupToRename = nil }
            Button(L("保存")) {
                if let groupToRename {
                    model.renameSidebarFavoriteGroup(groupToRename, to: groupName)
                } else {
                    model.addSidebarFavoriteGroup(groupName)
                }
                groupToRename = nil
            }
        } message: {
            Text(L("收藏夹组会保存在此 Mac 上。", "Favorite groups are saved on this Mac."))
        }
    }

    private var insertionIndicator: some View {
        HStack(spacing: 0) {
            Circle()
                .stroke(Color.accentColor, lineWidth: 1.8)
                .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(Color.accentColor)
                .frame(height: 2)
        }
        .padding(.horizontal, 4)
        .allowsHitTesting(false)
    }

    private func isCollapsed(_ section: SidebarSection) -> Bool {
        collapsedSections.contains(section.id)
    }

    private func toggleCollapsed(_ section: SidebarSection) {
        if collapsedSections.contains(section.id) {
            collapsedSections.remove(section.id)
        } else {
            collapsedSections.insert(section.id)
        }
    }

    @ViewBuilder
    private func sidebarSection(_ section: SidebarSection) -> some View {
        switch section {
        case .favoriteGroup(let group):
            let favorites = model.sidebarFavorites.filter { $0.groupName == group }
            if group == "iCloud 云盘", favorites.isEmpty {
                EmptyView()
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    favoriteGroupHeader(group, section: section)
                    if !isCollapsed(section) {
                        if favorites.isEmpty {
                            Text("拖入文件夹以添加收藏")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onDrop(of: favoriteDropTypes, isTargeted: nil) { providers in
                                    acceptDrop(providers, in: group)
                                }
                        } else {
                            ForEach(favorites) { favorite in
                                favoriteRow(favorite, in: group)
                            }
                        }
                    }
                }
            }
        case .recents:
            VStack(alignment: .leading, spacing: 1) {
                reorderableHeader(L("最近使用"), section: section)
                if !isCollapsed(section) {
                    if model.recents.isEmpty {
                        Text(L("无最近访问"))
                            .foregroundStyle(.secondary)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                    } else {
                        ForEach(model.recents) { place in
                            sidebarItemRow(
                                id: "recent:\(place.url.path)",
                                isSelected: model.current.url.standardizedFileURL == place.url.standardizedFileURL,
                                help: place.url.path,
                                action: { model.openPlace(place.url, inOther: NSEvent.modifierFlags.contains(.command)) }
                            ) {
                                Image(nsImage: FileIconCache.pathIcon(for: place.url.path))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                Text(place.name).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contextMenu {
                                Button(L("在新标签页中打开")) { model.openInNewTab(place.url) }
                            }
                        }
                    }
                }
            }
        case .locations:
            VStack(alignment: .leading, spacing: 1) {
                reorderableHeader(L("位置"), section: section)
                if !isCollapsed(section) {
                    ForEach(SidebarLocation.allCases) { location in
                        if location == .disk,
                           let disk = model.volumes.first(where: { $0.url.path == "/" }) {
                            VolumeSidebarRow(volume: disk, finderIconName: location.finderIconName)
                        } else {
                            sidebarLocationRow(location)
                        }
                    }
                    ForEach(model.volumes.filter { !$0.isNetwork && $0.url.path != "/" }) { volume in
                        VolumeSidebarRow(volume: volume)
                    }
                }
            }
        case .network:
            if model.volumes.contains(where: \.isNetwork) {
                VStack(alignment: .leading, spacing: 1) {
                    reorderableHeader(L("网络与已连接服务器"), section: section)
                    if !isCollapsed(section) {
                        ForEach(model.volumes.filter(\.isNetwork)) { volume in
                            VolumeSidebarRow(volume: volume)
                        }
                    }
                }
            } else {
                EmptyView()
            }
        case .tags:
            VStack(alignment: .leading, spacing: 1) {
                reorderableHeader(L("标签"), section: section)
                if !isCollapsed(section) {
                    if model.tagGroups.isEmpty {
                        Text(L("无标签"))
                            .foregroundStyle(.secondary)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                    } else {
                        ForEach(model.tagGroups) { tag in
                            sidebarItemRow(
                                id: "tag:\(tag.id)",
                                isSelected: model.current.activeTag?.id == tag.id,
                                help: L("显示标签“\(tag.name)”的项目", "Show items tagged \"\(tag.name)\""),
                                action: { model.openTag(tag) }
                            ) {
                                Circle()
                                    .fill(tagColor(tag.color))
                                    .frame(width: 10, height: 10)
                                Text(tag.name).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        sidebarItemRow(
                            id: "tag:__all__",
                            isSelected: model.current.showingAllTags,
                            help: L("浏览并管理所有 Finder 标签", "Browse and manage all Finder tags"),
                            action: { model.openAllTags() }
                        ) {
                            Image(systemName: "tag")
                                .font(.system(size: 11))
                                .foregroundStyle(model.current.showingAllTags ? Color.accentColor : .secondary)
                                .frame(width: 12)
                            Text(L("所有标签…", "All Tags…"))
                                .foregroundStyle(model.current.showingAllTags ? .primary : .secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private func sidebarItemRow<Content: View>(
        id: String,
        isSelected: Bool,
        help: String,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 7) {
            content()
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: favoriteRowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected
                ? Color.primary.opacity(0.11)
                : (hoveredRowID == id ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredRowID = inside ? id : (hoveredRowID == id ? nil : hoveredRowID)
        }
        .onTapGesture(perform: action)
        .help(help)
    }

    private func reorderableHeader(_ title: String, section: SidebarSection) -> some View {
        let hovered = hoveredGroup == section.id
        let showChevron = hovered || isCollapsed(section)
        return HStack(spacing: 2) {
            HStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onDrag { model.sidebarSectionProvider(for: section) }

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    toggleCollapsed(section)
                }
            } label: {
                Image(systemName: isCollapsed(section) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(showChevron ? 1 : 0)
            .animation(.easeInOut(duration: 0.14), value: showChevron)
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 24)
        .background(
            dropTargetSection == section ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 5)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredGroup = inside ? section.id : (hoveredGroup == section.id ? nil : hoveredGroup)
        }
        .onDrop(
            of: [WorkspaceModel.sidebarSectionDrag],
            isTargeted: Binding(
                get: { dropTargetSection == section },
                set: { dropTargetSection = $0 ? section : nil }
            )
        ) { acceptSectionDrop($0, before: section) }
    }

    private func sidebarLocationRow(_ location: SidebarLocation) -> some View {
        let isSelected = location.url.map { model.current.url.standardizedFileURL == $0.standardizedFileURL } ?? false
        return sidebarItemRow(
            id: "location:\(location.id)",
            isSelected: isSelected,
            help: location.url?.path ?? location.title,
            action: { model.openSidebarLocation(location, inOther: NSEvent.modifierFlags.contains(.command)) }
        ) {
            Image(nsImage: FinderSidebarIcons.image(named: location.finderIconName))
                .resizable()
                .frame(width: 16, height: 16)
            Text(L(location.title)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .contextMenu {
            if let url = location.url {
                Button(L("在新标签页中打开")) { model.openInNewTab(url) }
            }
        }
    }

    private func favoriteGroupHeader(_ group: String, section: SidebarSection) -> some View {
        let showAction = hoveredGroup == section.id || activePopoverGroup == group
        let showChevron = showAction || isCollapsed(section)
        return HStack(spacing: 2) {
            HStack(spacing: 0) {
                Text(L(group))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onDrag { model.sidebarSectionProvider(for: .favoriteGroup(group)) }

            Button {
                activePopoverGroup = (activePopoverGroup == group) ? nil : group
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(activePopoverGroup == group ? Color.accentColor : Color.secondary)
                    .frame(width: 18, height: 18)
                    .background(
                        activePopoverGroup == group ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06),
                        in: Circle()
                    )
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(showAction ? 1 : 0)
            .animation(.easeInOut(duration: 0.14), value: showAction)
            .help(L("收藏当前文件夹或管理分组"))
            .popover(
                isPresented: Binding(
                    get: { activePopoverGroup == group },
                    set: { if !$0 && activePopoverGroup == group { activePopoverGroup = nil } }
                ),
                arrowEdge: .trailing
            ) {
                SidebarGroupPopover(
                    group: group,
                    currentFolderName: model.current.leafName,
                    isDefaultGroup: group == "个人收藏",
                    onAddCurrent: {
                        activePopoverGroup = nil
                        model.addSidebarFavorite(model.current.url, groupName: group)
                    },
                    onNewGroup: {
                        activePopoverGroup = nil
                        groupToRename = nil
                        groupName = ""
                        showingGroupPrompt = true
                    },
                    onRenameGroup: {
                        activePopoverGroup = nil
                        groupToRename = group
                        groupName = group
                        showingGroupPrompt = true
                    },
                    onDeleteGroup: {
                        activePopoverGroup = nil
                        model.removeSidebarFavoriteGroup(group)
                    }
                )
            }
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    toggleCollapsed(section)
                }
            } label: {
                Image(systemName: isCollapsed(section) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(showChevron ? 1 : 0)
            .animation(.easeInOut(duration: 0.14), value: showChevron)
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 24)
        .background(
            dropTargetSection == .favoriteGroup(group) ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 5)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredGroup = inside ? section.id : (hoveredGroup == section.id ? nil : hoveredGroup)
        }
        .contextMenu {
            Button(L("收藏当前文件夹（\(model.current.leafName)）", "Add Current Folder (\(model.current.leafName))")) {
                model.addSidebarFavorite(model.current.url, groupName: group)
            }
            Button(L("新建收藏夹组…")) {
                groupToRename = nil
                groupName = ""
                showingGroupPrompt = true
            }
            if group != "个人收藏" {
                Divider()
                Button(L("重命名组…")) {
                    groupToRename = group
                    groupName = group
                    showingGroupPrompt = true
                }
                Button(L("删除组"), role: .destructive) { model.removeSidebarFavoriteGroup(group) }
            }
        }
        .onDrop(
            of: groupDropTypes,
            isTargeted: Binding(
                get: { dropTargetSection == .favoriteGroup(group) },
                set: { dropTargetSection = $0 ? .favoriteGroup(group) : nil }
            )
        ) { acceptDrop($0, in: group, beforeSection: .favoriteGroup(group)) }
    }

    private func favoriteRow(_ favorite: SidebarFavorite, in group: String) -> some View {
        let exists = model.sidebarFavoriteExists(favorite)
        let rowID = "fav:\(favorite.id.uuidString)"
        let isSelected = model.current.url.standardizedFileURL == favorite.url.standardizedFileURL
        return HStack(spacing: 7) {
            if favorite.symbol.hasPrefix("finder:") {
                Image(nsImage: FinderSidebarIcons.image(named: String(favorite.symbol.dropFirst("finder:".count))))
                    .resizable()
                    .frame(width: 16, height: 16)
            } else if exists {
                Image(nsImage: FileIconCache.pathIcon(for: favorite.url.path))
                    .resizable()
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: favorite.symbol)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.secondary)
            }
            Text(L(favorite.name))
                .lineLimit(1)
            Spacer(minLength: 0)
            if !exists {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .imageScale(.small)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: favoriteRowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected
                ? Color.primary.opacity(0.11)
                : (hoveredRowID == rowID ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .opacity(draggingFavoriteID == favorite.id ? 0.45 : 1)
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredRowID = inside ? rowID : (hoveredRowID == rowID ? nil : hoveredRowID)
        }
        .onTapGesture {
            model.openSidebarFavorite(favorite, inOther: NSEvent.modifierFlags.contains(.command))
        }
        .help(favorite.url.path)
        .contextMenu {
            Button(L("在新标签页中打开")) { model.openInNewTab(favorite.url) }
            Divider()
            Button(L("编辑或修复收藏…")) { editingFavorite = favorite }
            Button(L("移除收藏"), role: .destructive) { model.removeSidebarFavorite(favorite.id) }
        }
        .onDrag {
            draggingFavoriteID = favorite.id
            return model.sidebarFavoriteProvider(for: favorite)
        }
        .onDrop(
            of: favoriteDropTypes,
            delegate: SidebarFavoriteRowDropDelegate(
                acceptedTypes: favoriteDropTypes,
                moveTypes: [WorkspaceModel.sidebarFavoriteDrag],
                rowHeight: favoriteRowHeight,
                updateTarget: { isTargeted, isAfter in
                    dropTargetFavorite = isTargeted ? favorite.id : (dropTargetFavorite == favorite.id ? nil : dropTargetFavorite)
                    if isTargeted { dropAfterFavorite = isAfter }
                },
                handleDrop: { providers, isAfter in
                    let draggedID = draggingFavoriteID
                    draggingFavoriteID = nil
                    if let draggedID,
                       providers.contains(where: { $0.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarFavoriteDrag.identifier) }) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.moveSidebarFavorite(
                                draggedID,
                                toGroup: group,
                                before: isAfter ? nil : favorite.id,
                                after: isAfter ? favorite.id : nil
                            )
                        }
                        return true
                    }
                    return acceptDrop(
                        providers,
                        in: group,
                        before: isAfter ? nil : favorite.id,
                        after: isAfter ? favorite.id : nil
                    )
                }
            )
        )
        .overlay(alignment: dropAfterFavorite ? .bottom : .top) {
            if dropTargetFavorite == favorite.id && draggingFavoriteID != favorite.id {
                insertionIndicator
                    .offset(y: dropAfterFavorite ? 1 : -1)
            }
        }
    }

    private func acceptDrop(
        _ providers: [NSItemProvider],
        in group: String,
        before favoriteID: UUID? = nil,
        after afterFavoriteID: UUID? = nil,
        beforeSection: SidebarSection? = nil
    ) -> Bool {
        draggingFavoriteID = nil
        let validProviders = providers.filter { provider in
            groupDropTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
        }
        for provider in validProviders {
            if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarSectionDrag.identifier) {
                _ = acceptSectionDrop([provider], before: beforeSection)
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarFavoriteDrag.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarFavoriteDrag.identifier) { data, error in
                    guard let data,
                          let value = String(data: data, encoding: .utf8),
                          let id = UUID(uuidString: value) else {
                        DispatchQueue.main.async {
                            model.show(error?.localizedDescription ?? "无法读取收藏拖放项目")
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.moveSidebarFavorite(
                                id,
                                toGroup: group,
                                before: favoriteID,
                                after: afterFavoriteID
                            )
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier) {
                receiveInternalDrop(
                    provider,
                    type: WorkspaceModel.fileDrag,
                    in: group,
                    before: favoriteID,
                    after: afterFavoriteID
                )
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.directoryProxy.identifier) {
                receiveInternalDrop(
                    provider,
                    type: WorkspaceModel.directoryProxy,
                    in: group,
                    before: favoriteID,
                    after: afterFavoriteID
                )
            } else {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, error in
                    guard let data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          url.isFileURL else {
                        DispatchQueue.main.async {
                            model.show(error?.localizedDescription ?? "无法读取拖放的文件位置")
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.moveSidebarFavorite(
                                url,
                                toGroup: group,
                                before: favoriteID,
                                after: afterFavoriteID
                            )
                        }
                    }
                }
            }
        }
        return !validProviders.isEmpty
    }

    private func acceptSectionDrop(_ providers: [NSItemProvider], before target: SidebarSection?) -> Bool {
        let validProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarSectionDrag.identifier)
        }
        for provider in validProviders {
            provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarSectionDrag.identifier) { data, error in
                guard let data, let section = try? JSONDecoder().decode(SidebarSection.self, from: data) else {
                    DispatchQueue.main.async {
                        model.show(error?.localizedDescription ?? "无法读取侧栏分组")
                    }
                    return
                }
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        model.moveSidebarSection(section, before: target)
                    }
                }
            }
        }
        return !validProviders.isEmpty
    }

    private func receiveInternalDrop(
        _ provider: NSItemProvider,
        type: UTType,
        in group: String,
        before favoriteID: UUID?,
        after afterFavoriteID: UUID?
    ) {
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
            guard let data, let urls = try? JSONDecoder().decode([URL].self, from: data), !urls.isEmpty else {
                DispatchQueue.main.async {
                    model.show(error?.localizedDescription ?? "无法读取窗口中的拖放项目")
                }
                return
            }
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.15)) {
                    for url in urls where url.isFileURL {
                        model.moveSidebarFavorite(
                            url,
                            toGroup: group,
                            before: favoriteID,
                            after: afterFavoriteID
                        )
                    }
                }
            }
        }
    }
}

private struct SidebarFavoriteRowDropDelegate: DropDelegate {
    let acceptedTypes: [UTType]
    let moveTypes: [UTType]
    let rowHeight: CGFloat
    let updateTarget: (Bool, Bool) -> Void
    let handleDrop: ([NSItemProvider], Bool) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: acceptedTypes)
    }

    func dropEntered(info: DropInfo) {
        updateTarget(true, info.location.y >= rowHeight / 2)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let isAfter = info.location.y >= rowHeight / 2
        updateTarget(true, isAfter)
        let operation: DropOperation = info.hasItemsConforming(to: moveTypes) ? .move : .copy
        return DropProposal(operation: operation)
    }

    func dropExited(info: DropInfo) {
        updateTarget(false, false)
    }

    func performDrop(info: DropInfo) -> Bool {
        let isAfter = info.location.y >= rowHeight / 2
        updateTarget(false, false)
        return handleDrop(info.itemProviders(for: acceptedTypes), isAfter)
    }
}

@MainActor
private struct VolumeSidebarRow: View {
    @EnvironmentObject private var model: WorkspaceModel
    let volume: VolumeInfo
    let finderIconName: String?
    @State private var hovered = false

    init(volume: VolumeInfo, finderIconName: String? = nil) {
        self.volume = volume
        self.finderIconName = finderIconName
    }

    private var capacity: Double { Double(max(volume.total, 1)) }
    private var used: Double { Double(max(0, volume.total - volume.free)) }
    private var isSelected: Bool { model.current.url.standardizedFileURL == volume.url.standardizedFileURL }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                HStack(spacing: 7) {
                    if let finderIconName {
                        Image(nsImage: FinderSidebarIcons.image(named: finderIconName))
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(nsImage: FileIconCache.pathIcon(for: volume.url.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                    Text(volume.name)
                        .font(.system(size: 13))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if volume.readOnly {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .help(L("只读卷", "Read-only volume"))
                }
                if volume.ejectable {
                    Button {
                        eject()
                    } label: {
                        Image(systemName: "eject").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help(L("推出 \(volume.name)", "Eject \(volume.name)"))
                }
            }
            HStack(spacing: 6) {
                Text(L("\(FileService.formatBytes(volume.free)) 可用", "\(FileService.formatBytes(volume.free)) available"))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                ProgressView(value: min(used, capacity), total: capacity)
                    .controlSize(.mini)
                    .help(L(
                        "已用 \(FileService.formatBytes(volume.total - volume.free))，共 \(FileService.formatBytes(volume.total))",
                        "Used \(FileService.formatBytes(volume.total - volume.free)) of \(FileService.formatBytes(volume.total))"
                    ))
            }
            .padding(.leading, 23)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            isSelected
                ? Color.primary.opacity(0.11)
                : (hovered ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture {
            model.openPlace(volume.url, inOther: NSEvent.modifierFlags.contains(.command))
        }
        .contextMenu {
            Button(L("在新标签页中打开")) { model.openInNewTab(volume.url) }
        }
        .help(volume.url.path)
    }

    private func eject() {
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
                }.value
                model.refreshPlaces()
                model.reloadAffected([volume.url])
            } catch {
                model.show(error.localizedDescription)
            }
        }
    }
}

@MainActor
private struct SidebarFavoriteEditor: View {
    let favorite: SidebarFavorite
    let groups: [String]
    let onSave: (SidebarFavorite) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var path: String
    @State private var groupName: String
    @State private var symbol: String
    @State private var error: String?

    init(favorite: SidebarFavorite, groups: [String], onSave: @escaping (SidebarFavorite) -> Void) {
        self.favorite = favorite
        self.groups = groups
        self.onSave = onSave
        _name = State(initialValue: favorite.name)
        _path = State(initialValue: favorite.url.path)
        _groupName = State(initialValue: favorite.groupName)
        _symbol = State(initialValue: favorite.symbol)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("编辑侧栏收藏", "Edit Sidebar Favorite")).font(.headline)
            TextField(L("显示名称", "Display Name"), text: $name)
            TextField(L("本地路径", "Local Path"), text: $path)
                .font(.system(.body, design: .monospaced))
            TextField(L("收藏夹组", "Favorite Group"), text: $groupName)
            TextField(L("SF Symbol / Finder 图标标识", "SF Symbol / Finder Icon Name"), text: $symbol)
            if !groups.isEmpty {
                Text(L("已有分组：" + groups.joined(separator: "、"), "Existing groups: " + groups.joined(separator: ", ")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("保存")) { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
    }

    private func save() {
        let normalizedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = normalizedPath.hasPrefix("file:")
            ? URL(string: normalizedPath)
            : URL(fileURLWithPath: normalizedPath)
        guard let url, url.isFileURL, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "请输入有效的名称、分组和本地路径"
            return
        }
        var updated = favorite
        updated.name = name
        updated.url = url
        updated.groupName = groupName
        updated.symbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "folder" : symbol
        onSave(updated)
        dismiss()
    }
}

func tagColor(_ color: TagColor) -> Color {
    switch color {
    case .red: return .red
    case .orange: return .orange
    case .yellow: return .yellow
    case .green: return .green
    case .blue: return .blue
    case .purple: return .purple
    case .gray: return .gray
    }
}

@MainActor
private struct SidebarGroupPopover: View {
    let group: String
    let currentFolderName: String
    let isDefaultGroup: Bool
    let onAddCurrent: () -> Void
    let onNewGroup: () -> Void
    let onRenameGroup: () -> Void
    let onDeleteGroup: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopoverActionRow(
                symbol: "folder.badge.plus",
                title: L("收藏当前文件夹"),
                subtitle: currentFolderName,
                action: onAddCurrent
            )
            PopoverActionRow(
                symbol: "rectangle.stack.badge.plus",
                title: L("新建收藏夹组…"),
                action: onNewGroup
            )
            if !isDefaultGroup {
                Divider()
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                PopoverActionRow(
                    symbol: "pencil",
                    title: L("重命名分组…"),
                    action: onRenameGroup
                )
                PopoverActionRow(
                    symbol: "trash",
                    title: L("删除分组"),
                    destructive: true,
                    action: onDeleteGroup
                )
            }
        }
        .padding(6)
        .frame(width: 224)
    }
}

@MainActor
private struct PopoverActionRow: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var destructive = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(destructive ? Color.red : (hovered ? Color.white : Color.accentColor))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5))
                        .foregroundStyle(destructive && !hovered ? Color.red : (hovered ? Color.white : Color.primary))
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(hovered ? Color.white.opacity(0.82) : Color.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                hovered ? (destructive ? Color.red : Color.accentColor) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
