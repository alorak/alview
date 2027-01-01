import ImageIO
import UniformTypeIdentifiers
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
        library.saveNow()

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
        let library = Library(file: file)
        library.addLabel(name: "R", color: .red)
        library.saveNow()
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

    func testSortsByTheDateTaken() throws {
        let a = try photo("a.jpg", taken: "2020:05:01 10:00:00", modified: Date(timeIntervalSince1970: 1.7e9))
        let b = try photo("b.jpg", taken: "2022:01:01 09:00:00", modified: Date(timeIntervalSince1970: 1.5e9))
        let c = try photo("c.jpg", taken: nil, modified: Date(timeIntervalSince1970: 1.62e9)) // 2021
        let info = ListSort.info(of: [a, b, c], taken: true)
        XCTAssertEqual(info[a]?.taken, ImageFiles.exifDate("2020:05:01 10:00:00"))
        XCTAssertNil(info[c]?.taken)
        XCTAssertEqual(ListSort(.taken).apply(to: [a, b, c], info: info), [b, c, a], "a picture without a date taken goes by its file date")
        XCTAssertEqual(ListSort(.date).apply(to: [a, b, c], info: info), [a, c, b])
        XCTAssertNil(ListSort.info(of: [a]).first?.value.taken, "read only when asked")
        let again = ListSort.info(of: [a], known: info)
        XCTAssertEqual(again[a]?.keeping(info[a]!).taken, info[a]?.taken, "kept while the file is the same")
    }

    func testAllLabelledPicturesGoByTheirNewestLabel() throws {
        let a = try make("a.png"), b = try make("b.png")
        let library = Library(file: file)
        let red = library.addLabel(name: "R", color: .red), blue = library.addLabel(name: "B", color: .blue)
        library.toggle(red.id, a)
        library.toggle(red.id, b)
        library.toggle(blue.id, a)
        XCTAssertEqual(library.labelled(nil), [a, b])
    }

    private func photo(_ name: String, taken: String?, modified: Date) throws -> String {
        let url = folder.appending(path: name)
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let properties = taken.map { [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: $0]] as CFDictionary }
        CGImageDestinationAddImage(file, context.makeImage()!, properties)
        XCTAssertTrue(CGImageDestinationFinalize(file))
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url.path
    }

    /// Every text of the code has a Turkish one; a missing one would show up in English.
    func testEveryTextHasATurkishOne() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let table = try XCTUnwrap(NSDictionary(contentsOf: root.appending(path: "Resources/tr.lproj/Localizable.strings")) as? [String: String])
        let call = try NSRegularExpression(pattern: #"String\(localized: "((?:[^"\\]|\\.)*)""#)
        let value = try NSRegularExpression(pattern: #"\\\(([^)]*)\)"#)
        var count = 0
        for file in try FileManager.default.contentsOfDirectory(at: root.appending(path: "Sources/alview"), includingPropertiesForKeys: nil) {
            let code = try String(contentsOf: file, encoding: .utf8)
            for match in call.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                let literal = String(code[Range(match.range(at: 1), in: code)!]) as NSString
                var key = ""
                var last = 0
                for part in value.matches(in: literal as String, range: NSRange(location: 0, length: literal.length)) {
                    key += literal.substring(with: NSRange(location: last, length: part.range.location - last))
                    key += ["count", "number"].contains(literal.substring(with: part.range(at: 1))) ? "%lld" : "%@"
                    last = part.range.location + part.range.length
                }
                key += literal.substring(from: last)
                key = key.replacingOccurrences(of: "\\\"", with: "\"")
                XCTAssertNotNil(table[key], "\(file.lastPathComponent): \(key)")
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 100)
    }
}
