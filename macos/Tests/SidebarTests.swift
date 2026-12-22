import XCTest
import UniformTypeIdentifiers
@testable import XFinder

@MainActor
final class SidebarTests: XCTestCase {
    func testFinderTagColorEncodingIsPreserved() {
        let tag = FinderTag(resourceName: "Project Blue\n4\n0")

        XCTAssertEqual(tag.name, "Project Blue")
        XCTAssertEqual(tag.color, .blue)
        XCTAssertEqual(tag.resourceName, "Project Blue\n4")
    }

    func testFinderTagStripsColorlessAndRepeatedTrailingZeroes() {
        let colorless = FinderTag(resourceName: "Plain\n0")
        XCTAssertEqual(colorless.name, "Plain")
        XCTAssertEqual(colorless.color, .gray)

        let doublySuffixed = FinderTag(resourceName: "Project Blue\n4\n0\n0")
        XCTAssertEqual(doublySuffixed.name, "Project Blue")
        XCTAssertEqual(doublySuffixed.color, .blue)
        XCTAssertEqual(doublySuffixed.resourceName, "Project Blue\n4")

        let literalZero = FinderTag(resourceName: "0")
        XCTAssertEqual(literalZero.name, "0")
        XCTAssertEqual(literalZero.color, .gray)
    }

    func testFinderTagResolvedResourceNamesCloseRoundTrip() {
        let encoded = FinderTag.resolvedResourceNames(
            for: ["Project Blue", "Plain", "Fresh"],
            existing: ["Project Blue\n4\n0", "Plain\n0"],
            newTagColor: .green
        )

        XCTAssertEqual(encoded, ["Project Blue\n4", "Plain\n1", "Fresh\n2"])
    }

    func testTagFallbackRunsOnlyWhenSpotlightFailsOrReturnsEmpty() {
        XCTAssertFalse(FileService.shouldScanTagFallback(spotlightSucceeded: true, spotlightResultCount: 1))
        XCTAssertTrue(FileService.shouldScanTagFallback(spotlightSucceeded: true, spotlightResultCount: 0))
        XCTAssertTrue(FileService.shouldScanTagFallback(spotlightSucceeded: false, spotlightResultCount: 0))
        XCTAssertTrue(FileService.shouldScanTagFallback(spotlightSucceeded: false, spotlightResultCount: 5))
    }

    func testSpotlightTagGroupsDeduplicateAndPreserveFinderColors() {
        let groups = FileService.tagGroups(from: [
            "Blue\n4",
            "Orange\n7",
            "Blue\n4",
            "Uncolored",
        ])

        XCTAssertEqual(groups.map(\.resourceName), ["Blue\n4", "Orange\n7", "Uncolored"])
        XCTAssertEqual(groups.map(\.color), [.blue, .orange, .gray])
    }

    func testSpotlightMdfindQueryMatchesColorSuffixAndEscapesLiterals() {
        XCTAssertEqual(
            SpotlightTagQuery.mdfindQuery(named: "Project"),
            #"kMDItemUserTags == "Project*""#
        )
        XCTAssertEqual(
            SpotlightTagQuery.mdfindQuery(named: #"A*"B"#),
            #"kMDItemUserTags == "A\*\"B*""#
        )
    }

    func testFinderTagColorRoundTripsThroughMacOSResourceValues() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-tag-\(UUID().uuidString).txt")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: Data()))
        defer { try? FileManager.default.removeItem(at: file) }

        let requestedTag = FinderTag(name: "Sidebar Test", color: .blue)
        try (file as NSURL).setResourceValues([URLResourceKey.tagNamesKey: [requestedTag.resourceName]])
        let fallbackTags = try file.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        let storedTags = FileService.tagResourceNames(for: file, fallback: fallbackTags)
        let storedTag = try XCTUnwrap(storedTags.first { FinderTag(resourceName: $0).name == requestedTag.name })

        XCTAssertEqual(FinderTag(resourceName: storedTag).color, .blue)
    }

