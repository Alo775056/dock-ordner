import AppKit
import SwiftUI

// One executable, two roles:
//  • no DockFolderID in Info.plist → the "Dock Ordner" manager app
//  • with DockFolderID → a folder in the Dock that shows its app grid when clicked

let arguments = CommandLine.arguments

if let i = arguments.firstIndex(of: "--make-app-icon"), i + 1 < arguments.count {
    do {
        try IconRenderer.writeICNS(to: URL(fileURLWithPath: arguments[i + 1])) { IconRenderer.drawAppLogo(size: $0) }
        exit(0)
    } catch {
        FileHandle.standardError.write("\(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

// Dev helper: render a folder icon as PNG  (--render-folder-png <out.png> <color> <app1> <app2> …)
if let i = arguments.firstIndex(of: "--render-folder-png"), i + 2 < arguments.count {
    let apps = Array(arguments[(i + 3)...])
    let data = IconRenderer.png(pixels: 512) {
        IconRenderer.drawFolder(apps: apps, colorIndex: Int(arguments[i + 2]) ?? 0, size: $0)
    }
    try? data?.write(to: URL(fileURLWithPath: arguments[i + 1]))
    exit(0)
}

// Dev helper: render the first folder's popup as PNG  (--render-popup-png <out.png>)
if let i = arguments.firstIndex(of: "--render-popup-png"), i + 1 < arguments.count {
    MainActor.assumeIsolated {
        let view = LauncherView(folder: FolderStore.load().first, onOpen: { _ in }, onEdit: {})
            .background(Color(white: 0.93))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let cg = r.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[i + 1]))
        }
    }
    exit(0)
}

// Dev helper: snapshot the real popup view (AppKit rendering) for docs  (--snapshot-popup <out.png> <folder index> [light|dark])
if let i = arguments.firstIndex(of: "--snapshot-popup"), i + 2 < arguments.count {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        let folders = FolderStore.load()
        let idx = min(Int(arguments[i + 2]) ?? 0, max(folders.count - 1, 0))
        let dark = arguments.count > i + 3 && arguments[i + 3] == "dark"
        let view = LauncherView(folder: folders.isEmpty ? nil : folders[idx], onOpen: { _ in }, onEdit: {})
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(nsColor: .windowBackgroundColor)))
            .padding(30)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[i + 1]))
        }
    }
    exit(0)
}

// Repair/dev helper: rebuild all folder apps
if arguments.contains("--build-launchers") {
    let existing = BundleBuilder.scan()
    for f in FolderStore.load() {
        do { print(try BundleBuilder.build(f, existing: existing[f.id]).path) }
        catch { print("Error for \(f.name): \(error.localizedDescription)") }
    }
    exit(0)
}

if let idString = Bundle.main.object(forInfoDictionaryKey: BundleBuilder.infoKey) as? String,
   let folderID = UUID(uuidString: idString) {
    let app = NSApplication.shared
    let delegate = MainActor.assumeIsolated { LauncherDelegate(folderID: folderID) }
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
} else {
    ManagerApp.main()
}
