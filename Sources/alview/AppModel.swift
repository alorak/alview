import AppKit
import Observation

/// What is open, which list the arrow keys walk through, and the commands.
@MainActor @Observable
final class AppModel {
    enum Tab: Int, CaseIterable { case folder, star, label }

    let library: Library
    @ObservationIgnored let canvas = CanvasView()
    @ObservationIgnored let undo = UndoManager()
    @ObservationIgnored var pasteboard = NSPasteboard.general

    private(set) var current: String?
    private(set) var folder: String?
    private(set) var folderItems: [String] = []
    /// macOS did not let us list the folder; only the opened picture is shown.
    private(set) var isFolderBlocked = false
    private(set) var isUnreadable = false
    /// It is unreadable because macOS protects its folder.
    private(set) var isPictureBlocked = false
    /// Replaced in tests, which cannot take a permission away.
    @ObservationIgnored var lister: @Sendable (String) throws -> [String] = { try ImageFiles.list(folder: $0) }
    /// Replaced in tests. Starts next to the open folder, so that its neighbours are in view.
    @ObservationIgnored var askForFolder: (String?) -> URL? = { current in
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = String(localized: "Choose the folder whose pictures you want to see")
        if let current { panel.directoryURL = URL(fileURLWithPath: current.folderPath) }
        return panel.runModal() == .OK ? panel.url : nil
    }
    private(set) var zoomPercent = 100
    private(set) var fits = true
    private(set) var notice: String?

    var tab = Tab.folder { didSet { if tab != oldValue { listChanged() } } }
    /// Nil shows every picture that has a label.
    var labelFilter: String? { didSet { if labelFilter != oldValue { listChanged() } } }
    /// The list itself is shown instead of one of its pictures.
    private(set) var isBrowsing = false
    /// The picture marked with the keys while browsing.
    private(set) var browsed: String?
    @ObservationIgnored var browseColumns = 1
    /// Folders and the lists of stars and labels each keep their own order.
    private var folderSort = ListSort(stored: UserDefaults.standard.string(forKey: "sort.folder")) ?? ListSort(.name)
    private var markedSort = ListSort(stored: UserDefaults.standard.string(forKey: "sort.marked")) ?? ListSort(.added)
    private var info: [String: ListSort.FileInfo] = [:] { didSet { filesVersion &+= 1 } }
    /// Starred or labelled pictures whose files are gone: to the Trash in Finder, or on a
    /// disk that is not connected. They keep their stars and labels but are not listed.
    private(set) var missing: Set<String> = [] { didSet { filesVersion &+= 1 } }
    /// Changes with `info` and `missing`, so that the list of stars or labels is sorted again.
    private var filesVersion = 0
    @ObservationIgnored private var markedCache: (key: MarkedKey, items: [String])?
    var isFullScreen = false { didSet { canvas.isBare = isFullScreen } }
    var isLabelPickerOpen = false { didSet { if !isLabelPickerOpen { isNamingLabel = false } } }
    var isAboutOpen = false
    /// The picture whose details are shown. Any key closes them.
    private(set) var infoPath: String?
    /// The label picker shows the form for a new label.
    var isNamingLabel = false
    var showsSidebar = UserDefaults.standard.object(forKey: "sidebar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsSidebar, forKey: "sidebar") }
    }

    /// Where the current picture was in the list when it was last there.
    @ObservationIgnored private var anchor = 0
    @ObservationIgnored private var noticeCount = 0

    init(library: Library) {
        self.library = library
        canvas.menu = PictureMenu(model: self) { [weak self] in self?.current }
        canvas.onStep = { [weak self] in self?.step($0) }
        canvas.onLoad = { [weak self] isReadable in
            guard let self else { return }
            self.isUnreadable = !isReadable
            self.isPictureBlocked = !isReadable && self.current.map { Permission.isMissing(for: $0) } ?? false
        }
        canvas.onZoom = { [weak self] percent, fits in
            guard let self else { return }
            if self.zoomPercent != percent { self.zoomPercent = percent }
            if self.fits != fits { self.fits = fits }
        }
    }

    /// The pictures of the open tab.
    var items: [String] { tab == .folder ? folderItems : marked }

