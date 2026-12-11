import AppKit
import CoreServices

/// Reads and changes the app section of the Dock (com.apple.dock → persistent-apps).
enum DockManager {
    private static let domain = "com.apple.dock" as CFString
    private static let key = "persistent-apps" as CFString

    static func persistentApps() -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [[String: Any]] ?? []
    }

    private static func setPersistentApps(_ tiles: [[String: Any]]) {
        backupOriginalIfNeeded()
        writeTimestampedBackup()
        CFPreferencesSetAppValue(key, tiles as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
    }

    static func path(of tile: [String: Any]) -> String? {
        guard let td = tile["tile-data"] as? [String: Any],
              let fd = td["file-data"] as? [String: Any],
              let s = fd["_CFURLString"] as? String else { return nil }
        if let url = URL(string: s), url.isFileURL { return url.standardizedFileURL.path }
        return s.hasPrefix("/") ? s : nil
    }

    static func appPaths() -> [String] { persistentApps().compactMap(path(of:)) }

    static func add(_ path: String) {
        var tiles = persistentApps()
        guard !tiles.contains(where: { self.path(of: $0) == path }) else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let tile: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": [
                "file-label": AppCatalog.displayName(path),
                "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15],
            ] as [String: Any],
        ]
        tiles.append(tile)
        setPersistentApps(tiles)
    }

    static func remove(_ paths: Set<String>) {
        let tiles = persistentApps()
        let kept = tiles.filter { t in
            guard let p = path(of: t) else { return true }
            return !paths.contains(p)
        }
        if kept.count != tiles.count { setPersistentApps(kept) }
    }

    /// After a folder was renamed, point its Dock tile at the new path.
    static func replace(_ old: String, with new: String) {
        var tiles = persistentApps()
        var changed = false
        for i in tiles.indices where path(of: tiles[i]) == old {
            var td = tiles[i]["tile-data"] as? [String: Any] ?? [:]
            var fd = td["file-data"] as? [String: Any] ?? [:]
            fd["_CFURLString"] = URL(fileURLWithPath: new, isDirectory: true).absoluteString
            fd["_CFURLStringType"] = 15
            td["file-data"] = fd
            td["file-label"] = AppCatalog.displayName(new)
            td.removeValue(forKey: "book")
            tiles[i]["tile-data"] = td
            changed = true
        }
        if changed { setPersistentApps(tiles) }
    }

    static func restart() {
        runTool("/usr/bin/killall", ["Dock"])
    }

    // MARK: Backup

    private static func writePlist(_ tiles: [[String: Any]], to url: URL) {
        if let data = try? PropertyListSerialization.data(fromPropertyList: tiles, format: .xml, options: 0) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Once: the Dock as it was before Dock Ordner changed it for the first time.
    static func backupOriginalIfNeeded() {
        Paths.ensure(Paths.support)
        guard !FileManager.default.fileExists(atPath: Paths.dockOriginalBackup.path) else { return }
        writePlist(persistentApps(), to: Paths.dockOriginalBackup)
    }

    private static func writeTimestampedBackup() {
        Paths.ensure(Paths.dockBackups)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        writePlist(persistentApps(), to: Paths.dockBackups.appendingPathComponent("dock-\(f.string(from: Date())).plist"))
        // Keep only the last 20
        if let files = try? FileManager.default.contentsOfDirectory(at: Paths.dockBackups, includingPropertiesForKeys: nil)
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }), files.count > 20 {
            for f in files.prefix(files.count - 20) { try? FileManager.default.removeItem(at: f) }
        }
    }

    static var hasOriginalBackup: Bool { FileManager.default.fileExists(atPath: Paths.dockOriginalBackup.path) }

    static func restoreOriginal() -> Bool {
        guard let data = try? Data(contentsOf: Paths.dockOriginalBackup),
              let tiles = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        else { return false }
        writeTimestampedBackup()
        CFPreferencesSetAppValue(key, tiles as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
        restart()
        return true
    }
}

/// Builds the small folder apps that live in the Dock.
enum BundleBuilder {
    static let infoKey = "DockFolderID"
    static let managerKey = "DockOrdnerManagerID"
    static let defaultManagerID = "io.github.dockordner"

