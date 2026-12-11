import AppKit
import SwiftUI

/// Runs when a folder in the Dock is clicked: shows the app grid above the Dock.
final class FolderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class LauncherDelegate: NSObject, NSApplicationDelegate {
    let folderID: UUID
    private var panel: FolderPanel?
    private var keyMonitor: Any?
    private var closing = false
    private var launching = false
    private var mouseMonitor: Any?
    private var shownAt = Date()

    init(folderID: UUID) { self.folderID = folderID }

    func applicationDidFinishLaunching(_ notification: Notification) {
        debugLog("didFinishLaunching")
        NSApp.setActivationPolicy(.regular)
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        NSApp.mainMenu = menu

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { debugLog("esc"); self?.close(); return nil } // Esc
            return e
        }
        // A click anywhere outside (another app, the desktop, the Dock) closes the popup.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            debugLog("globalMouseDown"); Task { @MainActor in self?.close() }
        }
        showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Clicking the Dock icon again closes the popup.
        if panel?.isVisible == true { close() } else { showPanel() }
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        debugLog("resignActive launching=\(launching)")
        if launching { panel?.orderOut(nil); return }
        // Right after launch another app may briefly come forward – keep the popup open then.
        if Date().timeIntervalSince(shownAt) < 1.0 { return }
        close()
    }

    private func showPanel() {
        closing = false
        shownAt = Date()
        let folder = FolderStore.load().first { $0.id == folderID }
        let view = LauncherView(
            folder: folder,
            onOpen: { [weak self] path in self?.open(path) },
            onEdit: { [weak self] in self?.openManager() }
        )
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize

        let effect = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = Self.roundedMask(radius: 18)
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)

        let p = panel ?? FolderPanel(contentRect: .zero, styleMask: [.borderless, .fullSizeContentView],
                                     backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = effect
        p.setFrame(Self.frame(for: size), display: true)
        p.alphaValue = 0
        panel = p

        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            p.animator().alphaValue = 1
        }
    }

    /// Place the popup above/next to the Dock, centered on the mouse (= the clicked Dock icon).
    private static func frame(for size: CGSize) -> CGRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let f = screen.frame, v = screen.visibleFrame
        let gap: CGFloat = 10
        var origin: CGPoint

        var edge = "bottom"
        if v.minY > f.minY + 2 { edge = "bottom" }
        else if v.minX > f.minX + 2 { edge = "left" }
        else if v.maxX < f.maxX - 2 { edge = "right" }
        else { edge = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom" }

        // With an auto-hidden Dock visibleFrame == frame → estimate the Dock size.
        let autoHidden = v.minY <= f.minY + 2 && v.minX <= f.minX + 2 && v.maxX >= f.maxX - 2
        let dockSize: CGFloat = autoHidden ? 90 : 0

        switch edge {
        case "left":
            origin = CGPoint(x: v.minX + dockSize + gap, y: mouse.y - size.height / 2)
        case "right":
            origin = CGPoint(x: v.maxX - dockSize - gap - size.width, y: mouse.y - size.height / 2)
        default:
            origin = CGPoint(x: mouse.x - size.width / 2, y: v.minY + dockSize + gap)
        }
        origin.x = min(max(origin.x, v.minX + 8), v.maxX - size.width - 8)
        origin.y = min(max(origin.y, v.minY + 8), v.maxY - size.height - 8)
        return CGRect(origin: origin, size: size)
    }

    private static func roundedMask(radius r: CGFloat) -> NSImage {
        let edge = 2 * r + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }

    private func open(_ path: String) {
        let url = URL(fileURLWithPath: path)
        launching = true
        panel?.orderOut(nil)
        let done: @Sendable (Any?, Error?) -> Void = { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        if url.pathExtension == "app" {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { app, err in done(app, err) }
        } else {
            NSWorkspace.shared.open(url)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        }
        // Safety net
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { NSApp.terminate(nil) }
    }

    private func openManager() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: BundleBuilder.managerBundleID) {
            launching = true
            panel?.orderOut(nil)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
    }

    private func close() {
        debugLog("close")
        guard !closing else { return }
        closing = true
        guard let p = panel, p.isVisible else { NSApp.terminate(nil); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.1
            p.animator().alphaValue = 0
        }, completionHandler: {
            NSApp.terminate(nil)
        })
    }
}

struct LauncherView: View {
    let folder: DockFolder?
    let onOpen: (String) -> Void
    let onEdit: () -> Void

    private let tileWidth: CGFloat = 88
    private let maxVisibleRows = 5

    var body: some View {
        let items = folder?.apps ?? []
        let cols = Self.columns(for: items.count)
        let rows = stride(from: 0, to: items.count, by: cols).map { Array(items[$0..<min($0 + cols, items.count)]) }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Group {
                    if let folder { Text(verbatim: folder.name) } else { Text("Folder not found") }
                }
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 20)
                Button(action: onEdit) {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.borderless)
                .help("Edit folder")
            }
            .padding(.horizontal, 6)

            if items.isEmpty {
                Text("This folder is empty.\nAdd apps in “Dock Ordner”.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(width: 250, height: 70)
            } else {
                let grid = Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r], id: \.self) { path in
                                LauncherTile(path: path, width: tileWidth) { onOpen(path) }
                            }
                        }
                    }
                }
                if rows.count > maxVisibleRows {
                    ScrollView { grid }
                        .frame(width: CGFloat(cols) * (tileWidth + 4), height: CGFloat(maxVisibleRows) * 96)
                } else {
                    grid
                }
            }
        }
        .padding(14)
    }

    static func columns(for n: Int) -> Int {
        switch n {
        case 0...3: return max(n, 1)
        case 4: return 4
        case 5...9: return 3 + (n > 6 ? 1 : 0)   // 5–6 → 3, 7–9 → 4 (up to 3 rows)
        case 10...15: return 5
        case 16...24: return 6
        default: return 7
        }
    }
}

struct LauncherTile: View {
    let path: String
    let width: CGFloat
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(nsImage: IconCache.icon(path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 58, height: 58)
                Text(verbatim: AppCatalog.displayName(path))
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: width - 10)
            }
            .padding(.vertical, 6)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(hover ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(AppCatalog.displayName(path))
    }
}

func debugLog(_ s: String) {
    if ProcessInfo.processInfo.environment["DOCKORDNER_DEBUG"] != nil { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
}
