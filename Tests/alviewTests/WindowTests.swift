import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import alview

/// Drives the real window with keys and clicks. With ALVIEW_SNAPSHOTS=<folder>
/// it also saves what the window looks like at each step.
@MainActor
final class WindowTests: XCTestCase {
    private var folder: URL!
    private var delegate: AppDelegate!
    private var model: AppModel { delegate.model }
    private var window: NSWindow { delegate.window }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        for name in ["Tatil", "Notlar"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        for key in ["sort.folder", "sort.marked", "info.sidebar", "grid.size"] { UserDefaults.standard.removeObject(forKey: key) }
        delegate = AppDelegate(library: Library(file: folder.appending(path: "library.json")))
        delegate.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        model.showsSidebar = true
        window.setFrameAutosaveName("")
        window.orderFront(nil)
        // After showing it, so that a small screen does not make it narrower. It can still be lower.
        window.setContentSize(NSSize(width: 1180, height: 780))
    }

    override func tearDown() async throws {
        window.orderOut(nil)
        model.library.saveNow()
        try FileManager.default.removeItem(at: folder)
    }

    func testWalkStarAndLabel() async throws {
        let one = try picture("Tatil/1.jpg", 3000, 2000), two = try picture("Tatil/2.png", 300, 200)
        let ten = try picture("Tatil/10.jpg", 5000, 7000), note = try picture("Notlar/a.gif", 640, 480)
        try Data("x".utf8).write(to: folder.appending(path: "Tatil/film.mp4"))
        try await snapshot("0-welcome")

        delegate.application(NSApp, open: [URL(fileURLWithPath: two)])
        try await until { self.model.folderItems == [one, two, ten] && self.model.zoomPercent == 100 }
        key(.rightArrow)
        XCTAssertEqual(model.current, ten)
        key(.rightArrow)
        XCTAssertEqual(model.current, ten, "stops at the end")
        key(.leftArrow); key(.leftArrow)
        XCTAssertEqual(model.current, one)
        try await until { self.model.zoomPercent < 40 }

        type("s")
        XCTAssertEqual(model.library.starred, [one])
        let red = model.library.addLabel(name: "Tatil", color: .red)
        let green = model.library.addLabel(name: "Baskı", color: .green)
        type("1"); type("2")
        XCTAssertEqual(model.library.labels(of: one), [red, green])
        try await snapshot("1-folder")

        // The same label on a picture of another folder.
        model.open([URL(fileURLWithPath: note)])
        type("1")
        model.tab = .label
        model.labelFilter = red.id
        XCTAssertEqual(model.items, [note, one])
        key(.rightArrow)
        XCTAssertEqual(model.current, one)
        try await until { self.model.folderItems == [one, two, ten] }
        try await snapshot("2-label")

        model.tab = .star
        XCTAssertEqual(model.items, [one])
        type("s")
        XCTAssertEqual(model.items, [])
        try await snapshot("3-star-empty")
    }