    /// Bundle ID of the manager app (the folder apps remember it to open "Edit folder").
    static var managerBundleID: String {
        if let id = Bundle.main.object(forInfoDictionaryKey: managerKey) as? String { return id }
        return Bundle.main.bundleIdentifier ?? defaultManagerID
    }

    static func folderID(ofBundle url: URL) -> UUID? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plist), let s = dict[infoKey] as? String else { return nil }
        return UUID(uuidString: s)
    }

    /// All existing folder apps: ID → path
    static func scan() -> [UUID: URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: Paths.launchers, includingPropertiesForKeys: nil) else { return [:] }
        var result: [UUID: URL] = [:]
        for url in items where url.pathExtension == "app" {
            if let id = folderID(ofBundle: url) { result[id] = url }
        }
        return result
    }

    private static func safeName(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        return s.isEmpty ? "Ordner" : String(s.prefix(60))
    }

    static func needsBinaryUpdate(_ bundle: URL) -> Bool {
        guard let own = Bundle.main.executableURL else { return false }
        let exe = bundle.appendingPathComponent("Contents/MacOS/DockOrdner")
        return !FileManager.default.contentsEqual(atPath: own.path, andPath: exe.path)
    }

    /// Builds (or updates) the folder app and returns its location.
    @discardableResult
    static func build(_ folder: DockFolder, existing: URL?) throws -> URL {
        let fm = FileManager.default
        Paths.ensure(Paths.launchers)

        // Find the target name ("Name 2" etc. on collisions)
        let base = safeName(folder.name)
        var target = Paths.launchers.appendingPathComponent(base + ".app")
        var n = 2
        while fm.fileExists(atPath: target.path), target.standardizedFileURL != existing?.standardizedFileURL,
              folderID(ofBundle: target) != folder.id {
            target = Paths.launchers.appendingPathComponent("\(base) \(n).app")
            n += 1
        }

        if let existing, existing.standardizedFileURL != target.standardizedFileURL,
           fm.fileExists(atPath: existing.path) {
            try fm.moveItem(at: existing, to: target)
        }

        let contents = target.appendingPathComponent("Contents")
        let macos = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        // The folder app runs the same executable – it picks its role from Info.plist.
        guard let own = Bundle.main.executableURL else {
            throw NSError(domain: "DockOrdner", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "Executable not found.")])
        }
        let exe = macos.appendingPathComponent("DockOrdner")
        if !fm.contentsEqual(atPath: own.path, andPath: exe.path) {
            try? fm.removeItem(at: exe)
            try fm.copyItem(at: own, to: exe)
        }

        let info: [String: Any] = [
            "CFBundleExecutable": "DockOrdner",
            "CFBundleIdentifier": managerBundleID + ".folder." + folder.id.uuidString.lowercased(),
            "CFBundleName": folder.name,
            "CFBundleDisplayName": folder.name,
            "CFBundlePackageType": "APPL",
            "CFBundleIconFile": "AppIcon",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": String(Int(Date().timeIntervalSince1970)),
            "LSMinimumSystemVersion": "14.0",
            "NSHighResolutionCapable": true,
            "NSPrincipalClass": "NSApplication",
            infoKey: folder.id.uuidString,
            managerKey: managerBundleID,
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"), options: .atomic)

        // Copy translations so the popup speaks the user's language too.
        if let res = Bundle.main.resourceURL,
           let items = try? fm.contentsOfDirectory(at: res, includingPropertiesForKeys: nil) {
            for lproj in items where lproj.pathExtension == "lproj" {
                let dst = resources.appendingPathComponent(lproj.lastPathComponent)
                try? fm.removeItem(at: dst)
                try? fm.copyItem(at: lproj, to: dst)
            }
        }

        try IconRenderer.writeICNS(to: resources.appendingPathComponent("AppIcon.icns")) {
            IconRenderer.drawFolder(apps: folder.apps, colorIndex: folder.colorIndex, size: $0)
        }

        runTool("/usr/bin/codesign", ["--force", "--sign", "-", target.path])
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
        LSRegisterURL(target as CFURL, true)
        return target
    }
}