    func testSidebarFavoritePersistsItsLocalURLAndGroup() throws {
        let favorite = SidebarFavorite(
            name: "工作",
            url: URL(fileURLWithPath: "/tmp/work"),
            symbol: "folder",
            groupName: "项目"
        )

        let data = try JSONEncoder().encode(SidebarPreferences(favorites: [favorite], groups: ["个人收藏", "项目"]))
        let restored = try JSONDecoder().decode(SidebarPreferences.self, from: data)

        XCTAssertEqual(restored.favorites, [favorite])
        XCTAssertEqual(restored.groups, ["个人收藏", "项目"])
    }

    func testFinderSidebarDefaultsUseNativeFavoritesAndLocations() throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        defaults.removeObject(forKey: key)
        let model = WorkspaceModel()

        XCTAssertEqual(
            model.sidebarFavorites.map(\.name),
            ["应用程序", "影片", "桌面", "文稿", "下载"]
        )
        XCTAssertEqual(
            model.sidebarFavorites.map(\.symbol),
            [
                "finder:SidebarApplicationsFolder",
                "finder:SidebarMoviesFolder",
                "finder:SidebarDesktopFolder",
                "finder:SidebarDocumentsFolder",
                "finder:SidebarDownloadsFolder",
            ]
        )
        XCTAssertEqual(
            SidebarLocation.allCases,
            [.iCloudDrive, .home, .disk, .airDrop, .network, .trash]
        )