    private struct MarkedKey: Equatable {
        var tab: Tab, label: String?, sort: ListSort, library: Int, files: Int
    }

    /// The pictures with a star or a label. They are sorted again only after a change,
    /// not each time the window asks for them.
    private var marked: [String] {
        let key = MarkedKey(tab: tab, label: tab == .label ? labelFilter : nil, sort: markedSort,
                            library: library.version, files: filesVersion)
        if let markedCache, markedCache.key == key { return markedCache.items }
        let paths = tab == .star ? library.starred : library.labelled(labelFilter)
        let items = markedSort.apply(to: paths.filter { !missing.contains($0) }, info: info)
        markedCache = (key, items)
        return items
    }

    /// For the tabs and the label rows of the sidebar.
    var starredCount: Int { library.starred.count { !missing.contains($0) } }

    func labelledCount(_ label: String?) -> Int { library.labelled(label).count { !missing.contains($0) } }

    /// What the star, label and file commands act on.
    var subject: String? { isBrowsing ? browsed : current }

    // MARK: Sorting

    /// The open list is a folder that macOS keeps from us.
    var isListBlocked: Bool { tab == .folder && isFolderBlocked && folderItems.isEmpty }

    var sort: ListSort {
        get { tab == .folder ? folderSort : markedSort }
        set {
            if tab == .folder {
                folderSort = newValue
                folderItems = newValue.apply(to: folderItems, info: info)
            } else {
                markedSort = newValue
                refreshMarked()
            }
            UserDefaults.standard.set(newValue.stored, forKey: tab == .folder ? "sort.folder" : "sort.marked")
            settle()
        }
    }

    /// The orders that make sense for the open tab.
    var sortKeys: [ListSort.Key] { ListSort.Key.allCases.filter { $0 != .added || tab != .folder } }

    /// Reads the dates and sizes of the pictures with a star or a label, and which are gone.
    func refreshMarked() {
        let paths = Array(library.entries.keys)
        Task {
            let (found, gone) = await Task.detached(priority: .userInitiated) {
                (ListSort.info(of: paths), ImageFiles.missing(paths))
            }.value
            add(found)
            if gone != missing { missing = gone }
            settle()
        }
    }

    private func add(_ found: [String: ListSort.FileInfo]) {
        let all = info.merging(found) { $1 }
        if all != info { info = all }
    }

    // MARK: Browsing

    func openTab(_ tab: Tab) {
        self.tab = tab
        switch tab {
        case .folder: if current == nil, !folderItems.isEmpty || isFolderBlocked { browse() } else { isBrowsing = false }
        // With nothing to show, the open picture stays, ready for its first star or label.
        case .star, .label: if !items.isEmpty || (tab == .label && labelFilter != nil) { browse() }
        }
    }

    /// Opens a label like a folder; nil opens all labelled pictures.
    func openLabel(_ id: String?) {
        tab = .label
        labelFilter = id
        browse()
    }

    func browse() {
        guard isBrowsing || current != nil || !items.isEmpty || tab == .label || isFolderBlocked else { return }
        browsed = current.flatMap { items.contains($0) ? $0 : nil }
        isLabelPickerOpen = false
        isBrowsing = true
    }

    /// Escape: from a picture up to its list, and back.
    func toggleBrowsing() {
        if !isBrowsing { browse() } else if current != nil { isBrowsing = false }
    }

    func moveInList(columns: Int = 0, rows: Int = 0) {
        let items = items
        guard let browsed, let index = items.firstIndex(of: browsed) else { return self.browsed = items.first }
        let target = index + columns + rows * browseColumns
        if items.indices.contains(target) { self.browsed = items[target] }
        else if rows > 0, index / browseColumns < (items.count - 1) / browseColumns { self.browsed = items.last }
    }

    // MARK: Opening

