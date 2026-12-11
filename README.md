<p align="center">
  <img src="docs/icon-app.png" width="128" alt="Dock Ordner app icon">
</p>

<h1 align="center">Dock Ordner</h1>

<p align="center">
  <b>Folders for your macOS Dock.</b><br>
  Group apps into folders that live in the Dock as real icons and open a clean app grid when you click them.
</p>

<p align="center">
  <img src="docs/icon-productivity.png" width="96" alt="">
  <img src="docs/icon-media.png" width="96" alt="">
  <img src="docs/icon-utilities.png" width="96" alt="">
</p>

<p align="center">
  <a href="#deutsch">🇩🇪 Deutsch</a>
</p>

---

## Features

- **Real Dock icons**: every folder is its own icon in the app section of the Dock, drawn from the apps inside it, like folders on iPhone and iPad.
- **App grid popup**: click a folder in the Dock and its apps appear right above it. Click one to launch it. Esc, a click outside or a second click on the folder closes the grid.
- **Clean up your Dock**: pick apps straight from your current Dock and remove them from it in one step.
- **Not just apps**: files and folders can go into a folder too.
- **Drag & drop**: drop apps from the Finder into a folder, reorder them, or drag the folder icon to the exact spot you want in the Dock.
- **10 colors**, automatic or alphabetical order, live updates (new apps show up in the popup right away).
- **Safety net**: before the app changes your Dock for the first time it saves the original state. *Dock → Restore Original Dock…* brings it back at any time. The last 20 states are kept as backups too.
- **English & German** interface.
- Native Swift/SwiftUI, no dependencies, no network access, no tracking.

<p align="center">
  <img src="docs/popup.png" width="460" alt="Folder popup above the Dock">
</p>

<p align="center">
  <img src="docs/manager.jpg" width="720" alt="Dock Ordner manager window">
</p>

## Requirements

- macOS 14 Sonoma or later (Apple silicon or Intel)
- To build: the Xcode Command Line Tools (`xcode-select --install`). The full Xcode is not needed.

## Install

### Build from source (recommended)

```bash
git clone https://github.com/Alo775056/dock-ordner.git
cd dock-ordner
./build.sh
```

`build.sh` compiles the app, installs it to `/Applications` (or `~/Applications` if that is not writable) and opens it.

| Command | What it does |
| --- | --- |
| `./build.sh` | build, install and launch |
| `./build.sh --no-install` | only build into `build/` |
| `./build.sh --zip` | build and create `build/DockOrdner.zip` |
| `ARCHS="arm64 x86_64" ./build.sh --zip` | universal build (Apple silicon + Intel) |

### Download a release

Download `DockOrdner.zip` from the [Releases](../../releases) page, unzip it and move **Dock Ordner.app** to your Applications folder.

The app is only ad-hoc signed (not notarized by Apple), so macOS blocks the first launch. Either right-click the app → **Open**, or remove the quarantine flag once:

```bash
xattr -dr com.apple.quarantine "/Applications/Dock Ordner.app"
```

## Usage

1. Open **Dock Ordner** and click **New Folder**.
2. Give it a name and pick a color.
3. Click **Add Apps…** and choose apps *from the Dock* or from *All Apps*. Leave **Remove selected apps from the Dock** checked to clean up your Dock at the same time.
4. Click **Add to Dock**, or drag the big folder icon into the Dock.
5. Click the folder in the Dock and launch apps from the grid.

Changing a folder's apps takes effect immediately. After changing its name or color, click **Reload Dock** (⌘R) so the Dock shows the new icon.

## How it works

Dock Ordner ships as **one executable with two roles**:

- Without a `DockFolderID` key in its `Info.plist` it runs as the **manager app**.
- For every folder the manager generates a tiny **folder app** in
  `~/Library/Application Support/DockOrdner/Ordner/<Name>.app`. It contains a copy of the same executable, its own `Info.plist` with the folder's ID, a generated `.icns` icon and the translations. It is ad-hoc signed locally. When it is launched from the Dock it reads the folder from `folders.json` and shows the popup.

Other details:

- **Data**: `~/Library/Application Support/DockOrdner/folders.json`
- **Dock changes**: written to `com.apple.dock` → `persistent-apps` through `CFPreferences`, followed by `killall Dock`
- **Backups**: `dock-original.plist` (first state ever) and `Backups/` (last 20 states) in the same folder
- **Updates**: when the manager starts and notices that its executable changed, it refreshes all folder apps automatically

