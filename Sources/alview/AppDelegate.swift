import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    let model: AppModel
    private(set) var window: NSWindow!
    private var keyMonitor: Any?

    init(library: Library) {
        model = AppModel(library: library)
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = makeMenu()

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "alview"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 460)
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        placeWindowButtons()
        let content = NSHostingView(rootView: RootView(model: model))
        content.sizingOptions = []
        // Our own bar fills the title bar. Otherwise lists would scroll on underneath it.
        content.safeAreaRegions = []
        window.contentView = content
        window.center()
        window.setFrameAutosaveName("main")

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        model.open(urls)
        window.makeKeyAndOrderFront(nil)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.library.saveNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: Window

    /// An empty toolbar makes the title bar as tall as ours, which centres the window buttons.
    private func placeWindowButtons() {
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { model.undo }

    func windowWillEnterFullScreen(_ notification: Notification) {
        window.toolbar = nil
        model.isFullScreen = true
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        model.isFullScreen = false
        placeWindowButtons()
    }

    // MARK: Keys

    /// Plain keys, which would otherwise be typed into nothing.
    private func handle(_ event: NSEvent) -> Bool {
        // Any key closes the details, and does nothing else; ⌘C still copies.
        if model.infoPath != nil, event.window === window {
            let isCopy = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
                && event.charactersIgnoringModifiers?.lowercased() == "c"
            if isCopy { return false }
            model.closeInfo()
            return true
        }
        guard event.window === window, !(window.firstResponder is NSText),
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        // With Full Keyboard Access, Space and Return press the button that has the focus.
        let isControlFocused = NSApp.isFullKeyboardAccessEnabled
            && !(window.firstResponder is CanvasView) && window.firstResponder !== window
        if isControlFocused, let key = event.charactersIgnoringModifiers, [" ", "\r", "\u{3}"].contains(key) { return false }
        // With ⇧ the arrows select in the grid.
        let extending = event.modifierFlags.contains(.shift)
        switch event.specialKey {
        case .leftArrow where model.isBrowsing: model.moveInList(columns: -1, extending: extending); return true
        case .rightArrow where model.isBrowsing: model.moveInList(columns: 1, extending: extending); return true
        case .upArrow where model.isBrowsing: model.moveInList(rows: -1, extending: extending); return true
        case .downArrow where model.isBrowsing: model.moveInList(rows: 1, extending: extending); return true
        case .carriageReturn where model.isBrowsing, .enter where model.isBrowsing:
            if let path = model.browsed { model.select(path) }
            return true
        case .leftArrow, .upArrow, .pageUp: model.step(-1); return true
        case .rightArrow, .downArrow, .pageDown: model.step(1); return true
        case .home: model.goToEnd(first: true); return true
        case .end: model.goToEnd(first: false); return true
        // Like in Finder, the key alone does nothing: a picture is not lost by accident.
        case .delete, .backspace:
            if model.subject != nil, !event.isARepeat { model.say(String(localized: "Press ⌘⌫ to move it to the Trash")) }
            return true
        default: break
        }
        if event.keyCode == 53 {
            if model.isFullScreen { window.toggleFullScreen(nil) } else { model.toggleBrowsing() }
            return true
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case " ": if model.isBrowsing { if let path = model.browsed { model.select(path) } } else { model.step(1) }
        case "s": if !event.isARepeat { model.toggleStar() }
        case "l": openLabels()
        case "r": if !event.isARepeat { rename() }
        case "b": model.showsSidebar.toggle()
        case let key?:
            guard let number = Int(key), (1...9).contains(number) else { return false }
            if !event.isARepeat { model.toggleLabel(at: number - 1) }
        default: return false
        }
        return true
    }

    // MARK: Menu

    @objc private func showAbout() {
        window.makeKeyAndOrderFront(nil)
        model.isLabelPickerOpen = false
        model.isAboutOpen = true
    }
    @objc private func showPermissions() { model.openFolderPermissions() }
    @objc private func openFile() { model.chooseFile() }
    @objc private func reveal() { model.reveal(model.subjects) }
    /// Rename and Get Info are for one picture.
    private var onlySubject: String? { model.subjects.count == 1 ? model.subjects.first : nil }
    @objc private func getInfo() { if let path = onlySubject { model.showInfo(path) } }
    @objc private func toggleInfoSidebar() { model.showsInfoSidebar.toggle() }
    @objc private func rotateRight() { model.rotate(model.subjects, by: 1) }
    @objc private func rotateLeft() { model.rotate(model.subjects, by: -1) }
    @objc private func rename() { if let path = onlySubject { model.askForName(path) } }
    @objc private func trash() { model.trash(model.subjects) }
    /// ⌘C, when no text field takes it.
    @objc func copy(_ sender: Any?) { model.copy(model.subjects) }
    /// ⌘A in the grid, when no text field takes it.
    @objc func selectAll(_ sender: Any?) { model.selectAll() }
    @objc private func copyPath() { model.copyPath(model.subjects) }
    @objc private func previous() { model.step(-1) }
    @objc private func next() { model.step(1) }
    @objc private func star() { model.toggleStar() }
    @objc private func openLabels() { if model.current != nil, !model.isFullScreen, !model.isBrowsing { model.isLabelPickerOpen = true } }
    // In the grid, the zoom keys change the size of the thumbnails.
    @objc private func zoomIn() { if model.isBrowsing { model.resizeGrid(by: 1) } else { model.canvas.zoom(by: 1.25) } }
    @objc private func zoomOut() { if model.isBrowsing { model.resizeGrid(by: -1) } else { model.canvas.zoom(by: 0.8) } }
    @objc private func fit() { if model.isBrowsing { model.resetGrid() } else { model.canvas.fit() } }
    @objc private func actualSize() { model.canvas.actualSize() }
    @objc private func browse() { model.toggleBrowsing() }
    @objc private func toggleSidebar() { model.showsSidebar.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // Nothing behind the About window may change.
        if window.attachedSheet != nil { return false }
        switch item.action {
        case #selector(previous): return model.canStep(-1)
        case #selector(next): return model.canStep(1)
        case #selector(star):
            let subjects = model.subjects
            let isStarred = !subjects.isEmpty && subjects.allSatisfy { model.library.isStarred($0) }
            item.title = isStarred ? String(localized: "Remove Star") : String(localized: "Star")
            return !subjects.isEmpty
        case #selector(openLabels): return model.current != nil && !model.isFullScreen && !model.isBrowsing
        case #selector(rename), #selector(getInfo): return onlySubject != nil
        case #selector(copy(_:)), #selector(copyPath), #selector(trash), #selector(reveal), #selector(rotateRight), #selector(rotateLeft):
            return !model.subjects.isEmpty
        case #selector(selectAll(_:)): return model.isBrowsing && !model.items.isEmpty
        case #selector(browse):
            item.title = model.isBrowsing ? String(localized: "Back to Picture") : String(localized: "Show All Pictures")
            return model.current != nil
        case #selector(zoomIn), #selector(zoomOut), #selector(fit): return model.isBrowsing || model.current != nil
        case #selector(actualSize): return model.current != nil && !model.isBrowsing
        case #selector(toggleInfoSidebar):
            item.title = model.showsInfoSidebar ? String(localized: "Hide Info") : String(localized: "Show Info at the Side")
            return !model.isFullScreen
        case #selector(toggleSidebar):
            item.title = model.showsSidebar ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar")
            return !model.isFullScreen
        default: return true
        }
    }

    /// ⌘= also zooms in, as in most apps: on many keyboards + needs Shift.
    private func zoomInWithEquals() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Zoom In"), action: #selector(zoomIn), keyEquivalent: "=")
        item.keyEquivalentModifierMask = .command
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        @discardableResult
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        let app = NSApplication.self
        add("alview", [
            item(String(localized: "About alview"), #selector(showAbout)),
            .separator(),
            item(String(localized: "Hide alview"), #selector(app.hide(_:)), "h"),
            item(String(localized: "Hide Others"), #selector(app.hideOtherApplications(_:)), "h", [.command, .option]),
            .separator(),
            item(String(localized: "Quit alview"), #selector(app.terminate(_:)), "q"),
        ])
        add(String(localized: "File"), [
            item(String(localized: "Open…"), #selector(openFile), "o"),
            item(String(localized: "Get Info"), #selector(getInfo), "i"),
            item(String(localized: "Show in Finder"), #selector(reveal), "r", [.command, .option]),
            .separator(),
            item(String(localized: "Rename…"), #selector(rename)),
            // The delete key types U+007F; it is shown as ⌫.
            item(String(localized: "Move to Trash"), #selector(trash), "\u{7f}"),
            .separator(),
            item(String(localized: "Close"), #selector(NSWindow.performClose(_:)), "w"),
        ])
        add(String(localized: "Edit"), [
            item(String(localized: "Undo"), Selector(("undo:")), "z"),
            item(String(localized: "Redo"), Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item(String(localized: "Cut"), #selector(NSText.cut(_:)), "x"),
            item(String(localized: "Copy"), #selector(NSText.copy(_:)), "c"),
            item(String(localized: "Copy Path"), #selector(copyPath), "c", [.command, .option]),
            item(String(localized: "Paste"), #selector(NSText.paste(_:)), "v"),
            item(String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a"),
        ])
        add(String(localized: "Picture"), [
            item(String(localized: "Previous"), #selector(previous), "[" ),
            item(String(localized: "Next"), #selector(next), "]"),
            .separator(),
            item(String(localized: "Star"), #selector(star), "d"),
            item(String(localized: "Labels…"), #selector(openLabels), "l"),
            .separator(),
            item(String(localized: "Rotate Right"), #selector(rotateRight), "r"),
            item(String(localized: "Rotate Left"), #selector(rotateLeft), "R"),
        ])
        add(String(localized: "View"), [
            item(String(localized: "Zoom In"), #selector(zoomIn), "+"),
            zoomInWithEquals(),
            item(String(localized: "Zoom Out"), #selector(zoomOut), "-"),
            item(String(localized: "Fit to Window"), #selector(fit), "0"),
            item(String(localized: "Actual Size"), #selector(actualSize), "1"),
            .separator(),
            item(String(localized: "Show All Pictures"), #selector(browse), "g"),
            item(String(localized: "Hide Sidebar"), #selector(toggleSidebar), "b"),
            item(String(localized: "Show Info at the Side"), #selector(toggleInfoSidebar), "i", [.command, .option]),
            item(String(localized: "Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        add(String(localized: "Window"), [
            item(String(localized: "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(String(localized: "Zoom"), #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.helpMenu = add(String(localized: "Help"), [
            item(String(localized: "Folder Permissions…"), #selector(showPermissions)),
            .separator(),
            item(String(localized: "About"), #selector(showAbout)),
        ])
        return main
    }
}
