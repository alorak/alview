import XCTest
@testable import alview

@MainActor
final class LibraryTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appending(path: "data/library.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func make(_ name: String) throws -> String {
        let url = folder.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
        return url.path
    }

    func testStarsAndLabelsSurviveARestart() throws {
        let a = try make("one/a.png"), b = try make("two/b.jpg")
        let library = Library(file: file)
        let red = library.addLabel(name: "Tatil", color: .red)
        let blue = library.addLabel(name: "  ", color: .blue)
        library.toggleStar(a)
        library.toggle(red.id, a)
        library.toggle(red.id, b)
        library.toggle(blue.id, b)

        let again = Library(file: file)
        XCTAssertEqual(again.starred, [a])
        XCTAssertEqual(again.labelled(red.id), [b, a], "pictures of different folders, newest first")
        XCTAssertEqual(again.labelled(blue.id), [b])
        XCTAssertEqual(again.labels(of: b), [red, blue])
        XCTAssertEqual(blue.name, LabelColor.blue.title)
    }

    func testDeletingALabelKeepsTheStar() throws {
        let a = try make("a.png"), b = try make("b.png")
        let library = Library(file: file)
        let red = library.addLabel(name: "R", color: .red)
        library.toggleStar(a)
        library.toggle(red.id, a)
        library.toggle(red.id, b)
        library.deleteLabel(red.id)
        XCTAssertEqual(library.labelled(nil), [])
        XCTAssertEqual(Array(library.entries.keys), [a])
    }

    func testFollowsAMovedFile() async throws {
        let old = try make("a.png"), new = folder.appending(path: "sub/b.png").path
        let library = Library(file: file)
        library.toggleStar(old)
        try FileManager.default.createDirectory(atPath: folder.appending(path: "sub").path, withIntermediateDirectories: true)
        try FileManager.default.moveItem(atPath: old, toPath: new)
        let moved = await library.followMovedFiles()
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(library.starred.map(\.fileName), ["b.png"])
    }

    func testKeepsAFileItCannotRead() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: file)
        Library(file: file).addLabel(name: "R", color: .red)
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        XCTAssertEqual(names.count, 2)
    }

    func testListsOnlyPicturesInFinderOrder() throws {
        for name in ["10.png", "2.JPG", "a.gif", "film.mp4", "not.txt", "belge.pdf", ".gizli.png", "ş.webp"] { _ = try make(name) }
        XCTAssertEqual(try ImageFiles.list(folder: folder.path).map(\.fileName), ["2.JPG", "10.png", "a.gif", "ş.webp"])
    }

    func testSorting() {
        let info: [String: ListSort.FileInfo] = [
            "/x/b.png": .init(date: Date(timeIntervalSince1970: 3), size: 10),
            "/x/a.png": .init(date: Date(timeIntervalSince1970: 1), size: 30),
            "/y/10.png": .init(date: Date(timeIntervalSince1970: 2), size: 10),
            "/y/9.png": .init(date: Date(timeIntervalSince1970: 4), size: 20),
        ]
        let list = ["/x/b.png", "/y/lost.png", "/y/10.png", "/x/a.png", "/y/9.png"]
        func sorted(_ key: ListSort.Key, _ ascending: Bool? = nil) -> [String] {
            ListSort(key, ascending: ascending).apply(to: list, info: info).map(\.fileName)
        }
        XCTAssertEqual(sorted(.added), list.map(\.fileName))
        XCTAssertEqual(sorted(.added, true), list.reversed().map(\.fileName))
        XCTAssertEqual(sorted(.name), ["9.png", "10.png", "a.png", "b.png", "lost.png"])
        XCTAssertEqual(sorted(.date), ["9.png", "b.png", "10.png", "a.png", "lost.png"])
        XCTAssertEqual(sorted(.date, true), ["a.png", "10.png", "b.png", "9.png", "lost.png"])
        XCTAssertEqual(sorted(.size), ["a.png", "9.png", "10.png", "b.png", "lost.png"], "equal sizes go by name")
        for key in ListSort.Key.allCases {
            XCTAssertEqual(ListSort(stored: ListSort(key, ascending: true).stored), ListSort(key, ascending: true))
        }
        XCTAssertNil(ListSort(stored: "nonsense"))
    }

    func testNeighbors() {
        let list = ["a", "b", "c"]
        func go(_ current: String?, _ anchor: Int, _ step: Int) -> String? {
            ImageFiles.neighbor(of: current, in: list, anchor: anchor, step: step)
        }
        XCTAssertEqual(go("a", 0, 1), "b")
        XCTAssertNil(go("a", 0, -1))
        XCTAssertNil(go("c", 2, 1))
        // "x" stood between a and b before it left the list.
        XCTAssertEqual(go("x", 1, 1), "b")
        XCTAssertEqual(go("x", 1, -1), "a")
        XCTAssertNil(ImageFiles.neighbor(of: "a", in: [], anchor: 0, step: 1))
    }
}
