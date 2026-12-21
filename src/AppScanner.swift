import AppKit
import Foundation

enum AppScanner {
    static func scanApplications(customAppPaths: [String] = []) -> [AppItem] {
        let fm = FileManager.default
        var rawRoots = NSSearchPathForDirectoriesInDomains(.applicationDirectory, .allDomainsMask, true)
        rawRoots.append(contentsOf: [
            "/Applications",
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Cryptexes/App/System/Applications",
            "/System/Cryptexes/OS/System/Applications",
            "/System/Library/CoreServices/Applications"
        ])

        var seenRoots = Set<String>()
        var searchRoots: [URL] = []
        for path in rawRoots {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let canonical = url.path
            if !seenRoots.contains(canonical) && fm.fileExists(atPath: canonical) {
                seenRoots.insert(canonical)
                searchRoots.append(url)
            }
        }

        var seenIDs = Set<String>()
        var visitedDirs = Set<String>()
        var collected: [AppItem] = []

        for rootURL in searchRoots {
            scanDirectory(
                rootURL,
                depth: 0,
                maxDepth: 4,
                fm: fm,
                visitedDirs: &visitedDirs,
                seenIDs: &seenIDs,
                into: &collected
            )
        }

        for customPath in customAppPaths {
            let url = URL(fileURLWithPath: customPath)
            let resolved = url.resolvingSymlinksInPath()
            guard fm.fileExists(atPath: resolved.path) else { continue }
            if url.pathExtension.lowercased() == "app" || resolved.pathExtension.lowercased() == "app" {
                let targetURL = resolved.pathExtension.lowercased() == "app" ? resolved : url
                if let item = makeAppItem(from: targetURL, displayURL: url, fm: fm),
                   item.bundleID != "com.local.AppDeck",
                   !seenIDs.contains(item.id) {
                    seenIDs.insert(item.id)
                    collected.append(item)
                }
            } else {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue {
                    scanDirectory(
                        resolved,
                        depth: 0,
                        maxDepth: 3,
                        fm: fm,
                        visitedDirs: &visitedDirs,
                        seenIDs: &seenIDs,
                        into: &collected
                    )
                }
            }
        }

        return collected.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func scanItems(at url: URL) -> [AppItem] {
        let fm = FileManager.default
        let resolved = url.resolvingSymlinksInPath()
        guard fm.fileExists(atPath: resolved.path) else { return [] }
        var seenIDs = Set<String>()
        var visitedDirs = Set<String>()
        var collected: [AppItem] = []

        if url.pathExtension.lowercased() == "app" || resolved.pathExtension.lowercased() == "app" {
            let targetURL = resolved.pathExtension.lowercased() == "app" ? resolved : url
            if let item = makeAppItem(from: targetURL, displayURL: url, fm: fm),
               item.bundleID != "com.local.AppDeck" {
                collected.append(item)
            }
        } else {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue {
                scanDirectory(
                    resolved,
                    depth: 0,
                    maxDepth: 3,
                    fm: fm,
                    visitedDirs: &visitedDirs,
                    seenIDs: &seenIDs,
                    into: &collected
                )
            }
        }
        return collected
    }

    private static func scanDirectory(
        _ dirURL: URL,
        depth: Int,
        maxDepth: Int,
        fm: FileManager,
        visitedDirs: inout Set<String>,
        seenIDs: inout Set<String>,
        into result: inout [AppItem]
    ) {
        let canonicalDir = dirURL.resolvingSymlinksInPath().path
        if visitedDirs.contains(canonicalDir) {
            return
        }
        visitedDirs.insert(canonicalDir)

        guard let contents = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for url in contents {
            if url.lastPathComponent.hasPrefix(".") {
                continue
            }

            let resolvedURL = url.resolvingSymlinksInPath()
            if url.pathExtension.lowercased() == "app" || resolvedURL.pathExtension.lowercased() == "app" {
                let targetURL = resolvedURL.pathExtension.lowercased() == "app" ? resolvedURL : url
                if let item = makeAppItem(from: targetURL, displayURL: url, fm: fm),
                   item.bundleID != "com.local.AppDeck",
                   !seenIDs.contains(item.id) {
                    seenIDs.insert(item.id)
                    result.append(item)
                }
            } else if depth < maxDepth {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: resolvedURL.path, isDirectory: &isDir), isDir.boolValue {
                    scanDirectory(
                        resolvedURL,
                        depth: depth + 1,
                        maxDepth: maxDepth,
                        fm: fm,
                        visitedDirs: &visitedDirs,
                        seenIDs: &seenIDs,
                        into: &result
                    )
                }
            }
        }
    }

    private static func makeAppItem(from url: URL, displayURL: URL, fm: FileManager) -> AppItem? {
        var bundleID = url.path
        var categoryType: String? = nil

        let contentsPlistURL = url.appendingPathComponent("Contents/Info.plist")
        var plistDict: [String: Any]? = nil

        if let data = try? Data(contentsOf: contentsPlistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            plistDict = plist
        } else {
            // Support Apple Silicon iOS/iPadOS wrapped apps (WrappedBundle / Wrapper/*.app/Info.plist)
            let wrapperDir = url.appendingPathComponent("Wrapper")
            if let wrapperItems = try? fm.contentsOfDirectory(at: wrapperDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]),
               let innerApp = wrapperItems.first(where: { $0.pathExtension.lowercased() == "app" }),
               let data = try? Data(contentsOf: innerApp.appendingPathComponent("Info.plist")),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                plistDict = plist
            } else if let bundle = Bundle(url: url), let info = bundle.infoDictionary {
                plistDict = info
            }
        }

        if let plist = plistDict {
            if let bid = plist["CFBundleIdentifier"] as? String, !bid.isEmpty {
                bundleID = bid
            }
            categoryType = plist["LSApplicationCategoryType"] as? String
        }

        var displayName = fm.displayName(atPath: displayURL.path)
        if displayName.lowercased().hasSuffix(".app") {
            displayName = String(displayName.dropLast(4))
        }
        if displayName.isEmpty {
            displayName = displayURL.deletingPathExtension().lastPathComponent
        }

        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let modDate = (attrs?[.modificationDate] as? Date) ?? Date.distantPast

        return AppItem(
            id: bundleID,
            name: displayName,
            path: url.path,
            bundleID: bundleID,
            categoryType: categoryType,
            modificationDate: modDate
        )
    }
}
