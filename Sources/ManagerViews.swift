import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class ManagerAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ManagerApp: App {
    @NSApplicationDelegateAdaptor(ManagerAppDelegate.self) var delegate
    @StateObject private var model = ManagerModel()

    var body: some Scene {
        Window("Dock Ordner", id: "main") {
            ManagerRootView(model: model)
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 900, height: 620)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Folder") { model.addFolder() }.keyboardShortcut("n")
            }
            CommandMenu("Dock") {
                Button("Reload Dock") { model.restartDock() }.keyboardShortcut("r")
                Divider()
                Button("Restore Original Dock…") { model.confirmRestore = true }
                    .disabled(!DockManager.hasOriginalBackup)
                Button("Show Backups in Finder") {
                    Paths.ensure(Paths.dockBackups)
                    NSWorkspace.shared.open(Paths.support)
                }
            }
        }
    }
}

struct ManagerRootView: View {
    @ObservedObject var model: ManagerModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selection) {
                Section("Folders") {
                    ForEach(model.folders) { f in
                        HStack(spacing: 9) {
                            Image(nsImage: model.preview(f, pixels: 96))
                                .resizable().frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: f.name).lineLimit(1)
                                Group {
                                    if f.apps.count == 1 { Text("1 item") } else { Text("\(f.apps.count) items") }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if model.isInDock(f.id) {
                                Image(systemName: "dock.rectangle")
                                    .foregroundStyle(.secondary)
                                    .help("In the Dock")
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(f.id)
                        .contextMenu {
                            Button(model.isInDock(f.id) ? "Remove from Dock" : "Add to Dock") {
                                model.isInDock(f.id) ? model.removeFromDock(f.id) : model.addToDock(f.id)
                            }
                            Button("Show in Finder") { model.revealInFinder(f.id) }
                            Divider()
                            Button("Delete…", role: .destructive) { model.pendingDelete = f.id }
                        }
                    }
                    .onMove { model.moveFolders(from: $0, to: $1) }
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { model.addFolder() } label: {
                        Label("New Folder", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }
                .padding(10)
            }
        } detail: {
            if let id = model.selection, model.folder(id) != nil {
                FolderEditor(model: model, id: id).id(id)
            } else {
                ContentUnavailableView {
                    Label("No Folders Yet", systemImage: "square.grid.2x2")
                } description: {
                    Text("Create a folder, put apps in it and place it in the Dock.")
                } actions: {
                    Button("New Folder") { model.addFolder() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .alert("Delete Folder?", isPresented: Binding(get: { model.pendingDelete != nil },
                                                        set: { if !$0 { model.pendingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let id = model.pendingDelete { model.delete(id) }
                model.pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { model.pendingDelete = nil }
        } message: {
            Text("The folder is removed from the Dock. The apps inside of course stay installed.")
        }
        .alert("Restore Original Dock?", isPresented: $model.confirmRestore) {
            Button("Restore", role: .destructive) { model.restoreOriginalDock() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The app section of the Dock is reset to how it was before “Dock Ordner” changed it for the first time.")
        }
        .alert("Error", isPresented: Binding(get: { model.errorMessage != nil },
                                               set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(verbatim: model.errorMessage ?? "")
        }
    }
}

struct FolderEditor: View {
    @ObservedObject var model: ManagerModel
    let id: UUID
    @State private var name = ""
    @State private var showPicker = false
    @State private var dropTargeted = false

    var body: some View {
        if let folder = model.folder(id) {
            VStack(alignment: .leading, spacing: 0) {
                if model.dockNeedsRestart {
                    HStack {
                        Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(.orange)
                        Text("The icon has changed – reload the Dock to see it there.")
                            .font(.callout)
                        Spacer()
                        Button("Reload Dock") { model.restartDock() }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Color.orange.opacity(0.12))
                }

                header(folder)
                Divider()

                HStack {
                    Text("Contents").font(.headline)
                    Text(verbatim: "\(folder.apps.count)").foregroundStyle(.secondary)
                    Spacer()
                    Button { model.sortApps(id) } label: { Label("A–Z", systemImage: "arrow.up.arrow.down") }
                        .disabled(folder.apps.count < 2)
                        .help("Sort alphabetically")
                    Button { pickFiles() } label: { Label("File/Folder…", systemImage: "doc") }
                    Button { showPicker = true } label: { Label("Add Apps…", systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20).padding(.vertical, 10)

                List {
                    ForEach(folder.apps, id: \.self) { path in
                        AppRow(path: path) { model.removeApp(id, path) }
                    }
                    .onMove { model.moveApps(id, from: $0, to: $1) }
                }
                .overlay {
                    if folder.apps.isEmpty {
                        ContentUnavailableView("Still Empty", systemImage: "square.dashed",
                                               description: Text("Use “Add Apps” – or drag apps here from the Finder."))
                    }
                }
                .overlay {
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: 3).padding(6)
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    model.addApps(id, urls.filter(\.isFileURL).map { $0.standardizedFileURL.path })
                    return true
                } isTargeted: { dropTargeted = $0 }
            }
            .navigationTitle(folder.name)
            .onAppear { name = folder.name }
            .sheet(isPresented: $showPicker) {
                AppPicker(model: model, folderID: id)
            }
        }
    }

    @ViewBuilder
    private func header(_ folder: DockFolder) -> some View {
        HStack(alignment: .top, spacing: 22) {
            Image(nsImage: model.preview(folder, pixels: 256))
                .resizable()
                .frame(width: 118, height: 118)
                .onDrag {
                    if let url = model.bundleURL(id) { return NSItemProvider(object: url as NSURL) }
                    return NSItemProvider()
                }
                .help("You can also drag the icon straight to the spot you want in the Dock.")

            VStack(alignment: .leading, spacing: 14) {
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.title2)
                    .frame(maxWidth: 360)
                    .onChange(of: name) { _, new in
                        let trimmed = new.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty, trimmed != folder.name { model.rename(id, to: trimmed) }
                    }

                HStack(spacing: 8) {
                    ForEach(folderPalette.indices, id: \.self) { i in
                        let c = folderPalette[i]
                        Button { model.setColor(id, i) } label: {
                            Circle()
                                .fill(LinearGradient(colors: [Color(nsColor: c.top), Color(nsColor: c.bottom)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(Color.primary.opacity(0.15)))
                                .overlay(Circle().stroke(Color.accentColor, lineWidth: 2.5).padding(-4)
                                    .opacity(folder.colorIndex == i ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                        .help(LocalizedStringKey(c.name))
                    }
                }
                .padding(.leading, 4)

                HStack(spacing: 10) {
                    if model.isInDock(id) {
                        Label("In the Dock", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("Remove from Dock") { model.removeFromDock(id) }
                    } else {
                        Button { model.addToDock(id) } label: {
                            Label("Add to Dock", systemImage: "dock.arrow.down.rectangle")
                        }
                        .buttonStyle(.borderedProminent)
                        Text("or drag the icon into the Dock").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { model.revealInFinder(id) } label: { Image(systemName: "folder") }
                        .help("Show folder app in Finder")
                    Button(role: .destructive) { model.pendingDelete = id } label: { Image(systemName: "trash") }
                        .help("Delete folder")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add")
        if panel.runModal() == .OK {
            model.addApps(id, panel.urls.map { $0.standardizedFileURL.path })
        }
    }
}

struct AppRow: View {
    let path: String
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        let missing = !FileManager.default.fileExists(atPath: path)
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            Image(nsImage: IconCache.icon(path)).resizable().frame(width: 30, height: 30)
                .opacity(missing ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: AppCatalog.displayName(path))
                (missing ? Text("No longer available") : Text(verbatim: (path as NSString).deletingLastPathComponent))
                    .font(.caption).foregroundStyle(missing ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0.35)
            .help("Remove from folder")
        }
        .padding(.vertical, 3)
        .onHover { hover = $0 }
    }
}

struct AppPicker: View {
    @ObservedObject var model: ManagerModel
    let folderID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var source = 0
    @State private var query = ""
    @State private var selected: [String] = []
    @State private var removeFromDock = true
    @State private var all: [AppInfo] = []
    @State private var loading = true

    private var inFolder: Set<String> { Set(model.folder(folderID)?.apps ?? []) }

    private var list: [AppInfo] {
        let base = source == 0 ? model.dockApps : all
        let q = query.trimmingCharacters(in: .whitespaces)
        return base.filter { !inFolder.contains($0.path) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
    }

    private var selectedInDock: [String] { selected.filter { model.dockPaths.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $source) {
                    Text("From the Dock").tag(0)
                    Text("All Apps").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
                Spacer()
                TextField("Search", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding(12)

            List(list) { app in
                Toggle(isOn: Binding(
                    get: { selected.contains(app.path) },
                    set: { on in
                        if on { if !selected.contains(app.path) { selected.append(app.path) } }
                        else { selected.removeAll { $0 == app.path } }
                    }
                )) {
                    HStack(spacing: 8) {
                        Image(nsImage: IconCache.icon(app.path)).resizable().frame(width: 26, height: 26)
                        Text(verbatim: app.name)
                        if source == 1 && model.dockPaths.contains(app.path) {
                            Text("in Dock").font(.caption).foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
            .overlay {
                if source == 1 && loading { ProgressView() }
                else if list.isEmpty {
                    ContentUnavailableView(source == 0 ? "No more apps in the Dock" : "Nothing found",
                                           systemImage: "magnifyingglass")
                }
            }

            Divider()
            HStack {
                Toggle("Remove selected apps from the Dock (\(selectedInDock.count))", isOn: $removeFromDock)
                    .disabled(selectedInDock.isEmpty)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add (\(selected.count))") {
                    model.addApps(folderID, selected)
                    if removeFromDock { model.removeAppsFromDock(selectedInDock) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 580, height: 540)
        .onAppear { if model.dockApps.isEmpty { source = 1 } }
        .task {
            all = await Task.detached(priority: .userInitiated) { AppCatalog.installed() }.value
            loading = false
        }
    }
}