    func open(_ urls: [URL], asGrid: Bool = false) {
        guard let url = urls.first(where: \.isFileURL) else { return }
        let path = url.filePath
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return say(String(localized: "File not found."))
        }
        if isDirectory.boolValue {
            Task {
                let found: Listing
                do { found = try await list(path) } catch where Permission.isMissing(error) {
                    return showBlockedFolder(path)
                } catch { return say(error.localizedDescription) }
                guard let first = folderSort.apply(to: found.paths, info: found.info).first else {
                    return say(String(localized: "There are no pictures in this folder."))
                }
                tab = .folder
                select(first)
                if asGrid { browse() }
            }
        } else if ImageFiles.isImage(path) {
            tab = .folder
            select(path)
        } else {
            say(String(localized: "alview only opens pictures."))
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image]
        panel.message = String(localized: "Choose a picture or a folder")
        if panel.runModal() == .OK { open(panel.urls) }
    }

    /// Opens another folder the way this one is shown: as a grid, or at its first picture.
    func chooseFolder() {
        guard let url = askForFolder(folder) else { return }
        open([url], asGrid: isBrowsing)
    }

    /// Opens a picture of the list.
    func select(_ path: String) {
        isBrowsing = false
        load(path)
    }

    private func load(_ path: String) {
        current = path
        isUnreadable = false
        canvas.show(path, turns: library.rotation(of: path))
        if folder != path.folderPath {
            folder = path.folderPath
            folderItems = [path]
            isFolderBlocked = false
            refreshFolder()
        }
        settle()
    }

    /// The user is back in alview, perhaps from Finder or System Settings.
    func refresh() {
        if isPictureBlocked, let current { canvas.show(current, turns: library.rotation(of: current)) }
        refreshFolder()
        refreshMarked()
        followMovedFiles()
    }

    /// Reads the folder again, for files that were added or removed meanwhile.
    func refreshFolder() {
        guard let folder else { return }
        Task {
            var found: Listing?, isBlocked = false
            do { found = try await list(folder) } catch { isBlocked = Permission.isMissing(error) }
            guard folder == self.folder else { return }
            isFolderBlocked = isBlocked
            if let found { add(found.info) }
            let items = folderSort.apply(to: found?.paths ?? current.map { [$0] } ?? [], info: info)
            if items != folderItems { folderItems = items }
            settle()
        }
    }

    func followMovedFiles() {
        Task {
            let moved = await library.followMovedFiles()
            if let current, let new = moved[current] { load(new) }
        }
    }

    /// Opens the folder without a picture; the grid then says what is missing.
    private func showBlockedFolder(_ path: String) {
        close()
        folder = path
        folderItems = []
        isFolderBlocked = true
        tab = .folder
        browse()
    }

    private typealias Listing = (paths: [String], info: [String: ListSort.FileInfo])

    private func list(_ folder: String) async throws -> Listing {
        let lister = lister
        return try await Task.detached(priority: .userInitiated) {
            let paths = try lister(folder)
            return (paths, ListSort.info(of: paths))
        }.value
    }

    // MARK: Moving

    func canStep(_ step: Int) -> Bool { !isBrowsing && target(step) != nil }

    func step(_ step: Int) { if !isBrowsing, let path = target(step) { select(path) } }

    func goToEnd(first: Bool) {
        guard let path = first ? items.first : items.last else { return }
        if isBrowsing { browsed = path } else { select(path) }
    }

    private func target(_ step: Int) -> String? {
        ImageFiles.neighbor(of: current, in: items, anchor: anchor, step: step)
    }

    private func listChanged() {
        anchor = 0
        settle()
    }

    /// Remembers the place in the list and gets the neighbours ready.
    private func settle() {
        let items = items
        if let current, let index = items.firstIndex(of: current) { anchor = index }
        let near = [1, -1, 2].compactMap { ImageFiles.neighbor(of: current, in: items, anchor: anchor, step: $0) }
        ImageLoader.preload(near.map { ($0, library.rotation(of: $0)) }, maxPixel: canvas.screenPixels)
    }

    // MARK: Stars and labels

    func toggleStar() { if let subject { library.toggleStar(subject) } }

    func toggleLabel(at index: Int) {
        guard let subject, library.labels.indices.contains(index) else { return }
        library.toggle(library.labels[index].id, subject)
    }

    func deleteLabel(_ label: ImageLabel) {
        let count = library.count(label.id)
        if count > 0 {
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete the label “\(label.name)”?")
            alert.informativeText = String(localized: "It is removed from \(count) picture(s). The pictures are not deleted.")
            alert.addButton(withTitle: String(localized: "Delete Label")).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        if labelFilter == label.id { labelFilter = nil }
        library.deleteLabel(label.id)
    }

    func addNewLabel(to path: String) {
        if isBrowsing || path != current { select(path) }
        isLabelPickerOpen = true
        isNamingLabel = true
    }

    // MARK: Turning and details

    /// Turns a picture clockwise (1) or anticlockwise (-1). The file stays as it is:
    /// alview remembers the turn, like a star.
    func rotate(_ path: String, by turns: Int) {
        library.rotate(path, by: turns)
        if path == current { canvas.show(path, turns: library.rotation(of: path)) }
    }

    func showInfo(_ path: String) {
        isLabelPickerOpen = false
        infoPath = path
    }

    func closeInfo() { infoPath = nil }

    // MARK: Files

    func copy(_ path: String) {
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: path) as NSURL])
        say(String(localized: "Picture copied"))
    }

    func copyPath(_ path: String) {
        pasteboard.clearContents()
        pasteboard.setString(path, forType: .string)
        say(String(localized: "Path copied"))
    }

    func askForName(_ path: String) {
        let ext = (path.fileName as NSString).pathExtension
        let field = NSTextField(string: (path.fileName as NSString).deletingPathExtension)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename the picture")
        alert.informativeText = String(localized: "The extension stays the same: .\(ext)")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { rename(path, to: field.stringValue) }
    }

    func rename(_ path: String, to name: String) {
        do {
            let new = try ImageFiles.rename(path, to: name)
            guard new != path else { return }
            library.rename(path, to: new)
            info[new] = info.removeValue(forKey: path)
            if let index = folderItems.firstIndex(of: path) {
                folderItems[index] = new
                folderItems = folderSort.apply(to: folderItems, info: info)
            }
            if browsed == path { browsed = new }
            if current == path { load(new) }
            let old = (path.fileName as NSString).deletingPathExtension
            undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { model.rename(new, to: old) } }
            undo.setActionName(String(localized: "Rename"))
        } catch ImageFiles.RenameError.invalidName {
            say(String(localized: "This name cannot be used."))
        } catch ImageFiles.RenameError.nameTaken {
            say(String(localized: "There is already a file with this name."))
        } catch {
            say(error.localizedDescription)
        }
    }

    /// Moves on to the next picture. ⌘Z puts the file back with its star and labels.
    func trash(_ path: String) {
        var place: NSURL?
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &place)
        } catch {
            return say(error.localizedDescription)
        }
        let next = target(1) ?? target(-1)
        let index = items.firstIndex(of: path)
        let entry = library.remove(path)
        folderItems.removeAll { $0 == path }
        if browsed == path, let index {
            browsed = items.isEmpty ? nil : items[min(index, items.count - 1)]
        }
        if path == current {
            if !isBrowsing, let next { load(next) } else { close() }
        } else {
            settle()
        }
        guard let place = place as URL? else { return say(String(localized: "Moved to Trash")) }
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.putBack(place, to: path, entry) }
        }
        undo.setActionName(String(localized: "Move to Trash"))
        say(String(localized: "Moved to Trash. Press ⌘Z to undo"))
    }

    private func putBack(_ place: URL, to path: String, _ entry: Library.Entry?) {
        do {
            try FileManager.default.moveItem(at: place, to: URL(fileURLWithPath: path))
        } catch {
            return say(error.localizedDescription)
        }
        if let entry { library.restore(entry, at: path) }
        if isBrowsing { browsed = path } else { load(path) }
        refreshFolder()
    }

    private func close() {
        current = nil
        canvas.show(nil)
    }

    func openFolderPermissions() { NSWorkspace.shared.open(Permission.settings) }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// A short message over the picture.
    func say(_ text: String) {
        notice = text
        noticeCount += 1
        let mine = noticeCount
        Task {
            try? await Task.sleep(for: .seconds(3))
            if mine == noticeCount { notice = nil }
        }
    }
}
