import AppKit
import SwiftUI

@MainActor
final class ManagerModel: ObservableObject {
    @Published var folders: [DockFolder] = []
    @Published var selection: UUID?
    @Published private(set) var dockPaths: [String] = []
    @Published private(set) var bundles: [UUID: URL] = [:]
    @Published var dockNeedsRestart = false
    @Published var pendingDelete: UUID?
    @Published var confirmRestore = false
    @Published var errorMessage: String?

    private var rebuildWork: [UUID: DispatchWorkItem] = [:]
    private var timer: Timer?

    init() {
        folders = FolderStore.load()
        selection = folders.first?.id
        bundles = BundleBuilder.scan()
        refreshDock()
        syncBundles()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshDock() }
        }
    }

    // MARK: Queries

    func folder(_ id: UUID) -> DockFolder? { folders.first { $0.id == id } }

    func bundleURL(_ id: UUID) -> URL? { bundles[id] }

    func isInDock(_ id: UUID) -> Bool {
        guard let url = bundles[id] else { return false }
        return dockPaths.contains(url.standardizedFileURL.path)
    }

    /// Apps in the Dock (without our own folder apps).
    var dockApps: [AppInfo] {
        dockPaths.filter { !$0.hasPrefix(Paths.launchers.path) }.map(AppCatalog.info)
    }

    func preview(_ f: DockFolder, pixels: Int) -> NSImage {
        IconRenderer.preview(apps: f.apps, colorIndex: f.colorIndex, pixels: pixels)
    }

    func refreshDock() {
        let paths = DockManager.appPaths()
        if paths != dockPaths { dockPaths = paths }
    }

    // MARK: Editing folders

    private func save() { FolderStore.save(folders) }

    private func mutate(_ id: UUID, rebuild: Bool = true, _ change: (inout DockFolder) -> Void) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        change(&folders[i])
        save()
        if rebuild { scheduleRebuild(id) }
    }

    func addFolder() {
        let base = String(localized: "New Folder")
        var name = base
        var n = 2
        while folders.contains(where: { $0.name == name }) { name = "\(base) \(n)"; n += 1 }
        let f = DockFolder(name: name, apps: [], colorIndex: folders.count % folderPalette.count)
        folders.append(f)
        save()
        selection = f.id
        rebuildNow(f.id)
    }

    func rename(_ id: UUID, to name: String) {
        mutate(id) { $0.name = name }
    }

    func setColor(_ id: UUID, _ index: Int) { mutate(id) { $0.colorIndex = index } }

    func addApps(_ id: UUID, _ paths: [String]) {
        mutate(id) { f in
            for p in paths where !f.apps.contains(p) && !p.hasPrefix(Paths.launchers.path) { f.apps.append(p) }
        }
    }

    func removeApp(_ id: UUID, _ path: String) { mutate(id) { $0.apps.removeAll { $0 == path } } }

    func moveApps(_ id: UUID, from: IndexSet, to: Int) { mutate(id) { $0.apps.move(fromOffsets: from, toOffset: to) } }

    func sortApps(_ id: UUID) {
        mutate(id) { f in
            f.apps.sort { AppCatalog.displayName($0).localizedCaseInsensitiveCompare(AppCatalog.displayName($1)) == .orderedAscending }
        }
    }

    func moveFolders(from: IndexSet, to: Int) {
        folders.move(fromOffsets: from, toOffset: to)
        save()
    }

    func delete(_ id: UUID) {
        if let url = bundles[id] {
            if isInDock(id) {
                DockManager.remove([url.standardizedFileURL.path])
                DockManager.restart()
            }
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            bundles[id] = nil
        }
        folders.removeAll { $0.id == id }
        save()
        if selection == id { selection = folders.first?.id }
        refreshDockSoon()
    }

    // MARK: Building folder apps

    private func scheduleRebuild(_ id: UUID) {
        rebuildWork[id]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.rebuildNow(id) }
        rebuildWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    func rebuildNow(_ id: UUID) {
        rebuildWork[id]?.cancel()
        guard let f = folder(id) else { return }
        let old = bundles[id]
        let wasInDock = isInDock(id)
        do {
            let new = try BundleBuilder.build(f, existing: old)
            bundles[id] = new
            if wasInDock, let old, old.standardizedFileURL != new.standardizedFileURL {
                // Renamed: repoint the Dock tile and reload the Dock.
                DockManager.replace(old.standardizedFileURL.path, with: new.standardizedFileURL.path)
                restartDock()
            } else if wasInDock {
                dockNeedsRestart = true
            }
        } catch {
            errorMessage = String(localized: "Could not create the folder app: \(error.localizedDescription)")
        }
    }

    /// Create missing folder apps and refresh their executable after an app update.
    private func syncBundles() {
        var changed = false
        for f in folders {
            if let url = bundles[f.id], !BundleBuilder.needsBinaryUpdate(url) { continue }
            rebuildNow(f.id)
            changed = true
        }
        if changed { dockNeedsRestart = false }
    }

    // MARK: Dock

    func addToDock(_ id: UUID) {
        if bundles[id] == nil { rebuildNow(id) }
        guard let url = bundles[id] else { return }
        DockManager.add(url.standardizedFileURL.path)
        restartDock()
    }

    func removeFromDock(_ id: UUID) {
        guard let url = bundles[id] else { return }
        DockManager.remove([url.standardizedFileURL.path])
        restartDock()
    }

    func removeAppsFromDock(_ paths: [String]) {
        let set = Set(paths).intersection(dockPaths)
        guard !set.isEmpty else { return }
        DockManager.remove(set)
        restartDock()
    }

    func restartDock() {
        DockManager.restart()
        dockNeedsRestart = false
        refreshDockSoon()
    }

    func restoreOriginalDock() {
        if !DockManager.restoreOriginal() {
            errorMessage = String(localized: "There is no backup of the original Dock yet.")
        }
        refreshDockSoon()
    }

    private func refreshDockSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.refreshDock() }
    }

    func revealInFinder(_ id: UUID) {
        if let url = bundles[id] { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