    /// The canvas once painted its background over the top bar and the sidebar.
    func testTheCanvasStaysInItsPlace() async throws {
        let one = try picture("Tatil/1.jpg", 1200, 800)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one] && self.pageLayer?.contents != nil }
        let view = try XCTUnwrap(window.contentView)
        for style in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: style)
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
            // Empty places, counted from the top left corner.
            func color(_ x: CGFloat, _ y: CGFloat) throws -> [CGFloat] {
                let color = try XCTUnwrap(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB))
                return [color.redComponent, color.greenComponent, color.blueComponent]
            }
            let canvas = try color(212, view.bounds.height - 4)
            for (name, bar) in [("top bar", try color(view.bounds.width / 2, 6)), ("sidebar", try color(4, view.bounds.height - 40))] {
                let difference = zip(bar, canvas).map { abs($0 - $1) }.max()!
                XCTAssertGreaterThan(difference, 0.03, "\(name), \(style.rawValue): \(bar) is the canvas")
            }
        }
    }

    func testTopBarButtonsTakeClicks() async throws {
        letClicksThroughTheToolbar()
        let one = try picture("Tatil/1.jpg", 1200, 800), two = try picture("Tatil/2.jpg", 1200, 800)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one, two] }
        try await Task.sleep(for: .milliseconds(300))
        // From the right: sidebar, zoom, label, star, separator, next.
        let y = window.frame.height - 26, right = window.frame.width - 14
        click(right - 17, y)
        XCTAssertFalse(model.showsSidebar, "sidebar button")
        click(right - 17, y)
        XCTAssertTrue(model.showsSidebar)
        click(right - 34 - 10 - 37, y)
        try await until { !self.model.fits }
        click(right - 34 - 10 - 74 - 6 - 34 - 6 - 17, y)
        XCTAssertEqual(model.library.starred, [one], "star button")
        click(right - 34 - 10 - 74 - 6 - 34 - 6 - 34 - 10 - 1 - 10 - 17, y)
        XCTAssertEqual(model.current, two, "next button")
        click(right - 34 - 10 - 74 - 6 - 17, y)
        try await until { self.model.isLabelPickerOpen }
        try await Task.sleep(for: .milliseconds(400))
        try await snapshot("5-picker")
        model.isLabelPickerOpen = false
    }

    func testZoomLoadsTheWholePicture() async throws {
        let big = try picture("Tatil/big.jpg", 9000, 6000)
        model.open([URL(fileURLWithPath: big)])
        try await until { self.model.zoomPercent < 20 && self.model.current == big }
        let shown = { (self.pageLayer?.contents as! CGImage?)?.width ?? 0 }
        try await until { shown() > 0 }
        XCTAssertLessThan(shown(), 5000)
        model.canvas.actualSize()
        XCTAssertEqual(model.zoomPercent, 100)
        try await until { shown() == 9000 }
        model.canvas.fit()
        XCTAssertTrue(model.fits)
    }

    func testPicturesThatAreGoneAreNotListed() async throws {
        let one = try picture("Tatil/1.jpg", 60, 40), two = try picture("Notlar/2.jpg", 60, 40)
        model.library.toggleStar(one)
        model.library.toggleStar(two)
        model.openTab(.star)
        try await until { self.model.items.count == 2 }
        let data = try Data(contentsOf: URL(fileURLWithPath: two))
        try FileManager.default.removeItem(atPath: two)
        await model.refreshMarked().value
        XCTAssertEqual(model.items, [one])
        XCTAssertEqual(model.starredCount, 1)
        XCTAssertEqual(model.library.starred.count, 2, "the star is kept")
        try data.write(to: URL(fileURLWithPath: two))
        await model.refreshMarked().value
        XCTAssertEqual(model.items.count, 2)
        XCTAssertEqual(model.starredCount, 2)
    }

    func testAsksBeforeDeletingALabelAndForANewName() async throws {
        let one = try picture("Tatil/1.jpg", 60, 40)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.current == one }
        let red = model.library.addLabel(name: "R", color: .red)
        model.library.toggle(red.id, one)
        var asked: [Int] = []
        var answer = false
        model.dialogs.confirmDeletingLabel = { _, count in asked.append(count); return answer }
        model.deleteLabel(red)
        XCTAssertEqual(asked, [1])
        XCTAssertEqual(model.library.labels, [red], "cancelled")
        answer = true
        model.deleteLabel(red)
        XCTAssertEqual(model.library.labels, [])
        model.dialogs.askForName = { name, ext in name == "1" && ext == "jpg" ? "deniz" : nil }
        model.askForName(one)
        XCTAssertEqual(model.current?.fileName, "deniz.jpg")
    }

    func testSelectsSeveralPicturesAndActsOnAllOfThem() async throws {
        let pictures = try (1...4).map { try picture("Tatil/\($0).jpg", 60, 40) }
        model.open([URL(fileURLWithPath: pictures[0])])
        try await until { self.model.folderItems == pictures }
        model.browse()
        model.toggleSelection(pictures[1])
        model.toggleSelection(pictures[3])
        XCTAssertEqual(model.subjects, [pictures[0], pictures[1], pictures[3]], "the marked picture joins the selection")
        model.toggleSelection(pictures[0])
        XCTAssertEqual(model.subjects, [pictures[1], pictures[3]])
        try await snapshot("22-selection")
        type("s")
        XCTAssertEqual(Set(model.library.starred), [pictures[1], pictures[3]])
        type("s")
        XCTAssertEqual(model.library.starred, [], "all had a star, so all lose it")
        XCTAssertEqual(model.menuTargets(for: pictures[1]), [pictures[1], pictures[3]], "a right-click on the selection")
        XCTAssertEqual(model.menuTargets(for: pictures[2]), [pictures[2]], "a right-click beside it")

        // ⇧ selects a range, Escape lets go of it and stays in the grid.
        model.extendSelection(to: pictures[1])
        XCTAssertEqual(model.subjects, [pictures[0], pictures[1]])
        type(String(NSEvent.SpecialKey.rightArrow.unicodeScalar), flags: .shift)
        XCTAssertEqual(model.subjects, [pictures[0], pictures[1], pictures[2]])
        type("\u{1b}", code: 53)
        XCTAssertTrue(model.selection.isEmpty)
        XCTAssertTrue(model.isBrowsing)

        // ⌘A, then to the Trash together and back with one ⌘Z.
        model.selectAll()
        model.toggleSelection(pictures[0])
        XCTAssertTrue(command("\u{7f}", code: 51))
        XCTAssertEqual(model.folderItems, [pictures[0]])
        XCTAssertEqual(model.browsed, pictures[0])
        XCTAssertTrue(model.selection.isEmpty)
        try await Task.sleep(for: .milliseconds(50)) // Undo groups end with the event.
        model.undo.undo()
        try await until { self.model.folderItems == pictures }

        // Several pictures from Finder open as the grid of their folder, selected.
        model.open([pictures[1], pictures[3]].map { URL(fileURLWithPath: $0) })
        XCTAssertTrue(model.isBrowsing)
        XCTAssertEqual(model.subjects, [pictures[1], pictures[3]])
    }

    func testFollowsTheFolderAndResizesTheGrid() async throws {
        let one = try picture("Tatil/1.jpg", 60, 40)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one] }
        let two = try picture("Tatil/2.jpg", 60, 40)
        try await until { self.model.folderItems == [one, two] }
        try FileManager.default.removeItem(atPath: two)
        try await until { self.model.folderItems == [one] }

        model.browse()
        XCTAssertEqual(model.gridWidth, 212)
        XCTAssertTrue(command("+", code: 24))
        XCTAssertEqual(model.gridWidth, 272)
        XCTAssertTrue(command("-", code: 27))
        XCTAssertTrue(command("-", code: 27))
        XCTAssertEqual(model.gridWidth, 172)
        try await until { self.model.browseColumns > 4 }
        XCTAssertTrue(command("0", code: 29))
        XCTAssertEqual(model.gridWidth, 212)
    }

    func testTurnsAPictureAndShowsItsDetails() async throws {
        let one = try picture("Tatil/1.jpg", 600, 400), two = try picture("Tatil/2.jpg", 300, 200)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one, two] && self.shownWidth == 600 }
        func menu(_ path: String) -> NSMenu {
            let menu = PictureMenu(model: model) { [path] }
            menu.menuNeedsUpdate(menu)
            return menu
        }
        func choose(_ title: String, in menu: NSMenu) {
            let index = menu.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0, title)
            if index >= 0 { menu.performActionForItem(at: index) }
        }

        // Turned to the right, the orange sun on the left goes to the top.
        choose("Rotate Right", in: menu(one))
        try await until { self.shownWidth == 400 }
        XCTAssertEqual(model.library.rotation(of: one), 1)
        XCTAssertEqual(shownImage?.width, 600, "the picture is not drawn again to turn it")
        let top = try screenColor(233.0 / 400, 100.0 / 600), bottom = try screenColor(167.0 / 400, 500.0 / 600)
        XCTAssertTrue(top.redComponent > 0.8 && bottom.redComponent < 0.5, "the sun is at the top: \(top) \(bottom)")
        XCTAssertTrue(command("R", code: 15, shift: true), "⇧⌘R turns it back")
        try await until { self.shownWidth == 600 }
        XCTAssertTrue(model.library.entries.isEmpty, "nothing is kept for a picture that is not turned")
        XCTAssertTrue(command("r", code: 15))
        XCTAssertTrue(command("r", code: 15))
        try await until { self.shownWidth == 600 && self.model.library.rotation(of: one) == 2 }
        // Coming back to a turned picture shows it turned.
        model.step(1)
        try await until { self.shownWidth == 300 }
        model.step(-1)
        try await until { self.shownWidth == 600 && self.pageLayer?.contents != nil }
        let turned = try screenColor(500.0 / 600, 233.0 / 400)
        XCTAssertGreaterThan(turned.redComponent, 0.8, "upside down, the sun is at the bottom right: \(turned)")

        // The details, closed by any key, which does nothing else.
        choose("Get Info", in: menu(one))
        XCTAssertEqual(model.infoPath, one)
        let info = PictureInfo.read(one, turns: 2)
        XCTAssertTrue(info.rows.contains { $0.value == "600 × 400 px" }, "\(info.rows)")
        XCTAssertTrue(info.rows.contains { $0.title == "Rotation" })
        try await snapshot("20-info")
        type("s")
        XCTAssertNil(model.infoPath)
        XCTAssertEqual(model.library.starred, [], "the key only closed the details")
        type("s")
        XCTAssertEqual(model.library.starred, [one])
        XCTAssertTrue(command("i", code: 34))
        XCTAssertEqual(model.infoPath, one)
        key(.rightArrow)
        XCTAssertNil(model.infoPath)
        XCTAssertEqual(model.current, one)

        // ⌘C copies and leaves the details open.
        model.pasteboard = NSPasteboard.withUniqueName()
        defer { model.pasteboard.releaseGlobally() }
        XCTAssertTrue(command("i", code: 34))
        type("c", code: 8, flags: .command)
        XCTAssertEqual(model.infoPath, one, "⌘C does not close the details")
        XCTAssertTrue(command("c", code: 8))
        XCTAssertEqual((model.pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path, one)

        // Kept at the side, the details follow the picture as the keys move on.
        model.pinInfo()
        XCTAssertNil(model.infoPath)
        XCTAssertTrue(model.showsInfoSidebar)
        try await snapshot("21-info-side")
        key(.rightArrow)
        XCTAssertEqual(model.current, two, "the keys work with the details at the side")
        XCTAssertTrue(command("i", code: 34, option: true))
        XCTAssertFalse(model.showsInfoSidebar)
    }

    func testTheSheetFollowsThePicture() async throws {
        let big = try picture("Tatil/big.png", 3000, 2000)
        model.open([URL(fileURLWithPath: big)])
        try await until { self.model.zoomPercent < 40 && self.pageLayer?.contents != nil }
        let sheet = try XCTUnwrap(model.canvas.subviews.first { "\(Swift.type(of: $0))" == "SheetView" })
        let page = try XCTUnwrap(pageView)
        func follows() -> Bool {
            let shown = page.convert(page.bounds, to: model.canvas).intersection(model.canvas.bounds)
            return !sheet.isHidden && abs(sheet.frame.minX - shown.minX) < 1 && abs(sheet.frame.maxY - shown.maxY) < 1
                && abs(sheet.frame.width - shown.width) < 1 && abs(sheet.frame.height - shown.height) < 1
        }
        try await until { follows() }
        model.canvas.actualSize()
        try await until { follows() && self.sheetCovers(sheet) }
        model.canvas.fit()
        try await until { follows() }
    }

    private func sheetCovers(_ sheet: NSView) -> Bool { sheet.frame == model.canvas.bounds }

    func testRightClickMenu() async throws {
        let one = try picture("Tatil/1.jpg", 300, 200), two = try picture("Tatil/2.jpg", 300, 200), ten = try picture("Tatil/10.jpg", 300, 200)
        model.pasteboard = NSPasteboard.withUniqueName()
        defer { model.pasteboard.releaseGlobally() }
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one, two, ten] }
        let red = model.library.addLabel(name: "Tatil", color: .red)
        func menu(_ path: String) -> NSMenu {
            let menu = PictureMenu(model: model) { [path] }
            menu.menuNeedsUpdate(menu)
            return menu
        }
        func choose(_ title: String, in menu: NSMenu) throws {
            let index = menu.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0, title)
            menu.performActionForItem(at: index)
        }

        try choose("Copy", in: menu(two))
        XCTAssertEqual((model.pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path, two)
        try choose("Copy Path", in: menu(two))
        XCTAssertEqual(model.pasteboard.string(forType: .string), two)

        try choose("Star", in: menu(two))
        XCTAssertEqual(menu(two).item(withTitle: "Starred")?.state, .on)
        try choose("Tatil", in: XCTUnwrap(menu(two).item(withTitle: "Add Label")?.submenu))
        XCTAssertEqual(model.library.labels(of: two), [red])

        // The star and the label follow a new name, and undo.
        model.rename(two, to: "deniz")
        let sea = two.folderPath + "/deniz.jpg"
        XCTAssertEqual(model.folderItems, [one, ten, sea])
        XCTAssertEqual(model.library.starred, [sea])
        model.rename(sea, to: "1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sea), "never writes over another file")
        model.rename(sea, to: "../kaçak")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sea))
        try await Task.sleep(for: .milliseconds(50)) // Undo groups end with the event.
        model.rename(sea, to: "Deniz")
        XCTAssertEqual(model.library.starred, [two.folderPath + "/Deniz.jpg"])
        try await Task.sleep(for: .milliseconds(50))
        model.undo.undo()
        XCTAssertEqual(model.library.starred, [sea])

        // To the Trash and back, with the star and the label.
        model.select(sea)
        try await Task.sleep(for: .milliseconds(50))
        try choose("Move to Trash", in: menu(sea))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sea))
        XCTAssertEqual(model.current, ten)
        XCTAssertEqual(model.folderItems, [one, ten])
        XCTAssertEqual(model.library.starred, [])
        try await Task.sleep(for: .milliseconds(50))
        model.undo.undo()
        XCTAssertTrue(FileManager.default.fileExists(atPath: sea))
        XCTAssertEqual(model.library.starred, [sea])
        XCTAssertEqual(model.library.labels(of: sea), [red])
        try await until { self.model.folderItems == [one, ten, sea] }
    }

    func testRightClickReachesTheMenu() async throws {
        let one = try picture("Tatil/1.jpg", 1600, 1000), two = try picture("Tatil/2.jpg", 300, 200)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.folderItems == [one, two] && self.model.zoomPercent < 100 }
        try await Task.sleep(for: .milliseconds(300))
        // The big picture, then the first thumbnail.
        for point in [NSPoint(x: 700, y: 360), NSPoint(x: 104, y: window.frame.height - 200)] {
            NSApp.postEvent(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!, atStart: true)
            _ = NSApp.nextEvent(matching: .rightMouseDown, until: .now + 1, inMode: .default, dequeue: true)
            let hit = try XCTUnwrap(window.contentView!.hitTest(point))
            XCTAssertTrue(hit.menu is PictureMenu, "\(hit.className) at \(point)")
        }
    }

    func testNoButtonIsFocusedAndScrollBarsAreThin() async throws {
        for index in 1...30 { _ = try picture("Tatil/\(index).jpg", 60, 40) }
        window.makeKeyAndOrderFront(nil)
        model.open([folder.appending(path: "Tatil/20.jpg")])
        try await until { self.model.folderItems.count == 30 }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(window.firstResponder === model.canvas, "\(String(describing: window.firstResponder))")
        let handles = handles(window.contentView!)
        XCTAssertFalse(handles.isEmpty)
        for handle in handles {
            let scroll = try XCTUnwrap(handle.scroll)
            XCTAssertFalse(scroll.hasVerticalScroller)
            XCTAssertEqual(scroll.contentView.frame.width, scroll.frame.width)
        }
        try await snapshot("6-many")
    }

    func testAboutOpensFromBothMenus() async throws {
        let one = try picture("Tatil/1.jpg", 1200, 800)
        model.open([URL(fileURLWithPath: one)])
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let places = [(menu.items.first?.submenu, "About alview"), (menu.items.last?.submenu, "About")]
        for (submenu, title) in places {
            let item = try XCTUnwrap(submenu?.item(withTitle: title))
            XCTAssertTrue(delegate.validateMenuItem(item))
            XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: delegate, from: item))
            try await until { self.window.attachedSheet != nil }
            XCTAssertFalse(delegate.validateMenuItem(item))
            try await snapshot("7-about", of: window.attachedSheet)
            model.isAboutOpen = false
            try await until { self.window.attachedSheet == nil }
        }
    }

    func testALabelOpensLikeAFolder() async throws {
        let bill = try picture("Notlar/fatura.jpg", 1200, 800)
        let pictures = try (1...7).map { try picture("Tatil/\($0).jpg", 600, 400 + $0 * 40) }
        let green = model.library.addLabel(name: "elma", color: .green), empty = model.library.addLabel(name: "boş", color: .red)
        for path in pictures.reversed() { model.library.toggle(green.id, path) } // Newest first: 1, 2, 3…
        model.library.toggleStar(pictures[2])
        model.open([URL(fileURLWithPath: bill)])
        try await until { self.model.folderItems == [bill] }

        // The second row of the label list is the first label.
        model.tab = .label
        try await Task.sleep(for: .milliseconds(300))
        click(104, window.frame.height - 52 - 58 - 32 - 15)
        XCTAssertEqual(model.labelFilter, green.id)
        XCTAssertTrue(model.isBrowsing)
        XCTAssertNil(model.browsed, "the bill does not have this label")
        XCTAssertFalse(model.canStep(1))
        try await snapshot("8-browse")

        // A click on the second picture opens it, and the keys stay in the label.
        try await Task.sleep(for: .milliseconds(200))
        let width = (window.frame.width - 208 - 48 + 12) / CGFloat(model.browseColumns)
        click(208 + 24 + width * 1.5 - 6, window.frame.height - 52 - 24 - 96)
        XCTAssertFalse(model.isBrowsing)
        XCTAssertEqual(model.current, pictures[1])
        key(.rightArrow)
        XCTAssertEqual(model.current, pictures[2])
        XCTAssertEqual(model.items, pictures)
        try await snapshot("9-inside")

        // Escape leads back to the list, where the keys mark a picture.
        type("\u{1b}", code: 53)
        XCTAssertTrue(model.isBrowsing)
        XCTAssertEqual(model.browsed, pictures[2])
        XCTAssertEqual(model.browseColumns, 4)
        key(.downArrow)
        XCTAssertEqual(model.browsed, pictures[6])
        key(.upArrow); key(.leftArrow)
        XCTAssertEqual(model.browsed, pictures[1])
        type("s")
        XCTAssertEqual(model.library.starred, [pictures[1], pictures[2]])
        type("1")
        XCTAssertEqual(model.items.count, 6)
        type("1")
        key(.carriageReturn)
        XCTAssertFalse(model.isBrowsing)
        XCTAssertEqual(model.current, pictures[1])

        model.openLabel(empty.id)
        XCTAssertTrue(model.isBrowsing)
        try await snapshot("10-empty")
        type("s")
        XCTAssertEqual(model.library.starred.count, 2, "nothing is marked, so nothing changes")
        type("\u{1b}", code: 53)
        XCTAssertFalse(model.isBrowsing)

        model.openTab(.star)
        XCTAssertTrue(model.isBrowsing)
        model.openTab(.folder)
        XCTAssertFalse(model.isBrowsing)
        XCTAssertEqual(model.current, pictures[1])
    }

    func testSortingSetsTheOrderOfTheKeys() async throws {
        // Larger pictures are larger files; the dates run the other way round.
        let paths = try ["b", "c", "a"].enumerated().map { try picture("Tatil/\($1).png", 200, 200 * ($0 + 1)) }
        for (index, path) in paths.enumerated() {
            let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            try file.seekToEnd()
            try file.write(contentsOf: Data(count: 100_000 * (index + 1)))
            try file.close()
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1e9 - Double(index) * 1e6)], ofItemAtPath: path)
        }
        let (b, c, a) = (paths[0], paths[1], paths[2])
        model.open([URL(fileURLWithPath: b)])
        try await until { self.model.folderItems == [a, b, c] }
        model.browse()
        model.sort = ListSort(.size)
        XCTAssertEqual(model.items, [a, c, b])
        try await snapshot("12-sort")
        model.sort = ListSort(.date)
        XCTAssertEqual(model.items, [b, c, a])
        model.select(b)
        key(.rightArrow)
        XCTAssertEqual(model.current, c)
        await model.refreshFolder()?.value
        XCTAssertEqual(model.items, [b, c, a], "kept when the folder is read again")

        // Labels keep an order of their own.
        let red = model.library.addLabel(name: "R", color: .red)
        for path in [a, b, c] { model.library.toggle(red.id, path) }
        model.openLabel(red.id)
        XCTAssertEqual(model.items, [c, b, a], "newest label first")
        model.sort = ListSort(.size, ascending: true)
        try await until { self.model.items == [b, c, a] }
        model.openTab(.folder)
        XCTAssertEqual(model.sort, ListSort(.date))
    }

    func testAsksForPermissionWhereItIsMissing() async throws {
        let one = try picture("Tatil/1.jpg", 1200, 800), two = try picture("Tatil/2.jpg", 60, 40)
        let refuse: @Sendable (String) throws -> [String] = { _ in
            throw CocoaError(.fileReadNoPermission, userInfo: [NSUnderlyingErrorKey: POSIXError(.EPERM)])
        }
        model.lister = refuse
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.isFolderBlocked }
        XCTAssertEqual(model.items, [one], "the opened picture is still shown")
        XCTAssertFalse(model.isBrowsing)
        try await snapshot("13-blocked-picture")

        // Permission was given meanwhile: coming back to alview is enough.
        model.lister = { try ImageFiles.list(folder: $0) }
        delegate.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        try await until { self.model.items == [one, two] }
        XCTAssertFalse(model.isFolderBlocked)

        model.lister = refuse
        model.open([folder.appending(path: "Notlar")])
        try await until { self.model.isFolderBlocked && self.model.isBrowsing }
        XCTAssertEqual(model.items, [])
        XCTAssertNil(model.current)
        try await snapshot("14-blocked-folder")
        model.lister = { _ in [one, two] }
        model.refreshFolder()
        try await until { self.model.items == [one, two] && !self.model.isFolderBlocked }
        XCTAssertTrue(model.isBrowsing)
    }

    func testOnlyPrivacyProtectionLeadsToSettings() throws {
        let closed = folder.appending(path: "Tatil").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }
        XCTAssertThrowsError(try ImageFiles.list(folder: closed)) { XCTAssertFalse(Permission.isMissing($0)) }
        XCTAssertFalse(Permission.isMissing(for: closed))
        XCTAssertThrowsError(try ImageFiles.list(folder: closed + "-yok")) { XCTAssertFalse(Permission.isMissing($0)) }
        XCTAssertTrue(Permission.isMissing(CocoaError(.fileReadNoPermission, userInfo: [NSUnderlyingErrorKey: POSIXError(.EPERM)])))
    }

    func testAnotherFolderIsChosenInTheSidebar() async throws {
        let one = try picture("Tatil/1.jpg", 1200, 800), two = try picture("Tatil/2.jpg", 60, 40)
        let note = try picture("Notlar/a.png", 640, 480), other = try picture("Notlar/b.png", 640, 480)
        var asked: [String?] = []
        var answer: URL?
        model.dialogs.chooseFolder = { asked.append($0); return answer }
        // The row under the tabs: the name, and the button at its right end.
        let y = window.frame.height - 52 - 58 - 15
        func clickChoose() { click(208 - 12 - 15, y) }
        try await snapshot("15-no-folder")
        click(104, y)
        XCTAssertEqual(asked, [nil], "without a folder the whole row asks for one")

        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.items == [one, two] }
        try await snapshot("16-folder-row")
        clickChoose()
        XCTAssertEqual(asked.last, one.folderPath)
        XCTAssertEqual(model.current, one, "cancelling changes nothing")

        answer = folder.appending(path: "Notlar")
        clickChoose()
        try await until { self.model.items == [note, other] }
        XCTAssertEqual(model.current, note)
        XCTAssertFalse(model.isBrowsing)

        // The name leads to the grid, and from there another folder opens as a grid too.
        click(60, y)
        XCTAssertTrue(model.isBrowsing)
        try await snapshot("17-folder-row-grid")
        answer = folder.appending(path: "Tatil")
        clickChoose()
        try await until { self.model.items == [one, two] && self.model.isBrowsing }
        model.showsSidebar = false
        try await snapshot("18-folder-no-sidebar")
    }

    func testScrollBarsCanBeDragged() async throws {
        let first = try picture("Tatil/100.png", 60, 40)
        let paths = [first] + (101..<400).map { folder.appending(path: "Tatil/\($0).png").path }
        for path in paths.dropFirst() { try FileManager.default.copyItem(atPath: first, toPath: path) }
        model.open([URL(fileURLWithPath: first)])
        try await until { self.model.items.count == paths.count }
        model.browse()
        try await Task.sleep(for: .milliseconds(300))
        let handles = handles(window.contentView!)
        XCTAssertEqual(handles.count, 2, "sidebar and grid")
        for handle in handles {
            let scroll = try XCTUnwrap(handle.scroll)
            let range = scroll.documentView!.frame.height - scroll.contentView.bounds.height
            func top() -> CGFloat { scroll.contentView.bounds.minY }
            // Long after scrolling, and anywhere across the strip, up to the right end
            // of the knob. The last points belong to the edge that resizes the window.
            for x in [1, handle.bounds.width / 2, handle.bounds.width - 4] {
                scroll.contentView.scroll(to: .zero)
                let knob = try XCTUnwrap(handle.knob), space = handle.bounds.height - 8 - knob.height
                func send(_ kind: NSEvent.EventType, _ y: CGFloat) { mouse(kind, handle.convert(NSPoint(x: x, y: y), to: nil)) }
                send(.leftMouseDown, knob.midY)
                XCTAssertEqual(top(), 0, accuracy: 1, "holding it does not scroll")
                send(.leftMouseDragged, knob.midY + space / 2)
                XCTAssertEqual(top(), range / 2, accuracy: 2, "x \(x)")
                send(.leftMouseDragged, knob.midY + space + 500)
                XCTAssertEqual(top(), range, accuracy: 1, "stops at the end")
                send(.leftMouseUp, knob.midY + space + 500)
                // A click beside the knob goes there.
                send(.leftMouseDown, 4 + knob.height / 2 + space / 4)
                send(.leftMouseUp, 4 + knob.height / 2 + space / 4)
                XCTAssertEqual(top(), range / 4, accuracy: 2)
            }
        }
        XCTAssertTrue(model.isBrowsing, "no picture was clicked")
        try await snapshot("19-dragged")
    }

    func testSortMenuOpensWithAClick() async throws {
        letClicksThroughTheToolbar()
        let one = try picture("Tatil/1.jpg", 60, 40)
        model.open([URL(fileURLWithPath: one)])
        model.browse()
        try await Task.sleep(for: .milliseconds(400))
        var titles: [String] = []
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu else { return }
            titles = menu.items.map(\.title)
            // An open menu runs its own loop, and can only be closed from inside it.
            let close = Timer(timeInterval: 0.05, repeats: false) { _ in menu.cancelTrackingWithoutAnimation() }
            RunLoop.main.add(close, forMode: .eventTracking)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        // Left of the sidebar button.
        click(window.frame.width - 14 - 34 - 10 - 61, window.frame.height - 26)
        try await until { !titles.isEmpty }
        for title in ["Name", "Date", "Size", "A to Z"] {
            XCTAssertTrue(titles.contains(title), "\(titles)")
        }
        XCTAssertFalse(titles.contains("Date added"), "folders have no such date")
    }

    func testScrolledPicturesStayBelowTheTopBar() async throws {
        for index in 1...60 { _ = try picture("Tatil/\(index).jpg", 60, 80) }
        model.open([folder.appending(path: "Tatil/1.jpg")])
        try await until { self.model.folderItems.count == 60 }
        model.browse()
        try await Task.sleep(for: .milliseconds(400))
        let before = try topBar()
        // Not to the very end, where a row could happen to stop below the bar.
        for step in [30, 41, 60] {
            while model.browsed?.fileName != "\(step).jpg" { key(.rightArrow) }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(try topBar(), before, "picture \(step)")
        }
        try await snapshot("11-scrolled")
    }

    func testFilesCanBeChangedWhileBrowsing() async throws {
        let pictures = try (1...3).map { try picture("Tatil/\($0).jpg", 60, 40) }
        model.open([URL(fileURLWithPath: pictures[0])])
        try await until { self.model.folderItems == pictures }
        model.browse()
        model.rename(pictures[0], to: "0")
        XCTAssertTrue(model.isBrowsing)
        XCTAssertEqual(model.browsed?.fileName, "0.jpg")
        XCTAssertEqual(model.current?.fileName, "0.jpg")
        try await Task.sleep(for: .milliseconds(50))
        key(.delete)
        XCTAssertEqual(model.folderItems.count, 3, "the delete key alone does not move a picture to the Trash")
        XCTAssertTrue(command("\u{7f}", code: 51), "⌘⌫ does")
        XCTAssertTrue(model.isBrowsing)
        XCTAssertEqual(model.browsed, pictures[1])
        XCTAssertNil(model.current)
        try await Task.sleep(for: .milliseconds(50))
        model.undo.undo()
        XCTAssertTrue(model.isBrowsing)
        try await until { self.model.folderItems.map(\.fileName) == ["0.jpg", "2.jpg", "3.jpg"] }
    }

    func testFullScreenShowsOnlyThePicture() async throws {
        let one = try picture("Tatil/1.jpg", 3000, 2000)
        model.open([URL(fileURLWithPath: one)])
        try await until { self.model.zoomPercent < 40 }
        delegate.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
        try await until { self.model.canvas.frame.size == self.window.contentView!.frame.size }
        let shown = { self.pageView! }
        try await until {
            let frame = shown().convert(shown().bounds, to: self.model.canvas), canvas = self.model.canvas.bounds
            return min(abs(frame.width - canvas.width), abs(frame.height - canvas.height)) < 1 && abs(frame.midY - canvas.midY) < 1
        }
        delegate.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification))
        try await until { self.model.canvas.frame.width < self.window.frame.width }
    }

    func testPlaysGIFsAndReportsBrokenFiles() async throws {
        let gif = try picture("Tatil/a.gif", 300, 200, frames: 6), broken = folder.appending(path: "Tatil/b.png").path
        try Data("broken".utf8).write(to: URL(fileURLWithPath: broken))
        model.open([URL(fileURLWithPath: gif)])
        var frames: [AnyObject] = []
        try await until {
            if let image = self.pageLayer?.contents as AnyObject?, image !== frames.last { frames.append(image) }
            return frames.count >= 4
        }
        model.select(broken)
        try await until { self.model.isUnreadable }
        try await snapshot("4-broken")
        model.select(gif)
        try await until { !self.model.isUnreadable && self.pageLayer?.contents != nil }
    }

    // MARK: Helpers

    private var shownImage: CGImage? { pageLayer?.contents as! CGImage? }

    /// The width of the picture as shown, turned or not.
    private var shownWidth: CGFloat { pageView?.frame.width ?? 0 }

    /// The colour on screen at a place of the shown picture, counted from its top left corner.
    private func screenColor(_ x: CGFloat, _ y: CGFloat) throws -> NSColor {
        let canvas = model.canvas, page = try XCTUnwrap(pageView)
        let shown = page.convert(page.bounds, to: canvas)
        let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / canvas.bounds.width
        let column = Int((shown.minX + x * shown.width) * scale), row = Int((canvas.bounds.height - shown.maxY + y * shown.height) * scale)
        return try XCTUnwrap(bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB))
    }

    private var pageView: NSView? {
        model.canvas.subviews.compactMap { $0 as? NSScrollView }.first?.documentView
    }

    /// The layer with the picture.
    private var pageLayer: CALayer? { pageView?.layer?.sublayers?.first }

    private func until(_ condition: () -> Bool, line: UInt = #line) async throws {
        for _ in 0..<250 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out", line: line)
    }

    private func key(_ key: NSEvent.SpecialKey) { type(String(key.unicodeScalar)) }

    /// A key with ⌘, as the menu bar takes it.
    private func command(_ text: String, code: UInt16 = 0, shift: Bool = false, option: Bool = false) -> Bool {
        var flags: NSEvent.ModifierFlags = .command
        if shift { flags.insert(.shift) }
        if option { flags.insert(.option) }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: text,
                                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        // The actions of the menu bar reach the delegate through the application.
        NSApp.delegate = delegate
        return NSApp.mainMenu!.performKeyEquivalent(with: event)
    }

    private func type(_ text: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = []) {
        NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: text,
                                         charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
    }

    private func handles(_ view: NSView) -> [ScrollHandle] {
        (view as? ScrollHandle).map { [$0] } ?? view.subviews.flatMap(handles)
    }

    private func mouse(_ kind: NSEvent.EventType, _ point: NSPoint) {
        window.sendEvent(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }

    /// On macOS 15 the empty toolbar over our bar passes clicks on only in the key window, which
    /// the window of a test never is. In the app the first click makes it the key window.
    /// macOS 27 always passes them on, so there the toolbar stays.
    private func letClicksThroughTheToolbar() {
        if #unavailable(macOS 27) { window.toolbar = nil }
    }

    private func click(_ x: CGFloat, _ y: CGFloat) {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: y), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            window.sendEvent(event)
        }
    }

    private func picture(_ name: String, _ width: Int, _ height: Int, frames: Int = 1) throws -> String {
        let url = folder.appending(path: name)
        let type = try XCTUnwrap(UTType(filenameExtension: url.pathExtension))
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil))
        for frame in 0..<frames {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(red: 0.35, green: 0.5, blue: 0.9, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(red: 1, green: 0.75, blue: 0.3, alpha: 1))
            context.fillEllipse(in: CGRect(x: width * frame / frames, y: height / 3, width: width / 3, height: width / 3))
            let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]] as CFDictionary
            CGImageDestinationAddImage(file, context.makeImage()!, frames > 1 ? delay : nil)
        }
        XCTAssertTrue(CGImageDestinationFinalize(file))
        return url.path
    }

    /// The pixels of the top bar.
    private func topBar() throws -> Data {
        let view = try XCTUnwrap(window.contentView)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let rows = 50 * bitmap.pixelsHigh / Int(view.bounds.height)
        return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: rows * bitmap.bytesPerRow)
    }

    private func snapshot(_ name: String, of other: NSWindow? = nil) async throws {
        guard let target = ProcessInfo.processInfo.environment["ALVIEW_SNAPSHOTS"] else { return }
        try await Task.sleep(for: .milliseconds(500))
        for style in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: style)
            other?.appearance = window.appearance
            try await Task.sleep(for: .milliseconds(200))
            let view = (other ?? window).contentView!.superview!
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let file = URL(fileURLWithPath: target).appending(path: "\(name)\(style == .aqua ? "" : "-dark").png")
            try bitmap.representation(using: .png, properties: [:])!.write(to: file)
        }
    }
}
