import Foundation

struct AppItem: Identifiable, Hashable {
    let id: String // bundleIdentifier or path
    let name: String
    let path: String
    let bundleID: String
    let categoryType: String?
    let modificationDate: Date

    var url: URL {
        URL(fileURLWithPath: path)
    }
}

struct AppCategory: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var symbolName: String
    var appIDs: [String]

    init(id: UUID = UUID(), name: String, symbolName: String = "folder.fill", appIDs: [String] = []) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.appIDs = appIDs
    }
}

struct AppFolder: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var appIDs: [String]
    var coverAppID: String?
    var defaultAppID: String?
    var isAutoMerged: Bool
    var autoMergeKind: String?
    var isPinned: Bool

    init(
        id: UUID = UUID(),
        name: String,
        appIDs: [String],
        coverAppID: String? = nil,
        defaultAppID: String? = nil,
        isAutoMerged: Bool = true,
        autoMergeKind: String? = nil,
        isPinned: Bool = false
    ) {
        self.id = id
        self.name = name
        self.appIDs = appIDs
        self.coverAppID = coverAppID
        self.defaultAppID = defaultAppID
        self.isAutoMerged = isAutoMerged
        self.autoMergeKind = autoMergeKind ?? (isAutoMerged ? "icon" : nil)
        self.isPinned = isPinned
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        appIDs = try c.decode([String].self, forKey: .appIDs)
        coverAppID = try c.decodeIfPresent(String.self, forKey: .coverAppID)
        defaultAppID = try c.decodeIfPresent(String.self, forKey: .defaultAppID)
        isAutoMerged = try c.decodeIfPresent(Bool.self, forKey: .isAutoMerged) ?? true
        autoMergeKind = try c.decodeIfPresent(String.self, forKey: .autoMergeKind) ?? (isAutoMerged ? "icon" : nil)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }
}

struct AppDeckConfig: Codable {
    var categories: [AppCategory]
    var folders: [AppFolder]
    var pinnedAppIDs: [String]
    var hiddenAppIDs: [String]
    var isFullScreen: Bool
    var gridDensity: String // "compact", "standard", "large"
    var initializedDefaults: Bool
    var autoMergeSameIcon: Bool
    var autoMergeByName: Bool
    var mergeVersion: Int
    var customAppPaths: [String]
    var recentAppIDs: [String]
    var knownAppIDs: [String]
    var newlyInstalledAt: [String: TimeInterval]
    var stagedDeleteAppIDs: [String]

    static let empty = AppDeckConfig(
        categories: [],
        folders: [],
        pinnedAppIDs: [],
        hiddenAppIDs: [],
        isFullScreen: false,
        gridDensity: "standard",
        initializedDefaults: false,
        autoMergeSameIcon: true,
        autoMergeByName: false,
        mergeVersion: 2,
        customAppPaths: [],
        recentAppIDs: [],
        knownAppIDs: [],
        newlyInstalledAt: [:],
        stagedDeleteAppIDs: []
    )

    init(
        categories: [AppCategory],
        folders: [AppFolder],
        pinnedAppIDs: [String],
        hiddenAppIDs: [String],
        isFullScreen: Bool,
        gridDensity: String,
        initializedDefaults: Bool,
        autoMergeSameIcon: Bool,
        autoMergeByName: Bool = false,
        mergeVersion: Int = 2,
        customAppPaths: [String] = [],
        recentAppIDs: [String] = [],
        knownAppIDs: [String] = [],
        newlyInstalledAt: [String: TimeInterval] = [:],
        stagedDeleteAppIDs: [String] = []
    ) {
        self.categories = categories
        self.folders = folders
        self.pinnedAppIDs = pinnedAppIDs
        self.hiddenAppIDs = hiddenAppIDs
        self.isFullScreen = isFullScreen
        self.gridDensity = gridDensity
        self.initializedDefaults = initializedDefaults
        self.autoMergeSameIcon = autoMergeSameIcon
        self.autoMergeByName = autoMergeByName
        self.mergeVersion = mergeVersion
        self.customAppPaths = customAppPaths
        self.recentAppIDs = recentAppIDs
        self.knownAppIDs = knownAppIDs
        self.newlyInstalledAt = newlyInstalledAt
        self.stagedDeleteAppIDs = stagedDeleteAppIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        categories = try c.decodeIfPresent([AppCategory].self, forKey: .categories) ?? []
        folders = try c.decodeIfPresent([AppFolder].self, forKey: .folders) ?? []
        pinnedAppIDs = try c.decodeIfPresent([String].self, forKey: .pinnedAppIDs) ?? []
        hiddenAppIDs = try c.decodeIfPresent([String].self, forKey: .hiddenAppIDs) ?? []
        isFullScreen = try c.decodeIfPresent(Bool.self, forKey: .isFullScreen) ?? false
        gridDensity = try c.decodeIfPresent(String.self, forKey: .gridDensity) ?? "standard"
        initializedDefaults = try c.decodeIfPresent(Bool.self, forKey: .initializedDefaults) ?? false
        autoMergeSameIcon = try c.decodeIfPresent(Bool.self, forKey: .autoMergeSameIcon) ?? true
        autoMergeByName = try c.decodeIfPresent(Bool.self, forKey: .autoMergeByName) ?? false
        mergeVersion = try c.decodeIfPresent(Int.self, forKey: .mergeVersion) ?? 1
        customAppPaths = try c.decodeIfPresent([String].self, forKey: .customAppPaths) ?? []
        recentAppIDs = try c.decodeIfPresent([String].self, forKey: .recentAppIDs) ?? []
        knownAppIDs = try c.decodeIfPresent([String].self, forKey: .knownAppIDs) ?? []
        newlyInstalledAt = try c.decodeIfPresent([String: TimeInterval].self, forKey: .newlyInstalledAt) ?? [:]
        stagedDeleteAppIDs = try c.decodeIfPresent([String].self, forKey: .stagedDeleteAppIDs) ?? []
    }
}

enum SidebarSelection: Hashable {
    case all
    case pinned
    case uncategorized
    case category(UUID)
    case hidden
}

enum GridEntry: Identifiable {
    case app(AppItem)
    case folder(AppFolder, [AppItem], coverItem: AppItem)

    var id: String {
        switch self {
        case .app(let item):
            return "app:\(item.id)"
        case .folder(let folder, _, _):
            return "folder:\(folder.id.uuidString)"
        }
    }
}
