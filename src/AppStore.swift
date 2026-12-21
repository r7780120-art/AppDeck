import AppKit
import Combine
import CoreServices
import Foundation

struct SearchSuggestion: Identifiable, Hashable {
    let id: String
    let title: String
    let matchCount: Int
    let isGroup: Bool
}

final class AppStore: ObservableObject {
    @Published var apps: [AppItem] = []
    @Published var config: AppDeckConfig = .empty
    @Published var selection: SidebarSelection = .pinned
    @Published var searchText: String = ""
    @Published var searchTokens: [String] = []
    @Published var isScanning: Bool = false
    @Published var cacheInfoText: String = ""
    @Published var lastUsedDates: [String: Date] = [:]
    @Published private(set) var recentRefreshTick: Int = 0

    private let configURL: URL
    private let fm = FileManager.default
    private var dirWatchers: [DispatchSourceFileSystemObject] = []
    private var watchDebounceWorkItem: DispatchWorkItem?

    init() {
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("AppDeck", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        configURL = dir.appendingPathComponent("config.json")

        loadConfig()
        refreshApps()
        startWatchingAppDirectories()
    }

    deinit {
        watchDebounceWorkItem?.cancel()
        for watcher in dirWatchers {
            watcher.cancel()
        }
    }

    func refreshApps() {
        guard !isScanning else { return }
        isScanning = true
        let shouldAutoMerge = config.autoMergeSameIcon
        let shouldAutoMergeByName = config.autoMergeByName
        let customPaths = config.customAppPaths
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scanned = AppScanner.scanApplications(customAppPaths: customPaths)
            var vectors: [String: [UInt8]] = [:]
            var lastUsed: [String: Date] = [:]
            for item in scanned {
                if shouldAutoMerge, let vec = IconCache.shared.iconVector(for: item) {
                    vectors[item.id] = vec
                }
                if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, item.url as CFURL),
                   let date = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) as? Date {
                    lastUsed[item.id] = date
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateNewlyInstalledTracking(with: scanned)
                self.apps = scanned
                self.lastUsedDates = lastUsed
                if !self.config.initializedDefaults {
                    self.populateDefaultCategories(from: scanned)
                }
                if self.config.mergeVersion < 2 {
                    self.config.folders.removeAll { $0.isAutoMerged }
                    self.config.mergeVersion = 2
                    self.saveConfig()
                }
                if shouldAutoMerge {
                    self.applySameIconMerging(apps: scanned, vectors: vectors)
                }
                if shouldAutoMergeByName {
                    self.applyNameFamilyMerging(apps: scanned)
                }
                self.isScanning = false
                self.updateCacheStats()
            }
        }
    }

    private func startWatchingAppDirectories() {
        let watchPaths = [
            "/Applications",
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        ]
        for path in watchPaths {
            guard fm.fileExists(atPath: path) else { continue }
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .extend],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                self?.scheduleAutoRefresh()
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            dirWatchers.append(source)
        }
    }

    private func scheduleAutoRefresh() {
        watchDebounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refreshApps()
        }
        watchDebounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func mergeSameIconAppsNow() {
        let currentApps = apps
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var vectors: [String: [UInt8]] = [:]
            for item in currentApps {
                if let vec = IconCache.shared.iconVector(for: item) {
                    vectors[item.id] = vec
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.config.folders.removeAll { $0.autoMergeKind == "icon" }
                self.applySameIconMerging(apps: currentApps, vectors: vectors)
                self.updateCacheStats()
            }
        }
    }

    func dissolveAllFolders() {
        for folder in config.folders where folder.isPinned {
            for appID in folder.appIDs where !config.pinnedAppIDs.contains(appID) {
                config.pinnedAppIDs.append(appID)
            }
        }
        config.folders.removeAll()
        saveConfig()
    }

    func toggleAutoMergeSameIcon() {
        config.autoMergeSameIcon.toggle()
        saveConfig()
        if config.autoMergeSameIcon {
            mergeSameIconAppsNow()
        }
    }

    func toggleAutoMergeByName() {
        config.autoMergeByName.toggle()
        saveConfig()
        if config.autoMergeByName {
            mergeByNameAppsNow()
        }
    }

    func mergeByNameAppsNow() {
        config.folders.removeAll { $0.autoMergeKind == "name" }
        applyNameFamilyMerging(apps: apps)
    }

    func updateCacheStats() {
        let stats = IconCache.shared.cacheStats()
        let mb = Double(stats.totalBytes) / (1024.0 * 1024.0)
        cacheInfoText = L("cache.stats", stats.fileCount, mb)
    }

    func rebuildIconCache() {
        IconCache.shared.clearCache()
        updateCacheStats()
        objectWillChange.send()
    }

    // MARK: - Filtering & Grid Entries

    func refreshRecentSnapshot() {
        recentRefreshTick &+= 1
    }

    var recentApps: [AppItem] {
        _ = recentRefreshTick
        let excludedSet = Set(config.hiddenAppIDs).union(config.stagedDeleteAppIDs)
        let visibleByID = Dictionary(
            uniqueKeysWithValues: apps.filter { !excludedSet.contains($0.id) }.map { ($0.id, $0) }
        )
        var result: [AppItem] = []
        var seen = Set<String>()

        func appendIfValid(_ id: String) {
            guard !seen.contains(id), let item = visibleByID[id] else { return }
            seen.insert(id)
            result.append(item)
        }

        // 1. AppDeck internal launch history (most recent first)
        for id in config.recentAppIDs {
            appendIfValid(id)
            if result.count >= 7 { return result }
        }

        // 2. Currently running regular GUI apps sorted by launchDate descending
        let selfBundleID = Bundle.main.bundleIdentifier
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != selfBundleID }
            .sorted { ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }
        for app in running {
            if let bid = app.bundleIdentifier {
                appendIfValid(bid)
            } else if let path = app.bundleURL?.standardizedFileURL.path {
                appendIfValid(path)
            }
            if result.count >= 7 { return result }
        }

        // 3. Spotlight kMDItemLastUsedDate fallback
        let byLastUsed = lastUsedDates.sorted { $0.value > $1.value }
        for (id, _) in byLastUsed {
            appendIfValid(id)
            if result.count >= 7 { return result }
        }

        return result
    }

    private func updateNewlyInstalledTracking(with scanned: [AppItem]) {
        let now = Date().timeIntervalSince1970
        let expiry: TimeInterval = 7 * 24 * 3600
        let scannedIDs = Set(scanned.map(\.id))
        var changed = false

        let beforeCount = config.newlyInstalledAt.count
        config.newlyInstalledAt = config.newlyInstalledAt.filter { id, ts in
            scannedIDs.contains(id) && (now - ts) < expiry
        }
        if config.newlyInstalledAt.count != beforeCount {
            changed = true
        }

        if config.knownAppIDs.isEmpty {
            config.knownAppIDs = scanned.map(\.id)
            changed = true
        } else {
            let knownSet = Set(config.knownAppIDs)
            let newItems = scanned.filter { !knownSet.contains($0.id) }
            if !newItems.isEmpty {
                for item in newItems {
                    config.newlyInstalledAt[item.id] = now
                }
                config.knownAppIDs = Array(knownSet.union(scannedIDs))
                changed = true
            }
        }

        if changed {
            saveConfig()
        }
    }

    private func scopeApps(for sel: SidebarSelection) -> [AppItem] {
        let hiddenSet = Set(config.hiddenAppIDs)
        let stagedSet = Set(config.stagedDeleteAppIDs)
        let excludedSet = hiddenSet.union(stagedSet)
        switch sel {
        case .all:
            let now = Date().timeIntervalSince1970
            let expiry: TimeInterval = 7 * 24 * 3600
            return apps
                .filter { !excludedSet.contains($0.id) }
                .sorted { a, b in
                    let ta = config.newlyInstalledAt[a.id].flatMap { (now - $0) < expiry ? $0 : nil }
                    let tb = config.newlyInstalledAt[b.id].flatMap { (now - $0) < expiry ? $0 : nil }
                    switch (ta, tb) {
                    case let (va?, vb?):
                        if va != vb { return va > vb }
                        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                    case (_?, nil):
                        return true
                    case (nil, _?):
                        return false
                    case (nil, nil):
                        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                    }
                }
        case .pinned:
            var pinnedSet = Set(config.pinnedAppIDs)
            for folder in config.folders where folder.isPinned {
                pinnedSet.formUnion(folder.appIDs)
            }
            return apps.filter { pinnedSet.contains($0.id) && !excludedSet.contains($0.id) }
        case .uncategorized:
            let categorizedSet = Set(config.categories.flatMap { $0.appIDs })
            return apps.filter { !categorizedSet.contains($0.id) && !excludedSet.contains($0.id) }
        case .category(let uuid):
            let ids = Set(config.categories.first(where: { $0.id == uuid })?.appIDs ?? [])
            return apps.filter { ids.contains($0.id) && !stagedSet.contains($0.id) }
        case .hidden:
            return apps.filter { hiddenSet.contains($0.id) && !stagedSet.contains($0.id) }
        }
    }

    var orderedTabSelections: [SidebarSelection] {
        [.pinned, .all] + config.categories.map { .category($0.id) } + [.uncategorized]
    }

    func switchTab(by delta: Int) {
        let tabs = orderedTabSelections
        guard !tabs.isEmpty else { return }
        if selection == .hidden {
            selection = .all
            return
        }
        guard let currentIndex = tabs.firstIndex(of: selection) else {
            selection = .all
            return
        }
        let nextIndex = max(0, min(tabs.count - 1, currentIndex + delta))
        guard nextIndex != currentIndex else { return }
        selection = tabs[nextIndex]
    }

    var hasActiveSearch: Bool {
        !searchTokens.isEmpty || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func addSearchToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !searchTokens.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            searchTokens.append(trimmed)
        }
        searchText = ""
    }

    func removeSearchToken(_ token: String) {
        searchTokens.removeAll { $0 == token }
    }

    func clearSearch() {
        searchTokens.removeAll()
        searchText = ""
    }

    var inlineCompletionMatch: AppItem? {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, selection != .hidden else { return nil }
        let appsList = visibleApps
        if let prefixMatch = appsList.first(where: { $0.name.lowercased().hasPrefix(query.lowercased()) }) {
            return prefixMatch
        }
        return appsList.first
    }

    var inlineGhostSuffix: String {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let match = inlineCompletionMatch else { return "" }
        if match.name.lowercased().hasPrefix(query.lowercased()) {
            return String(match.name.dropFirst(query.count))
        }
        return " — \(match.name)"
    }

    var searchSuggestions: [SearchSuggestion] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, selection != .hidden else { return [] }

        let scope = scopeApps(for: .all)
        let matched = scope.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.bundleID.localizedCaseInsensitiveContains(query)
        }

        var suggestions: [SearchSuggestion] = []
        var seenTitles = Set<String>()

        // 1. Group suggestions from folders matching query
        let scopeIDs = Set(scope.map(\.id))
        for folder in config.folders where folder.name.localizedCaseInsensitiveContains(query) {
            let count = folder.appIDs.filter { scopeIDs.contains($0) }.count
            if count >= 2 {
                let key = folder.name.lowercased()
                if !seenTitles.contains(key) {
                    seenTitles.insert(key)
                    suggestions.append(SearchSuggestion(id: "folder:\(folder.id.uuidString)", title: folder.name, matchCount: count, isGroup: true))
                }
            }
        }

        // 2. Family/root group suggestions when 2+ matched apps share a family root
        var rootGroups: [String: [AppItem]] = [:]
        for item in matched {
            let root = familyRootName(from: normalizeAppName(item.name))
            if isValidFamilyRoot(root) {
                rootGroups[root, default: []].append(item)
            }
        }
        for (_, group) in rootGroups where group.count >= 2 {
            let title = suggestedFolderName(for: group.sorted { $0.name.count < $1.name.count })
            let key = title.lowercased()
            if !seenTitles.contains(key) {
                seenTitles.insert(key)
                suggestions.append(SearchSuggestion(id: "group:\(key)", title: title, matchCount: group.count, isGroup: true))
            }
        }

        // 3. Individual app name suggestions (prefix match first)
        let sortedApps = matched.sorted { a, b in
            let aPref = a.name.lowercased().hasPrefix(query.lowercased())
            let bPref = b.name.lowercased().hasPrefix(query.lowercased())
            if aPref != bPref { return aPref }
            return a.name.count < b.name.count
        }
        for item in sortedApps {
            let key = item.name.lowercased()
            if !seenTitles.contains(key) {
                seenTitles.insert(key)
                suggestions.append(SearchSuggestion(id: "app:\(item.id)", title: item.name, matchCount: 1, isGroup: false))
            }
            if suggestions.count >= 6 { break }
        }

        return Array(suggestions.prefix(6))
    }

    var visibleApps: [AppItem] {
        let base = scopeApps(for: (hasActiveSearch && selection != .hidden) ? .all : selection)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty && searchTokens.isEmpty {
            return base
        }

        let terms = searchTokens + (query.isEmpty ? [] : [query])
        return base.filter { item in
            terms.contains { term in
                item.name.localizedCaseInsensitiveContains(term)
                    || item.bundleID.localizedCaseInsensitiveContains(term)
            }
        }
    }

    var visibleGridEntries: [GridEntry] {
        let items = visibleApps
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if selection == .hidden {
            return items.map { .app($0) }
        }

        if hasActiveSearch {
            let scope = scopeApps(for: .all)
            let scopeByID = Dictionary(uniqueKeysWithValues: scope.map { ($0.id, $0) })
            let matchedAppIDs = Set(items.map { $0.id })
            let terms = searchTokens + (query.isEmpty ? [] : [query])
            var entries: [GridEntry] = []

            for folder in config.folders {
                let folderMatches = terms.contains { folder.name.localizedCaseInsensitiveContains($0) }
                guard folderMatches else { continue }
                let members = folder.appIDs.compactMap { scopeByID[$0] }
                if members.count >= 2,
                   members.contains(where: { !matchedAppIDs.contains($0.id) }),
                   let cover = (folder.coverAppID.flatMap { scopeByID[$0] }) ?? members.first {
                    entries.append(.folder(folder, members, coverItem: cover))
                }
            }

            entries.append(contentsOf: items.map { .app($0) })
            return entries
        }

        if selection == .pinned {
            let hiddenSet = Set(config.hiddenAppIDs)
            let pinnedSet = Set(config.pinnedAppIDs)
            let allByID = Dictionary(uniqueKeysWithValues: apps.filter { !hiddenSet.contains($0.id) }.map { ($0.id, $0) })
            var entries: [GridEntry] = []
            var coveredAppIDs = Set<String>()

            for folder in config.folders {
                let members: [AppItem]
                if folder.isPinned {
                    members = folder.appIDs.compactMap { allByID[$0] }
                } else {
                    let pinnedMembers = folder.appIDs.filter { pinnedSet.contains($0) }.compactMap { allByID[$0] }
                    members = pinnedMembers.count >= 2 ? pinnedMembers : []
                }
                if members.count >= 2,
                   let cover = (folder.coverAppID.flatMap { cid in members.first(where: { $0.id == cid }) }) ?? members.first {
                    entries.append(.folder(folder, members, coverItem: cover))
                    for m in members { coveredAppIDs.insert(m.id) }
                }
            }
            for item in items where !coveredAppIDs.contains(item.id) {
                entries.append(.app(item))
            }
            return entries
        }

        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var folderByAppID: [String: AppFolder] = [:]
        var activeMembersByFolderID: [UUID: [AppItem]] = [:]

        for folder in config.folders {
            let members = folder.appIDs.compactMap { itemByID[$0] }
            if members.count >= 2 {
                activeMembersByFolderID[folder.id] = members
                for member in members {
                    folderByAppID[member.id] = folder
                }
            }
        }

        var entries: [GridEntry] = []
        var emittedFolderIDs = Set<UUID>()

        for item in items {
            if let folder = folderByAppID[item.id] {
                if !emittedFolderIDs.contains(folder.id),
                   let members = activeMembersByFolderID[folder.id],
                   let cover = (folder.coverAppID.flatMap { itemByID[$0] }) ?? members.first {
                    emittedFolderIDs.insert(folder.id)
                    entries.append(.folder(folder, members, coverItem: cover))
                }
            } else {
                entries.append(.app(item))
            }
        }
        return entries
    }

    func count(for sel: SidebarSelection) -> Int {
        let hiddenSet = Set(config.hiddenAppIDs)
        let stagedSet = Set(config.stagedDeleteAppIDs)
        let excludedSet = hiddenSet.union(stagedSet)
        switch sel {
        case .all:
            return apps.filter { !excludedSet.contains($0.id) }.count
        case .pinned:
            let pinnedSet = Set(config.pinnedAppIDs)
            let pinnedApps = apps.filter { pinnedSet.contains($0.id) && !excludedSet.contains($0.id) }.count
            let pinnedFolders = config.folders.filter { $0.isPinned }.count
            return pinnedApps + pinnedFolders
        case .uncategorized:
            let categorizedSet = Set(config.categories.flatMap { $0.appIDs })
            return apps.filter { !categorizedSet.contains($0.id) && !excludedSet.contains($0.id) }.count
        case .category(let uuid):
            let ids = Set(config.categories.first(where: { $0.id == uuid })?.appIDs ?? [])
            return apps.filter { ids.contains($0.id) && !stagedSet.contains($0.id) }.count
        case .hidden:
            return apps.filter { hiddenSet.contains($0.id) && !stagedSet.contains($0.id) }.count
        }
    }

    // MARK: - Folder Management

    func folderMembers(for folderID: UUID) -> [AppItem] {
        guard let folder = config.folders.first(where: { $0.id == folderID }) else { return [] }
        let hiddenSet = Set(config.hiddenAppIDs)
        let byID = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        return folder.appIDs.compactMap { byID[$0] }.filter { !hiddenSet.contains($0.id) }
    }

    func renameFolder(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = config.folders.firstIndex(where: { $0.id == id }) else { return }
        config.folders[idx].name = trimmed
        saveConfig()
    }

    func dissolveFolder(id: UUID) {
        if let folder = config.folders.first(where: { $0.id == id }), folder.isPinned {
            for appID in folder.appIDs where !config.pinnedAppIDs.contains(appID) {
                config.pinnedAppIDs.append(appID)
            }
        }
        config.folders.removeAll { $0.id == id }
        saveConfig()
    }

    func removeApp(_ appID: String, fromFolder folderID: UUID) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        let wasPinned = config.folders[idx].isPinned
        if wasPinned && !config.pinnedAppIDs.contains(appID) {
            config.pinnedAppIDs.append(appID)
        }
        config.folders[idx].appIDs.removeAll { $0 == appID }
        if config.folders[idx].coverAppID == appID {
            config.folders[idx].coverAppID = config.folders[idx].appIDs.first
        }
        if config.folders[idx].defaultAppID == appID {
            config.folders[idx].defaultAppID = nil
        }
        if config.folders[idx].appIDs.count < 2 {
            if wasPinned {
                for remainingID in config.folders[idx].appIDs where !config.pinnedAppIDs.contains(remainingID) {
                    config.pinnedAppIDs.append(remainingID)
                }
            }
            config.folders.remove(at: idx)
        }
        saveConfig()
    }

    func setFolderCover(folderID: UUID, appID: String) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].coverAppID = appID
        saveConfig()
    }

    func setFolderDefaultApp(folderID: UUID, appID: String?) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].defaultAppID = appID
        if let appID {
            config.folders[idx].coverAppID = appID
            if let app = apps.first(where: { $0.id == appID }) {
                config.folders[idx].name = app.name
            }
        }
        saveConfig()
    }

    func toggleFolderPin(_ folderID: UUID) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].isPinned.toggle()
        saveConfig()
    }

    func addApp(_ appID: String, toFolder folderID: UUID) {
        for i in config.folders.indices {
            config.folders[i].appIDs.removeAll { $0 == appID }
        }
        if let idx = config.folders.firstIndex(where: { $0.id == folderID }),
           !config.folders[idx].appIDs.contains(appID) {
            config.folders[idx].appIDs.append(appID)
        }
        config.folders.removeAll { $0.appIDs.count < 2 }
        saveConfig()
    }

    func createFolder(merging draggedAppID: String, onto targetAppID: String) {
        guard draggedAppID != targetAppID else { return }

        if let existingFolder = config.folders.first(where: { $0.appIDs.contains(targetAppID) }) {
            addApp(draggedAppID, toFolder: existingFolder.id)
            return
        }

        for i in config.folders.indices {
            config.folders[i].appIDs.removeAll { $0 == draggedAppID }
            if config.folders[i].coverAppID == draggedAppID {
                config.folders[i].coverAppID = config.folders[i].appIDs.first
            }
            if config.folders[i].defaultAppID == draggedAppID {
                config.folders[i].defaultAppID = nil
            }
        }
        config.folders.removeAll { $0.appIDs.count < 2 }

        let targetApp = apps.first(where: { $0.id == targetAppID })
        let draggedApp = apps.first(where: { $0.id == draggedAppID })
        let items = [targetApp, draggedApp].compactMap { $0 }
        let name = suggestedFolderName(for: items)

        let folder = AppFolder(
            name: name,
            appIDs: [targetAppID, draggedAppID],
            coverAppID: targetAppID,
            defaultAppID: nil,
            isAutoMerged: false
        )
        config.folders.append(folder)
        saveConfig()
    }

    // MARK: - Category Management

    func displayName(for category: AppCategory) -> String {
        switch category.name {
        case "开发工具", "Developer": return L("category.default.dev")
        case "效率办公", "Productivity": return L("category.default.prod")
        case "影音娱乐", "Media": return L("category.default.media")
        case "图形设计", "Design": return L("category.default.design")
        case "社交网络", "Social": return L("category.default.social")
        case "系统工具", "Utilities": return L("category.default.system")
        default: return category.name
        }
    }

    func createCategory(name: String, symbolName: String = "folder.fill") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cat = AppCategory(name: trimmed, symbolName: symbolName)
        config.categories.append(cat)
        saveConfig()
    }

    func renameCategory(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = config.categories.firstIndex(where: { $0.id == id }) else { return }
        config.categories[idx].name = trimmed
        saveConfig()
    }

    func deleteCategory(id: UUID) {
        config.categories.removeAll { $0.id == id }
        if case .category(let selectedID) = selection, selectedID == id {
            selection = .all
        }
        saveConfig()
    }

    func assignApp(_ appID: String, to categoryID: UUID, exclusive: Bool = true) {
        if exclusive {
            for i in config.categories.indices {
                config.categories[i].appIDs.removeAll { $0 == appID }
            }
        }
        if let idx = config.categories.firstIndex(where: { $0.id == categoryID }),
           !config.categories[idx].appIDs.contains(appID) {
            config.categories[idx].appIDs.append(appID)
        }
        saveConfig()
    }

    func removeApp(_ appID: String, from categoryID: UUID) {
        guard let idx = config.categories.firstIndex(where: { $0.id == categoryID }) else { return }
        config.categories[idx].appIDs.removeAll { $0 == appID }
        saveConfig()
    }

    func isPinned(_ appID: String) -> Bool {
        config.pinnedAppIDs.contains(appID)
    }

    func togglePin(_ appID: String) {
        if let idx = config.pinnedAppIDs.firstIndex(of: appID) {
            config.pinnedAppIDs.remove(at: idx)
        } else {
            config.pinnedAppIDs.append(appID)
        }
        saveConfig()
    }

    func isHidden(_ appID: String) -> Bool {
        config.hiddenAppIDs.contains(appID)
    }

    func toggleHide(_ appID: String) {
        if let idx = config.hiddenAppIDs.firstIndex(of: appID) {
            config.hiddenAppIDs.remove(at: idx)
        } else {
            config.hiddenAppIDs.append(appID)
        }
        saveConfig()
    }

    func setFullScreen(_ full: Bool) {
        config.isFullScreen = full
        saveConfig()
    }

    func setGridDensity(_ density: String) {
        config.gridDensity = density
        saveConfig()
    }

    // MARK: - Actions

    func launch(_ item: AppItem, hideAfterLaunch: Bool = true) {
        config.recentAppIDs.removeAll { $0 == item.id }
        config.recentAppIDs.insert(item.id, at: 0)
        if config.recentAppIDs.count > 20 {
            config.recentAppIDs = Array(config.recentAppIDs.prefix(20))
        }
        saveConfig()

        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: item.url, configuration: configuration) { _, _ in
            if hideAfterLaunch {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .appDeckRequestDismiss, object: nil)
                }
            }
        }
    }

    func revealInFinder(_ item: AppItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func canDelete(_ item: AppItem) -> Bool {
        let stdURL = item.url.standardizedFileURL
        let stdPath = stdURL.path
        guard stdURL.pathExtension.lowercased() == "app", stdPath != "/" else {
            return false
        }
        let protectedPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/"]
        if protectedPrefixes.contains(where: { stdPath.hasPrefix($0) }) {
            return false
        }
        let selfPath = Bundle.main.bundleURL.standardizedFileURL.path
        if stdPath == selfPath {
            return false
        }
        return fm.fileExists(atPath: stdPath)
    }

    var stagedDeleteApps: [AppItem] {
        let byID = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        return config.stagedDeleteAppIDs.compactMap { byID[$0] }
    }

    var stagedDeleteCount: Int {
        stagedDeleteApps.count
    }

    func isStagedForDelete(_ appID: String) -> Bool {
        config.stagedDeleteAppIDs.contains(appID)
    }

    func stageAppForDelete(_ item: AppItem) {
        guard canDelete(item) else { return }
        if !config.stagedDeleteAppIDs.contains(item.id) {
            config.stagedDeleteAppIDs.append(item.id)
            saveConfig()
        }
    }

    func restoreAppFromTrash(_ appID: String) {
        config.stagedDeleteAppIDs.removeAll { $0 == appID }
        saveConfig()
    }

    func restoreAllFromTrash() {
        guard !config.stagedDeleteAppIDs.isEmpty else { return }
        config.stagedDeleteAppIDs.removeAll()
        saveConfig()
    }

    func emptyAppDeckTrash(completion: @escaping (Int, [String], String?) -> Void) {
        let targets = stagedDeleteApps.filter { canDelete($0) }
        guard !targets.isEmpty else {
            config.stagedDeleteAppIDs.removeAll()
            saveConfig()
            completion(0, [], nil)
            return
        }

        let quotedPaths = targets.map { item in
            "'" + item.url.standardizedFileURL.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let shellCommand = "/bin/rm -rf -- " + quotedPaths.joined(separator: " ")
        let appleScriptCommand = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = "do shell script \"\(appleScriptCommand)\" with administrator privileges"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", scriptSource]
            let errorPipe = Pipe()
            process.standardOutput = Pipe()
            process.standardError = errorPipe

            var launchError: String? = nil
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                launchError = error.localizedDescription
            }

            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorOutput = String(data: errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let deletedItems = targets.filter { !self.fm.fileExists(atPath: $0.url.standardizedFileURL.path) }
            let failedItems = targets.filter { self.fm.fileExists(atPath: $0.url.standardizedFileURL.path) }

            DispatchQueue.main.async {
                for item in deletedItems {
                    self.removeDeletedAppFromState(item)
                }
                if !failedItems.isEmpty && (launchError != nil || process.terminationStatus != 0) {
                    if errorOutput.contains("(-128)") {
                        completion(deletedItems.count, failedItems.map(\.name), L("trash.error_cancelled"))
                    } else {
                        let msg = launchError ?? (errorOutput.isEmpty ? nil : errorOutput)
                        completion(deletedItems.count, failedItems.map(\.name), msg ?? L("trash.error_partial_items"))
                    }
                } else {
                    completion(deletedItems.count, failedItems.map(\.name), nil)
                }
            }
        }
    }

    private func removeDeletedAppFromState(_ item: AppItem) {
        let appID = item.id
        let stdPath = item.url.standardizedFileURL.path
        apps.removeAll { $0.id == appID }
        lastUsedDates.removeValue(forKey: appID)
        config.pinnedAppIDs.removeAll { $0 == appID }
        config.hiddenAppIDs.removeAll { $0 == appID }
        config.stagedDeleteAppIDs.removeAll { $0 == appID }
        config.recentAppIDs.removeAll { $0 == appID }
        config.knownAppIDs.removeAll { $0 == appID }
        config.newlyInstalledAt.removeValue(forKey: appID)
        config.customAppPaths.removeAll { $0 == stdPath }

        for i in config.categories.indices {
            config.categories[i].appIDs.removeAll { $0 == appID }
        }
        for i in config.folders.indices {
            config.folders[i].appIDs.removeAll { $0 == appID }
            if config.folders[i].coverAppID == appID {
                config.folders[i].coverAppID = config.folders[i].appIDs.first
            }
            if config.folders[i].defaultAppID == appID {
                config.folders[i].defaultAppID = nil
            }
        }
        let remainingFolders = config.folders.filter { $0.appIDs.count >= 2 }
        for removed in config.folders where removed.appIDs.count < 2 && removed.isPinned {
            for remainingID in removed.appIDs where !config.pinnedAppIDs.contains(remainingID) {
                config.pinnedAppIDs.append(remainingID)
            }
        }
        config.folders = remainingFolders
        saveConfig()
    }

    @discardableResult
    func importDroppedURLs(_ urls: [URL]) -> Int {
        var addedCount = 0
        var addedItems: [AppItem] = []

        for url in urls {
            let standardizedPath = url.standardizedFileURL.path
            let items = AppScanner.scanItems(at: url)
            guard !items.isEmpty else { continue }

            if !config.customAppPaths.contains(standardizedPath) {
                config.customAppPaths.append(standardizedPath)
            }
            let now = Date().timeIntervalSince1970
            for item in items {
                config.hiddenAppIDs.removeAll { $0 == item.id }
                if !apps.contains(where: { $0.id == item.id }) {
                    apps.append(item)
                    addedItems.append(item)
                    addedCount += 1
                    config.newlyInstalledAt[item.id] = now
                    if !config.knownAppIDs.contains(item.id) {
                        config.knownAppIDs.append(item.id)
                    }
                }
                if selection == .pinned && !config.pinnedAppIDs.contains(item.id) {
                    config.pinnedAppIDs.append(item.id)
                } else if case .category(let catID) = selection {
                    assignApp(item.id, to: catID)
                }
            }
        }

        if !addedItems.isEmpty {
            apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        saveConfig()
        if addedCount > 0 || !urls.isEmpty {
            refreshApps()
        }
        return addedCount
    }

    // MARK: - Same-Icon Auto Merging

    private func applySameIconMerging(apps: [AppItem], vectors: [String: [UInt8]]) {
        let alreadyFoldered = Set(config.folders.flatMap { $0.appIDs })
        let candidates = apps.filter { !alreadyFoldered.contains($0.id) && vectors[$0.id] != nil }

        var visited = Set<String>()
        var clusters: [[AppItem]] = []

        for i in 0..<candidates.count {
            let base = candidates[i]
            if visited.contains(base.id) { continue }
            guard let baseVec = vectors[base.id] else { continue }

            var group = [base]
            visited.insert(base.id)

            for j in (i + 1)..<candidates.count {
                let other = candidates[j]
                if visited.contains(other.id) { continue }
                guard let otherVec = vectors[other.id] else { continue }
                if IconCache.areIconsVisuallySame(baseVec, otherVec) {
                    group.append(other)
                    visited.insert(other.id)
                }
            }

            if group.count >= 2 {
                clusters.append(group)
            }
        }

        let pinnedSet = Set(config.pinnedAppIDs)
        var changed = false
        for group in clusters {
            let folderName = suggestedFolderName(for: group)
            let pinnedCount = group.filter { pinnedSet.contains($0.id) }.count
            let folder = AppFolder(
                name: folderName,
                appIDs: group.map { $0.id },
                coverAppID: group.first?.id,
                isAutoMerged: true,
                autoMergeKind: "icon",
                isPinned: pinnedCount >= 2
            )
            config.folders.append(folder)
            changed = true
        }

        if changed {
            saveConfig()
        }
    }

    // MARK: - Name-Family Smart Merging

    private func applyNameFamilyMerging(apps: [AppItem]) {
        let alreadyFoldered = Set(config.folders.flatMap { $0.appIDs })
        let candidates = apps.filter { !alreadyFoldered.contains($0.id) }
        guard candidates.count >= 2 else { return }

        var normByID: [String: String] = [:]
        var rootByID: [String: String] = [:]
        for item in candidates {
            let norm = normalizeAppName(item.name)
            normByID[item.id] = norm
            rootByID[item.id] = familyRootName(from: norm)
        }

        var groupsByRoot: [String: [AppItem]] = [:]
        var ungrouped: [AppItem] = []

        for item in candidates {
            let root = rootByID[item.id] ?? ""
            if isValidFamilyRoot(root) {
                groupsByRoot[root, default: []].append(item)
            } else {
                ungrouped.append(item)
            }
        }

        var clusters: [[AppItem]] = []
        var singletons: [AppItem] = []
        for (_, group) in groupsByRoot {
            if group.count >= 2 {
                clusters.append(group)
            } else if let only = group.first {
                singletons.append(only)
            }
        }
        singletons.append(contentsOf: ungrouped)

        // Second pass: whole-word prefix matching across remaining singletons
        let sortedSingletons = singletons.sorted { (normByID[$0.id]?.count ?? 0) < (normByID[$1.id]?.count ?? 0) }
        var used = Set<String>()

        for i in 0..<sortedSingletons.count {
            let base = sortedSingletons[i]
            if used.contains(base.id) { continue }
            guard let baseNorm = normByID[base.id], isValidPrefixBase(baseNorm) else { continue }

            var group = [base]
            for j in (i + 1)..<sortedSingletons.count {
                let other = sortedSingletons[j]
                if used.contains(other.id) { continue }
                guard let otherNorm = normByID[other.id] else { continue }
                if isWholeWordPrefix(baseNorm, of: otherNorm)
                    || isCamelCasePrefix(baseName: base.name, of: other.name) {
                    group.append(other)
                    used.insert(other.id)
                }
            }
            if group.count >= 2 {
                used.insert(base.id)
                clusters.append(group)
            }
        }

        let pinnedSet = Set(config.pinnedAppIDs)
        var changed = false
        for group in clusters {
            let sortedGroup = group.sorted { $0.name.count < $1.name.count }
            let folderName = suggestedFolderName(for: sortedGroup)
            let pinnedCount = sortedGroup.filter { pinnedSet.contains($0.id) }.count
            let folder = AppFolder(
                name: folderName,
                appIDs: sortedGroup.map { $0.id },
                coverAppID: sortedGroup.first?.id,
                isAutoMerged: true,
                autoMergeKind: "name",
                isPinned: pinnedCount >= 2
            )
            config.folders.append(folder)
            changed = true
        }

        if changed {
            saveConfig()
        }
    }

    private func normalizeAppName(_ name: String) -> String {
        let lower = name.lowercased()
        let trimmed = lower.trimmingCharacters(in: CharacterSet(charactersIn: " .-_—()（）").union(.whitespacesAndNewlines))
        return trimmed.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private func familyRootName(from norm: String) -> String {
        let englishSuffixes: Set<String> = [
            "ide", "pro", "lite", "plus", "max", "mini", "beta", "alpha", "dev",
            "canary", "nightly", "preview", "insider", "insiders", "desktop", "client",
            "helper", "agent", "launcher", "updater", "uninstaller", "companion",
            "server", "cli", "viewer", "editor", "studio", "tool", "tools", "manager",
            "app", "edition"
        ]
        let chineseSuffixes = ["开发者工具", "桌面版", "电脑版", "客户端", "测试版", "专业版", "精简版", "助手"]

        var current = norm
        var didStrip = true
        while didStrip {
            didStrip = false
            for suffix in chineseSuffixes where current.hasSuffix(suffix) {
                let candidate = String(current.dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .-_—").union(.whitespacesAndNewlines))
                if isValidFamilyRoot(candidate) {
                    current = candidate
                    didStrip = true
                    break
                }
            }
            if didStrip { continue }

            let parts = current.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).map(String.init)
            if parts.count >= 2, let last = parts.last {
                let isVersion = last.range(of: "^(v?\\d+(\\.\\d+)*)$", options: .regularExpression) != nil
                if englishSuffixes.contains(last) || isVersion {
                    let candidate = parts.dropLast().joined(separator: " ")
                    if isValidFamilyRoot(candidate) {
                        current = candidate
                        didStrip = true
                    }
                }
            }
        }
        return current
    }

    private func isValidFamilyRoot(_ root: String) -> Bool {
        let hasCJK = root.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        return hasCJK ? root.count >= 2 : root.count >= 3
    }

    private func isValidPrefixBase(_ base: String) -> Bool {
        let hasCJK = base.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        return hasCJK ? base.count >= 2 : base.count >= 4
    }

    private func isWholeWordPrefix(_ prefix: String, of text: String) -> Bool {
        guard text.count > prefix.count, text.hasPrefix(prefix) else { return false }
        let idx = text.index(text.startIndex, offsetBy: prefix.count)
        let nextChar = text[idx]
        if nextChar == " " || nextChar == "-" || nextChar == "_" || nextChar == "(" || nextChar == "/" {
            return true
        }
        let prefixLast = prefix.unicodeScalars.last
        let nextScalar = nextChar.unicodeScalars.first
        if let p = prefixLast, let n = nextScalar {
            let pCJK = (p.value >= 0x4E00 && p.value <= 0x9FFF)
            let nCJK = (n.value >= 0x4E00 && n.value <= 0x9FFF)
            if pCJK != nCJK { return true }
        }
        return false
    }

    private func isCamelCasePrefix(baseName: String, of otherName: String) -> Bool {
        let baseCompact = baseName.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        guard baseCompact.count >= 4 else { return false }
        let otherFiltered = Array(otherName.filter { !$0.isWhitespace && $0 != "-" && $0 != "_" })
        let otherCompact = String(otherFiltered).lowercased()
        guard otherCompact.count > baseCompact.count, otherCompact.hasPrefix(baseCompact) else { return false }
        let boundaryChar = otherFiltered[baseCompact.count]
        return boundaryChar.isUppercase
    }

    private func suggestedFolderName(for items: [AppItem]) -> String {
        guard let first = items.first else { return L("folder.default_name") }
        var prefix = first.name
        for item in items.dropFirst() {
            prefix = commonPrefix(prefix, item.name)
        }
        let cleaned = prefix
            .trimmingCharacters(in: CharacterSet(charactersIn: " .-_—()（）"))
        if cleaned.count >= 2 {
            return cleaned
        }
        return L("folder.etc", first.name)
    }

    private func commonPrefix(_ a: String, _ b: String) -> String {
        var result = ""
        for (ca, cb) in zip(a, b) {
            if String(ca).lowercased() == String(cb).lowercased() {
                result.append(ca.isUppercase ? ca : (cb.isUppercase ? cb : ca))
            } else {
                break
            }
        }
        return result
    }

    // MARK: - Persistence & Smart Defaults

    private func loadConfig() {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppDeckConfig.self, from: data) else {
            config = .empty
            return
        }
        config = decoded
    }

    private func saveConfig() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        try? data.write(to: configURL, options: .atomic)
    }

    private func populateDefaultCategories(from scanned: [AppItem]) {
        var devIDs: [String] = []
        var prodIDs: [String] = []
        var mediaIDs: [String] = []
        var designIDs: [String] = []
        var socialIDs: [String] = []
        var sysIDs: [String] = []

        for item in scanned {
            let cat = (item.categoryType ?? "").lowercased()
            let path = item.path.lowercased()

            if cat.contains("developer-tools") {
                devIDs.append(item.id)
            } else if cat.contains("productivity") || cat.contains("business") || cat.contains("education") || cat.contains("reference") {
                prodIDs.append(item.id)
            } else if cat.contains("music") || cat.contains("video") || cat.contains("entertainment") || cat.contains("games") {
                mediaIDs.append(item.id)
            } else if cat.contains("graphics-design") || cat.contains("photography") {
                designIDs.append(item.id)
            } else if cat.contains("social-networking") || cat.contains("news") {
                socialIDs.append(item.id)
            } else if cat.contains("utilities") || path.hasPrefix("/system/applications") {
                sysIDs.append(item.id)
            }
        }

        config.categories = [
            AppCategory(name: L("category.default.dev"), symbolName: "hammer.fill", appIDs: devIDs),
            AppCategory(name: L("category.default.prod"), symbolName: "briefcase.fill", appIDs: prodIDs),
            AppCategory(name: L("category.default.media"), symbolName: "play.rectangle.fill", appIDs: mediaIDs),
            AppCategory(name: L("category.default.design"), symbolName: "paintbrush.fill", appIDs: designIDs),
            AppCategory(name: L("category.default.social"), symbolName: "bubble.left.and.bubble.right.fill", appIDs: socialIDs),
            AppCategory(name: L("category.default.system"), symbolName: "gearshape.2.fill", appIDs: sysIDs),
        ]
        config.initializedDefaults = true
        saveConfig()
    }
}
