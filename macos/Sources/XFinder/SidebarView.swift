import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SidebarView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @State private var editingFavorite: SidebarFavorite?
    @State private var showingGroupPrompt = false
    @State private var groupName = ""
    @State private var groupToRename: String?
    @State private var dropTargetSection: SidebarSection?
    @State private var dropTargetFavorite: UUID?
    @State private var dropAfterFavorite = false

    private let favoriteDropTypes: [UTType] = [
        .fileURL,
        WorkspaceModel.fileDrag,
        WorkspaceModel.directoryProxy,
        WorkspaceModel.sidebarFavoriteDrag,
    ]
    private var groupDropTypes: [UTType] { favoriteDropTypes + [WorkspaceModel.sidebarSectionDrag] }

    var body: some View {
        List {
            ForEach(model.sidebarSectionOrder) { section in
                sidebarSection(section)
            }
            Text("拖到此处放在末尾")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .onDrop(of: [WorkspaceModel.sidebarSectionDrag], isTargeted: nil) {
                    acceptSectionDrop($0, before: nil)
                }
        }
        .listStyle(.sidebar)
        .sheet(item: $editingFavorite) { favorite in
            SidebarFavoriteEditor(favorite: favorite, groups: model.sidebarFavoriteGroups) {
                model.updateSidebarFavorite($0)
            }
        }
        .alert(groupToRename == nil ? "新建收藏夹组" : "重命名收藏夹组", isPresented: $showingGroupPrompt) {
            TextField("组名称", text: $groupName)
            Button("取消", role: .cancel) { groupToRename = nil }
            Button("保存") {
                if let groupToRename {
                    model.renameSidebarFavoriteGroup(groupToRename, to: groupName)
                } else {
                    model.addSidebarFavoriteGroup(groupName)
                }
                groupToRename = nil
            }
        } message: {
            Text("收藏夹组会保存在此 Mac 上。")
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
                Section {
                    if favorites.isEmpty {
                        Text("拖入文件夹以添加收藏")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(favorites) { favorite in
                        favoriteRow(favorite, in: group)
                    }
                } header: {
                    favoriteGroupHeader(group)
                }
            }
        case .recents:
            Section {
                if model.recents.isEmpty {
                    Text("无最近访问")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(model.recents) { place in
                        Button {
                            model.openPlace(place.url, inOther: NSEvent.modifierFlags.contains(.command))
                        } label: {
                            HStack(spacing: 7) {
                                Image(nsImage: FileIconCache.pathIcon(for: place.url.path))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                Text(place.name).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(place.url.path)
                    }
                }
            } header: {
                reorderableHeader("最近使用", section: section)
            }
        case .locations:
            Section {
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
            } header: {
                reorderableHeader("位置", section: section)
            }
        case .network:
            if model.volumes.contains(where: \.isNetwork) {
                Section {
                    ForEach(model.volumes.filter(\.isNetwork)) { volume in
                        VolumeSidebarRow(volume: volume)
                    }
                } header: {
                    reorderableHeader("网络与已连接服务器", section: section)
                }
            } else {
                EmptyView()
            }
        case .tags:
            Section {
                if model.tagGroups.isEmpty {
                    Text("无标签")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(model.tagGroups) { tag in
                        Button {
                            model.openTag(tag)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(tagColor(tag.color))
                                    .frame(width: 10, height: 10)
                                Text(tag.name)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("显示标签“\(tag.name)”的项目")
                    }
                }
            } header: {
                reorderableHeader("标签", section: section)
            }
        }
    }

    private func reorderableHeader(_ title: String, section: SidebarSection) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            Text(title)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .background(
            dropTargetSection == section ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
        .onDrag { model.sidebarSectionProvider(for: section) }
        .onDrop(
            of: [WorkspaceModel.sidebarSectionDrag],
            isTargeted: Binding(
                get: { dropTargetSection == section },
                set: { dropTargetSection = $0 ? section : nil }
            )
        ) { acceptSectionDrop($0, before: section) }
    }

    private func sidebarLocationRow(_ location: SidebarLocation) -> some View {
        Button {
            model.openSidebarLocation(location, inOther: NSEvent.modifierFlags.contains(.command))
        } label: {
            HStack(spacing: 7) {
                Image(nsImage: FinderSidebarIcons.image(named: location.finderIconName))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(location.title).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .help(location.url?.path ?? location.title)
    }

    private func favoriteGroupHeader(_ group: String) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            Text(group)
            Spacer(minLength: 0)
            Menu {
                Button("添加当前文件夹") { model.addSidebarFavorite(model.current.url, groupName: group) }
                Button("新建收藏夹组") {
                    groupToRename = nil
                    groupName = ""
                    showingGroupPrompt = true
                }
                if group != "个人收藏" {
                    Divider()
                    Button("重命名组") {
                        groupToRename = group
                        groupName = group
                        showingGroupPrompt = true
                    }
                    Button("删除组") { model.removeSidebarFavoriteGroup(group) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .background(
            dropTargetSection == .favoriteGroup(group) ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
        .onDrag { model.sidebarSectionProvider(for: .favoriteGroup(group)) }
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
        return HStack(spacing: 4) {
            Button {
                model.openSidebarFavorite(favorite, inOther: NSEvent.modifierFlags.contains(.command))
            } label: {
                HStack(spacing: 7) {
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
                    Text(favorite.name)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !exists {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .imageScale(.small)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(favorite.url.path)

            Image(systemName: "line.3.horizontal")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .contentShape(Rectangle())
                .help("拖移以重新排序")
        }
        .contextMenu {
            Button("编辑或修复收藏…") { editingFavorite = favorite }
            Button("移除收藏", role: .destructive) { model.removeSidebarFavorite(favorite.id) }
        }
        .onDrag { model.sidebarFavoriteProvider(for: favorite) }
        .onDrop(
            of: favoriteDropTypes,
            delegate: SidebarFavoriteRowDropDelegate(
                acceptedTypes: favoriteDropTypes,
                moveTypes: [WorkspaceModel.sidebarFavoriteDrag],
                rowHeight: 28,
                updateTarget: { isTargeted, isAfter in
                    dropTargetFavorite = isTargeted ? favorite.id : nil
                    dropAfterFavorite = isAfter
                },
                handleDrop: { providers, isAfter in
                    acceptDrop(
                        providers,
                        in: group,
                        before: isAfter ? nil : favorite.id,
                        after: isAfter ? favorite.id : nil
                    )
                }
            )
        )
        .overlay(alignment: dropAfterFavorite ? .bottom : .top) {
            if dropTargetFavorite == favorite.id {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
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
                        model.moveSidebarFavorite(
                            id,
                            toGroup: group,
                            before: favoriteID,
                            after: afterFavoriteID
                        )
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
                    model.moveSidebarSection(section, before: target)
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

    init(volume: VolumeInfo, finderIconName: String? = nil) {
        self.volume = volume
        self.finderIconName = finderIconName
    }

    private var capacity: Double { Double(max(volume.total, 1)) }
    private var used: Double { Double(max(0, volume.total - volume.free)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Button {
                    model.openPlace(volume.url, inOther: NSEvent.modifierFlags.contains(.command))
                } label: {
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
                        Text(volume.name).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help(volume.url.path)
                Spacer(minLength: 0)
                if volume.readOnly {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .help("只读卷")
                }
                if volume.ejectable {
                    Button {
                        eject()
                    } label: {
                        Image(systemName: "eject").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("推出 " + volume.name)
                }
            }
            HStack(spacing: 6) {
                Text("\(FileService.formatBytes(volume.free)) 可用")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                ProgressView(value: min(used, capacity), total: capacity)
                    .controlSize(.mini)
                    .help("已用 \(FileService.formatBytes(volume.total - volume.free))，共 \(FileService.formatBytes(volume.total))")
            }
            .padding(.leading, 23)
        }
        .padding(.vertical, 2)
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
            Text("编辑侧栏收藏").font(.headline)
            TextField("显示名称", text: $name)
            TextField("本地路径", text: $path)
                .font(.system(.body, design: .monospaced))
            TextField("收藏夹组", text: $groupName)
            TextField("SF Symbol / Finder 图标标识", text: $symbol)
            if !groups.isEmpty {
                Text("已有分组：" + groups.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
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
