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
    /// The windows that ask the user something. Replaced in tests.
    @ObservationIgnored var dialogs = Dialogs.system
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
    /// Pictures picked with ⌘ or ⇧ in the grid. The commands act on all of them.
    private(set) var selection: Set<String> = []
    /// Where a ⇧ range starts.
    @ObservationIgnored private var selectionAnchor: String?
    /// The width of a cell of the grid; ⌘+ and ⌘- change it while browsing.
    var gridWidth: Double = AppModel.storedGridWidth {
        didSet { UserDefaults.standard.set(gridWidth, forKey: "grid.size") }
    }
    static let gridWidths: [Double] = [132, 172, 212, 272, 352]
    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private var isFolderRefreshDue = false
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
    /// The picture whose details are shown. Any key but ⌘C closes them.
    private(set) var infoPath: String?
    /// The details at the side, following the picture.
    var showsInfoSidebar = UserDefaults.standard.bool(forKey: "info.sidebar") {
        didSet { UserDefaults.standard.set(showsInfoSidebar, forKey: "info.sidebar") }
    }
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
        canvas.menu = PictureMenu(model: self) { [weak self] in self?.current.map { [$0] } ?? [] }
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

    /// The picture that the star, label and file commands act on.
    var subject: String? { isBrowsing ? browsed : current }

    /// All pictures that the commands act on: the selection in the grid, or the subject alone.
    var subjects: [String] {
        if isBrowsing, !selection.isEmpty { return items.filter { selection.contains($0) } }
        return subject.map { [$0] } ?? []
    }

    /// What a right-click on a thumbnail acts on: the selection it is part of, or the picture alone.
    func menuTargets(for path: String) -> [String] {
        isBrowsing && selection.contains(path) ? subjects : [path]
    }

    // MARK: Selecting

    /// ⌘-click: adds a picture to the selection or takes it out.
    func toggleSelection(_ path: String) {
        if selection.isEmpty, let browsed, browsed != path { selection.insert(browsed) }
        if selection.remove(path) == nil { selection.insert(path) }
        browsed = path
        selectionAnchor = path
    }

    /// ⇧-click or ⇧ with the arrows: everything from where the selection started up to here.
    func extendSelection(to path: String) {
        let items = items
        let anchor = selectionAnchor ?? browsed ?? path
        guard let from = items.firstIndex(of: anchor), let to = items.firstIndex(of: path) else { return }
        selection = Set(items[min(from, to)...max(from, to)])
        selectionAnchor = anchor
        browsed = path
    }

    func selectAll() {
        guard isBrowsing else { return }
        selection = Set(items)
        selectionAnchor = browsed ?? items.first
    }

    func clearSelection() {
        if !selection.isEmpty { selection = [] }
        selectionAnchor = nil
    }

    // MARK: Grid size

    private static var storedGridWidth: Double {
        let stored = UserDefaults.standard.double(forKey: "grid.size")
        return gridWidths.contains(stored) ? stored : 212
    }

    /// One size larger (1) or smaller (-1).
    func resizeGrid(by step: Int) {
        let widths = Self.gridWidths
        let index = widths.firstIndex(of: gridWidth) ?? 2
        gridWidth = widths[min(widths.count - 1, max(0, index + step))]
    }

    func resetGrid() { gridWidth = 212 }

    // MARK: Sorting

    /// The open list is a folder that macOS keeps from us.
    var isListBlocked: Bool { tab == .folder && isFolderBlocked && folderItems.isEmpty }

    var sort: ListSort {
        get { tab == .folder ? folderSort : markedSort }
        set {
            if tab == .folder {
                folderSort = newValue
                folderItems = newValue.apply(to: folderItems, info: info)
                // The dates taken are read only for this order.
                if newValue.key == .taken { refreshFolder() }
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
    /// The task lets tests wait for it.
    @discardableResult
    func refreshMarked() -> Task<Void, Never> {
        let paths = Array(library.entries.keys), taken = markedSort.key == .taken, known = info
        return Task {
            let (found, gone) = await Task.detached(priority: .userInitiated) {
                (ListSort.info(of: paths, taken: taken, known: known), ImageFiles.missing(paths))
            }.value
            add(found)
            if gone != missing { missing = gone }
            settle()
        }
    }

    private func add(_ found: [String: ListSort.FileInfo]) {
        let all = info.merging(found) { old, new in new.keeping(old) }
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

    /// Escape: from a picture up to its list, and back. A selection goes first.
    func toggleBrowsing() {
        if isBrowsing, !selection.isEmpty { return clearSelection() }
        if !isBrowsing { browse() } else if current != nil { isBrowsing = false }
    }

    /// With `extending`, as with ⇧, the selection grows up to the new place.
    func moveInList(columns: Int = 0, rows: Int = 0, extending: Bool = false) {
        let items = items
        if extending, selectionAnchor == nil { selectionAnchor = browsed }
        if let browsed, let index = items.firstIndex(of: browsed) {
            let target = index + columns + rows * browseColumns
            if items.indices.contains(target) { self.browsed = items[target] }
            else if rows > 0, index / browseColumns < (items.count - 1) / browseColumns { self.browsed = items.last }
        } else {
            browsed = items.first
        }
        if extending, let browsed { extendSelection(to: browsed) }
    }

    // MARK: Opening

    func open(_ urls: [URL], asGrid: Bool = false) {
        let pictures = urls.filter(\.isFileURL).map(\.filePath)
            .filter { ImageFiles.isImage($0) && FileManager.default.fileExists(atPath: $0) }
        if pictures.count > 1 { return openSeveral(pictures) }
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

    /// Several pictures from Finder: their folder as a grid, with them selected.
    private func openSeveral(_ pictures: [String]) {
        let first = pictures[0]
        let here = pictures.filter { $0.folderPath == first.folderPath }
        tab = .folder
        select(first)
        browse()
        selection = Set(here)
        selectionAnchor = first
        browsed = first
        let count = pictures.count - here.count
        if count > 0 { say(String(localized: "\(count) pictures in other folders were left out")) }
    }

    func chooseFile() {
        let urls = dialogs.chooseFile()
        if !urls.isEmpty { open(urls) }
    }

    /// Opens another folder the way this one is shown: as a grid, or at its first picture.
    func chooseFolder() {
        guard let url = dialogs.chooseFolder(folder) else { return }
        open([url], asGrid: isBrowsing)
    }

    /// Opens a picture of the list.
    func select(_ path: String) {
        isBrowsing = false
        clearSelection()
        load(path)
    }

    func load(_ path: String) {
        current = path
        isUnreadable = false
        canvas.show(path, turns: library.rotation(of: path))
        if folder != path.folderPath {
            folder = path.folderPath
            folderItems = [path]
            isFolderBlocked = false
            clearSelection()
            watchFolder()
            refreshFolder()
        }
        settle()
    }

    /// The list follows files added, removed or renamed in Finder.
    private func watchFolder() {
        watcher.watch(folder) { [weak self] in self?.folderChanged() }
    }

    /// Several changes in a row are read at once.
    private func folderChanged() {
        guard !isFolderRefreshDue else { return }
        isFolderRefreshDue = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self else { return }
            self.isFolderRefreshDue = false
            self.refreshFolder()
            self.refreshMarked()
        }
    }

    /// The user is back in alview, perhaps from Finder or System Settings.
    func refresh() {
        if isPictureBlocked, let current { canvas.show(current, turns: library.rotation(of: current)) }
        refreshFolder()
        refreshMarked()
        followMovedFiles()
    }

    /// Reads the folder again, for files that were added or removed meanwhile.
    @discardableResult
    func refreshFolder() -> Task<Void, Never>? {
        guard let folder else { return nil }
        return Task {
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
        clearSelection()
        watchFolder()
        tab = .folder
        browse()
    }

    private typealias Listing = (paths: [String], info: [String: ListSort.FileInfo])

    private func list(_ folder: String) async throws -> Listing {
        let lister = lister, taken = folderSort.key == .taken, known = info
        return try await Task.detached(priority: .userInitiated) {
            let paths = try lister(folder)
            return (paths, ListSort.info(of: paths, taken: taken, known: known))
        }.value
    }

    // MARK: Moving

    func canStep(_ step: Int) -> Bool { !isBrowsing && target(step) != nil }

    func step(_ step: Int) { if !isBrowsing, let path = target(step) { select(path) } }

    func goToEnd(first: Bool) {
        guard let path = first ? items.first : items.last else { return }
        if isBrowsing { browsed = path } else { select(path) }
    }

    func target(_ step: Int) -> String? {
        ImageFiles.neighbor(of: current, in: items, anchor: anchor, step: step)
    }

    private func listChanged() {
        anchor = 0
        clearSelection()
        settle()
    }

    /// Remembers the place in the list and gets the neighbours ready.
    func settle() {
        let items = items
        if let current, let index = items.firstIndex(of: current) { anchor = index }
        let near = [1, -1, 2].compactMap { ImageFiles.neighbor(of: current, in: items, anchor: anchor, step: $0) }
        ImageLoader.preload(near, maxPixel: canvas.screenPixels)
    }

    // MARK: Details

    /// Over the window; with the details at the side, the picture is marked there instead.
    func showInfo(_ path: String) {
        isLabelPickerOpen = false
        guard showsInfoSidebar else { return infoPath = path }
        if isBrowsing { browsed = path } else if path != current { select(path) }
    }

    /// From over the window to the side.
    func pinInfo() {
        infoPath = nil
        showsInfoSidebar = true
    }

    func closeInfo() { infoPath = nil }

    func close() {
        current = nil
        canvas.show(nil)
    }

    // MARK: Changes to the files

    /// After a file was renamed: it keeps its place, its details and its selection.
    func renamed(_ old: String, to new: String) {
        info[new] = info.removeValue(forKey: old)
        if let index = folderItems.firstIndex(of: old) {
            folderItems[index] = new
            folderItems = folderSort.apply(to: folderItems, info: info)
        }
        if selection.remove(old) != nil { selection.insert(new) }
        if selectionAnchor == old { selectionAnchor = new }
        if browsed == old { browsed = new }
        if current == old { load(new) }
    }

    /// After files went to the Trash: forgets their marks, which it returns for undo.
    /// The grid marks the picture after them, and the canvas moves on to one, or closes.
    func removed(_ paths: [String]) -> [Library.Entry?] {
        let gone = Set(paths), before = items
        let next = current.flatMap { current in
            before.firstIndex(of: current).flatMap { index in
                before[(index + 1)...].first { !gone.contains($0) } ?? before[..<index].last { !gone.contains($0) }
            }
        }
        let index = before.firstIndex { gone.contains($0) }
        let entries = paths.map { library.remove($0) }
        folderItems.removeAll { gone.contains($0) }
        selection.subtract(gone)
        if let browsed, gone.contains(browsed) {
            let after = items
            self.browsed = after.isEmpty ? nil : after[min(index ?? 0, after.count - 1)]
        }
        if let current, gone.contains(current) {
            if !isBrowsing, let next { load(next) } else { close() }
        } else {
            settle()
        }
        return entries
    }

    /// After files came back from the Trash.
    func restored(_ paths: [String]) {
        if isBrowsing { browsed = paths.first } else if let first = paths.first { load(first) }
        refreshFolder()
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