### Project layout

```
Sources/
  main.swift          entry point: picks the role, dev command-line flags
  Models.swift        folder model, storage, color palette, app catalog, icon cache
  IconRenderer.swift  draws folder icons and the app icon, writes .icns via iconutil
  DockManager.swift   reads and writes the Dock prefs, backups, builds the folder apps
  ManagerModel.swift  state and actions of the manager app
  ManagerViews.swift  SwiftUI interface of the manager (window, editor, app picker)
  Launcher.swift      the popup that appears when a folder in the Dock is clicked
Resources/
  en.lproj, de.lproj  translations (English is the source language)
Info.plist            manager app Info.plist
build.sh              build script (swiftc only, no Xcode project)
```

### Developer flags

| Flag / variable | Purpose |
| --- | --- |
| `DOCKORDNER_HOME=<dir>` | use a different data folder (great for testing without touching your real setup) |
| `DOCKORDNER_DEBUG=1` | the popup logs its events to stderr |
| `--build-launchers` | rebuild all folder apps |
| `--render-folder-png <out.png> <color> <app…>` | render a folder icon |
| `--snapshot-popup <out.png> <index> [light\|dark]` | render a folder's popup |

Example: test with demo data without changing your Dock:

```bash
DOCKORDNER_HOME=/tmp/dockordner-demo "build/Dock Ordner.app/Contents/MacOS/DockOrdner"
```

## Translations

UI strings are written in English in the code and translated in `Resources/<lang>.lproj/Localizable.strings`. To add a language, copy `de.lproj`, translate the right-hand side of each line and add the language code to `CFBundleLocalizations` in `Info.plist`.

## Contributing

Issues and pull requests are welcome. Please keep it dependency-free and buildable with `./build.sh`. Before opening a PR, make sure `./build.sh --no-install` builds without errors. Test with `DOCKORDNER_HOME` so your real Dock stays untouched.

## Uninstall

1. In Dock Ordner, remove your folders from the Dock (or restore the original Dock via *Dock → Restore Original Dock…*).
2. Delete `/Applications/Dock Ordner.app`.
3. Delete `~/Library/Application Support/DockOrdner`.

## License

[MIT](LICENSE). Dock Ordner is an independent open-source project and is not affiliated with Apple or with any other Dock utility.

---

<a id="deutsch"></a>

## 🇩🇪 Deutsch

**Dock Ordner** bringt Ordner ins macOS-Dock. Jeder Ordner liegt als eigenes Symbol im Dock, das aus den Apps darin besteht. Ein Klick öffnet ein Raster mit den Apps direkt über dem Dock.

**Installieren:** Repository klonen und `./build.sh` ausführen. Dafür reichen die Command Line Tools (`xcode-select --install`). Bei einer heruntergeladenen Release-Version blockiert macOS den ersten Start, weil die App nicht von Apple notarisiert ist. Dann einmal Rechtsklick → **Öffnen** oder:

```bash
xattr -dr com.apple.quarantine "/Applications/Dock Ordner.app"
```

**Benutzung:**
1. **Neuer Ordner** anlegen, einen Namen geben und eine Farbe wählen.
2. Über **Apps hinzufügen …** Apps direkt *aus dem Dock* übernehmen (und dort gleich entfernen) oder aus *Alle Programme* wählen.
3. **Zum Dock hinzufügen** klicken oder das Symbol ins Dock ziehen.
4. Den Ordner im Dock anklicken und eine App starten.

Bevor die App dein Dock zum ersten Mal ändert, legt sie eine Sicherung an. Über **Dock → Ursprüngliches Dock wiederherstellen …** kommst du jederzeit zurück.

Die Oberfläche gibt es auf Deutsch und Englisch, sie richtet sich nach der Systemsprache.

---

<sub>

**AI disclaimer:** This project – code, translations, icons and documentation – was generated with the help of AI (Claude by Anthropic). It has been tested, but please review it before relying on it and use it at your own risk.

**KI-Hinweis:** Dieses Projekt – Code, Übersetzungen, Symbole und Dokumentation – wurde mithilfe von KI (Claude von Anthropic) erstellt. Es wurde getestet, bitte prüfe es trotzdem selbst und nutze es auf eigene Verantwortung.

</sub>