        let iconDirectory = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources"
        let iconNames = FileService.favorites().compactMap { place in
            switch place.name {
            case "应用程序": "SidebarApplicationsFolder"
            case "影片": "SidebarMoviesFolder"
            case "桌面": "SidebarDesktopFolder"
            case "文稿": "SidebarDocumentsFolder"
            case "下载": "SidebarDownloadsFolder"
            default: nil
            }
        } + SidebarLocation.allCases.map(\.finderIconName)
        for iconName in iconNames {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: "\(iconDirectory)/\(iconName).icns"),
                "Missing Finder sidebar icon \(iconName)"
            )
        }
        let finderApplicationsDirectory = "/System/Library/CoreServices/Finder.app/Contents/Applications"
        for applicationName in SidebarLocation.allCases.compactMap(\.finderApplicationName) {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: "\(finderApplicationsDirectory)/\(applicationName)"),
                "Missing Finder location app \(applicationName)"
            )
        }
    }

    func testFavoriteFolderCanBeDroppedIntoAnotherGroupAndPositionPersists() async throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let emptyPreferences = SidebarPreferences(favorites: [], groups: ["个人收藏", "项目"])
        defaults.set(try JSONEncoder().encode(emptyPreferences), forKey: key)
        let model = WorkspaceModel()
        let first = URL(fileURLWithPath: "/tmp/xfinder-sidebar-first")
        let second = URL(fileURLWithPath: "/tmp/xfinder-sidebar-second")
        model.addSidebarFavorite(first)
        model.addSidebarFavorite(second)

        let firstFavorite = try XCTUnwrap(model.sidebarFavorites.first { $0.url == first })
        let secondFavorite = try XCTUnwrap(model.sidebarFavorites.first { $0.url == second })
        let provider = model.sidebarFavoriteProvider(for: secondFavorite)
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarFavoriteDrag.identifier))
        XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        let loaded = expectation(description: "favorite drag identity")
        provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarFavoriteDrag.identifier) { data, error in
            guard let data, let value = String(data: data, encoding: .utf8), let id = UUID(uuidString: value) else {
                XCTFail(error?.localizedDescription ?? "Invalid favorite drag payload")
                loaded.fulfill()
                return
            }
            XCTAssertEqual(id, secondFavorite.id)
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 2)

        model.moveSidebarFavorite(secondFavorite.id, toGroup: "项目", before: firstFavorite.id)

        XCTAssertEqual(model.sidebarFavorites.map(\.url), [second, first])
        XCTAssertEqual(model.sidebarFavorites.first?.groupName, "项目")

        let savedData = try XCTUnwrap(defaults.data(forKey: key))
        let saved = try JSONDecoder().decode(SidebarPreferences.self, from: savedData)
        XCTAssertEqual(saved.favorites.map(\.url), [second, first])
        XCTAssertEqual(saved.favorites.first?.groupName, "项目")
    }

    func testAlongsideAndAimusicFavoritesCanBeReorderedAndPersisted() throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let alongside = SidebarFavorite(
            name: "alongside",
            url: FileService.home.appendingPathComponent("alongside"),
            groupName: "个人收藏"
        )
        let aimusic = SidebarFavorite(
            name: "aimusic",
            url: FileService.home.appendingPathComponent("aimusic"),
            groupName: "个人收藏"
        )
        let preferences = SidebarPreferences(
            favorites: [alongside, aimusic],
            groups: ["个人收藏"],
            sectionOrder: [.favoriteGroup("个人收藏"), .recents, .locations, .network, .tags]
        )
        defaults.set(try JSONEncoder().encode(preferences), forKey: key)

        let model = WorkspaceModel()
        model.moveSidebarFavorites(in: "个人收藏", from: IndexSet(integer: 0), to: 2)

        XCTAssertEqual(model.sidebarFavorites.map(\.url), [aimusic.url, alongside.url])
        let savedData = try XCTUnwrap(defaults.data(forKey: key))
        let saved = try JSONDecoder().decode(SidebarPreferences.self, from: savedData)
        XCTAssertEqual(saved.favorites.map(\.url), [aimusic.url, alongside.url])

        let restoredModel = WorkspaceModel()
        XCTAssertEqual(restoredModel.sidebarFavorites.map(\.url), [aimusic.url, alongside.url])
    }

    func testWindowDragPublishesTypesAcceptedBySidebar() async throws {
        let url = URL(fileURLWithPath: "/tmp/xfinder-window-drag-folder")
        let entry = FileEntry(
            url: url,
            name: url.lastPathComponent,
            isDirectory: true,
            isSymlink: false,
            targetPath: nil,
            size: 0,
            modified: .distantPast,
            kind: "文件夹",
            hidden: false
        )
        let model = WorkspaceModel()
        let provider = model.fileProvider(for: entry, in: model.current)

        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier))
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        let loaded = expectation(description: "window drag URL payload")
        provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.fileDrag.identifier) { data, error in
            do {
                let payload = try XCTUnwrap(data)
                let urls = try JSONDecoder().decode([URL].self, from: payload)
                XCTAssertEqual(urls, [url])
            } catch {
                XCTFail(error.localizedDescription)
            }
            if let error { XCTFail(error.localizedDescription) }
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 2)
    }

    func testSidebarDragTypesAreExportedInAppMetadata() throws {
        let infoURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Info.plist")
        let plistData = try Data(contentsOf: infoURL)
        let propertyList = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        let info = try XCTUnwrap(propertyList as? [String: Any])
        let declarations = try XCTUnwrap(info["UTExportedTypeDeclarations"] as? [[String: Any]])
        let identifiers = Set(declarations.compactMap { $0["UTTypeIdentifier"] as? String })

        XCTAssertTrue(identifiers.contains(WorkspaceModel.sidebarFavoriteDrag.identifier))
        XCTAssertTrue(identifiers.contains(WorkspaceModel.sidebarSectionDrag.identifier))
    }

    func testSidebarSectionsCanBeReorderedAndPersisted() async throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let initialOrder: [SidebarSection] = [
            .favoriteGroup("个人收藏"),
            .recents,
            .locations,
            .network,
            .tags,
        ]
        let preferences = SidebarPreferences(
            favorites: [],
            groups: ["个人收藏"],
            sectionOrder: initialOrder
        )
        defaults.set(try JSONEncoder().encode(preferences), forKey: key)
        let model = WorkspaceModel()
        let provider = model.sidebarSectionProvider(for: .tags)
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(WorkspaceModel.sidebarSectionDrag.identifier))

        let loaded = expectation(description: "sidebar section drag payload")
        provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.sidebarSectionDrag.identifier) { data, error in
            do {
                let payload = try XCTUnwrap(data)
                let section = try JSONDecoder().decode(SidebarSection.self, from: payload)
                XCTAssertEqual(section, .tags)
            } catch {
                XCTFail(error.localizedDescription)
            }
            if let error { XCTFail(error.localizedDescription) }
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 2)

        model.moveSidebarSection(.tags, before: .locations)
        XCTAssertEqual(
            model.sidebarSectionOrder,
            [.favoriteGroup("个人收藏"), .recents, .tags, .locations, .network]
        )

        model.moveSidebarSection(.locations, before: .favoriteGroup("个人收藏"))
        XCTAssertEqual(
            model.sidebarSectionOrder,
            [.locations, .favoriteGroup("个人收藏"), .recents, .tags, .network]
        )

        let savedData = try XCTUnwrap(defaults.data(forKey: key))
        let saved = try JSONDecoder().decode(SidebarPreferences.self, from: savedData)
        XCTAssertEqual(saved.sectionOrder, model.sidebarSectionOrder)

        let restoredModel = WorkspaceModel()
        XCTAssertEqual(restoredModel.sidebarSectionOrder, model.sidebarSectionOrder)
    }

    func testLegacySidebarPreferencesUseDefaultSectionOrder() throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let legacyPreferences = Data(#"{"favorites":[],"groups":["个人收藏"]}"#.utf8)
        defaults.set(legacyPreferences, forKey: key)
        let model = WorkspaceModel()

        XCTAssertEqual(
            model.sidebarSectionOrder,
            [.favoriteGroup("个人收藏"), .recents, .locations, .network, .tags]
        )
        XCTAssertEqual(model.sidebarFavorites.map(\.name), FileService.favorites().map(\.name))

        let savedData = try XCTUnwrap(defaults.data(forKey: key))
        let saved = try JSONDecoder().decode(SidebarPreferences.self, from: savedData)
        XCTAssertEqual(saved.defaultsVersion, 1)
    }

    func testDefaultFavoritesMigrationPreservesCustomEntries() throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let customFavorite = SidebarFavorite(
            name: "自定义",
            url: URL(fileURLWithPath: "/tmp/xfinder-custom-sidebar-place"),
            groupName: "个人收藏"
        )
        let oldPreferences = SidebarPreferences(
            favorites: [customFavorite],
            groups: ["个人收藏"],
            defaultsVersion: 0
        )
        defaults.set(try JSONEncoder().encode(oldPreferences), forKey: key)

        let model = WorkspaceModel()
        XCTAssertTrue(model.sidebarFavorites.contains(customFavorite))
        XCTAssertEqual(
            Set(model.sidebarFavorites.map(\.url)),
            Set([customFavorite.url] + FileService.favorites().map(\.url))
        )
        XCTAssertEqual(model.sidebarFavorites.count, FileService.favorites().count + 1)

        let restoredModel = WorkspaceModel()
        XCTAssertEqual(restoredModel.sidebarFavorites, model.sidebarFavorites)
    }

    func testOlderSystemFavoritesMigrateToFinderDefaults() throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let home = FileService.home
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        let legacyFavorites = [
            SidebarFavorite(name: "家目录", url: home, symbol: "house", groupName: "个人收藏"),
            SidebarFavorite(name: "桌面", url: home.appendingPathComponent("Desktop"), symbol: "desktopcomputer"),
            SidebarFavorite(name: "文稿", url: home.appendingPathComponent("Documents"), symbol: "doc"),
            SidebarFavorite(name: "下载", url: home.appendingPathComponent("Downloads"), symbol: "arrow.down.circle"),
            SidebarFavorite(name: "应用程序", url: URL(fileURLWithPath: "/Applications"), symbol: "app"),
            SidebarFavorite(name: "iCloud 云盘", url: cloud, symbol: "icloud", groupName: "iCloud 云盘"),
        ]
        let oldPreferences = SidebarPreferences(
            favorites: legacyFavorites,
            groups: ["个人收藏", "iCloud 云盘"],
            sectionOrder: [.favoriteGroup("个人收藏"), .favoriteGroup("iCloud 云盘"), .recents, .locations, .network, .tags],
            defaultsVersion: 0
        )
        defaults.set(try JSONEncoder().encode(oldPreferences), forKey: key)

        let model = WorkspaceModel()
        XCTAssertEqual(model.sidebarFavorites.map(\.name), FileService.favorites().map(\.name))
        XCTAssertEqual(model.sidebarFavoriteGroups, ["个人收藏"])
        XCTAssertEqual(
            model.sidebarFavorites.map(\.symbol),
            [
                "finder:SidebarApplicationsFolder",
                "finder:SidebarMoviesFolder",
                "finder:SidebarDesktopFolder",
                "finder:SidebarDocumentsFolder",
                "finder:SidebarDownloadsFolder",
            ]
        )
    }
}
