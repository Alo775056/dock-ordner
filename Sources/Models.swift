import AppKit
import Foundation

/// A folder that lives as its own icon in the Dock.
struct DockFolder: Codable, Identifiable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    /// Absolute paths to apps (or files/folders), in display order.
    var apps: [String] = []
    var colorIndex: Int = 0
}

enum Paths {
    static let fm = FileManager.default

    /// Can be redirected with an environment variable for testing.
    static let support: URL = {
        if let custom = ProcessInfo.processInfo.environment["DOCKORDNER_HOME"] {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DockOrdner", isDirectory: true)
    }()

    static var dataFile: URL { support.appendingPathComponent("folders.json") }
    /// The generated folder apps that get placed in the Dock.
    /// (Directory name kept as "Ordner" for compatibility with existing installs.)
    static var launchers: URL { support.appendingPathComponent("Ordner", isDirectory: true) }
    static var dockOriginalBackup: URL { support.appendingPathComponent("dock-original.plist") }
    static var dockBackups: URL { support.appendingPathComponent("Backups", isDirectory: true) }

    static func ensure(_ url: URL) {
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

enum FolderStore {
    static func load() -> [DockFolder] {
        guard let data = try? Data(contentsOf: Paths.dataFile) else { return [] }
        return (try? JSONDecoder().decode([DockFolder].self, from: data)) ?? []
    }

    static func save(_ folders: [DockFolder]) {
        Paths.ensure(Paths.support)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(folders) {
            try? data.write(to: Paths.dataFile, options: .atomic)
        }
    }
}

struct FolderColor {
    let name: String
    let top: NSColor
    let bottom: NSColor
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

let folderPalette: [FolderColor] = [
    FolderColor(name: "Blue", top: NSColor(hex: 0x6CB8FF), bottom: NSColor(hex: 0x1F6FE0)),
    FolderColor(name: "Purple", top: NSColor(hex: 0xC08BFF), bottom: NSColor(hex: 0x6A3AD6)),
    FolderColor(name: "Pink", top: NSColor(hex: 0xFF8CC0), bottom: NSColor(hex: 0xDE3379)),
    FolderColor(name: "Red", top: NSColor(hex: 0xFF8A7A), bottom: NSColor(hex: 0xD3302A)),
    FolderColor(name: "Orange", top: NSColor(hex: 0xFFC069), bottom: NSColor(hex: 0xEE7510)),
    FolderColor(name: "Yellow", top: NSColor(hex: 0xFFE57A), bottom: NSColor(hex: 0xE2AE00)),
    FolderColor(name: "Green", top: NSColor(hex: 0x8BE597), bottom: NSColor(hex: 0x27A047)),
    FolderColor(name: "Teal", top: NSColor(hex: 0x7BE8DE), bottom: NSColor(hex: 0x0F9E9B)),
    FolderColor(name: "Light", top: NSColor(hex: 0xF4F5F7), bottom: NSColor(hex: 0xBFC5CE)),
    FolderColor(name: "Graphite", top: NSColor(hex: 0x646B78), bottom: NSColor(hex: 0x262A32)),
]

func paletteColor(_ index: Int) -> FolderColor {
    folderPalette[((index % folderPalette.count) + folderPalette.count) % folderPalette.count]
}

struct AppInfo: Identifiable, Hashable, Sendable {
    let path: String
    let name: String
    var id: String { path }
}

enum AppCatalog {
    static func displayName(_ path: String) -> String {
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return name
    }

    static func info(_ path: String) -> AppInfo { AppInfo(path: path, name: displayName(path)) }

    /// All installed apps (two levels deep, so e.g. "Adobe …/xyz.app" is found too).
    static func installed() -> [AppInfo] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     "/Applications/Utilities", home + "/Applications"]
        var seen = Set<String>()
        var result: [AppInfo] = []

        func add(_ path: String) {
            guard !seen.contains(path), !path.hasPrefix(Paths.launchers.path) else { return }
            seen.insert(path)
            result.append(info(path))
        }

        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where !item.hasPrefix(".") {
                let full = (root as NSString).appendingPathComponent(item)
                if item.hasSuffix(".app") {
                    add(full)
                } else {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue,
                       let sub = try? fm.contentsOfDirectory(atPath: full) {
                        for s in sub where s.hasSuffix(".app") {
                            add((full as NSString).appendingPathComponent(s))
                        }
                    }
                }
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

enum IconCache {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(_ path: String) -> NSImage {
        if let img = cache.object(forKey: path as NSString) { return img }
        // e.g. /Applications/Safari.app is a symlink → would otherwise show an alias arrow
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let img = NSWorkspace.shared.icon(forFile: resolved)
        cache.setObject(img, forKey: path as NSString)
        return img
    }
}

@discardableResult
func runTool(_ launchPath: String, _ args: [String]) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launchPath)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    } catch {
        return -1
    }
}
