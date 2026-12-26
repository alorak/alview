import Foundation
import Observation

struct ImageLabel: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var color: LabelColor
}

enum LabelColor: String, Codable, CaseIterable {
    case red, orange, yellow, green, teal, blue, purple, pink, brown, gray

    var hex: UInt32 {
        switch self {
        case .red: 0xe5484d
        case .orange: 0xf2762e
        case .yellow: 0xe8b10c
        case .green: 0x30a46c
        case .teal: 0x12a5a5
        case .blue: 0x3b6cf0
        case .purple: 0x8e4ec6
        case .pink: 0xe0559b
        case .brown: 0xa0714f
        case .gray: 0x8792a5
        }
    }

    var title: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .brown: String(localized: "Brown")
        case .gray: String(localized: "Gray")
        }
    }
}

/// Stars and labels. They live in one JSON file; the pictures are never touched.
@MainActor @Observable
final class Library {
    struct Entry: Codable, Equatable {
        /// Finds the file again after it is moved or renamed.
        var bookmark: Data?
        var starred: Date?
        /// Label id → when it was given.
        var labels: [String: Date] = [:]
        var isEmpty: Bool { starred == nil && labels.isEmpty }
    }

    private struct Stored: Codable {
        var version = 1
        var labels: [ImageLabel] = []
        var entries: [String: Entry] = [:]
    }

    private(set) var labels: [ImageLabel] = []
    private(set) var entries: [String: Entry] = [:]
    @ObservationIgnored private let file: URL

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory.appending(path: "alview/library.json")
    }

    init(file: URL = Library.defaultFile) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            labels = stored.labels
            entries = stored.entries
        } else {
            // Keep a file we cannot read instead of writing over it.
            let copy = file.deletingLastPathComponent()
                .appending(path: "library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: copy)
        }
    }

    // MARK: Reading

    /// Newest first.
    var starred: [String] {
        entries.compactMap { path, entry in entry.starred.map { (path, $0) } }
            .sorted { ($1.1, $0.0) < ($0.1, $1.0) }
            .map(\.0)
    }

    /// The pictures with this label, or with any label. Newest first.
    func labelled(_ label: String?) -> [String] {
        entries.compactMap { path, entry -> (String, Date)? in
            let date = label.map { entry.labels[$0] } ?? entry.labels.values.min()
            return date.map { (path, $0) }
        }
        .sorted { ($1.1, $0.0) < ($0.1, $1.0) }
        .map(\.0)
    }

    func isStarred(_ path: String) -> Bool { entries[path]?.starred != nil }

    func has(_ label: String, _ path: String) -> Bool { entries[path]?.labels[label] != nil }

    func labels(of path: String) -> [ImageLabel] {
        guard let given = entries[path]?.labels, !given.isEmpty else { return [] }
        return labels.filter { given[$0.id] != nil }
    }

    func count(_ label: String) -> Int { entries.values.count { $0.labels[label] != nil } }

    // MARK: Changing

    func toggleStar(_ path: String) {
        change(path) { $0.starred = $0.starred == nil ? .now : nil }
    }

    func toggle(_ label: String, _ path: String) {
        change(path) { $0.labels[label] = $0.labels[label] == nil ? .now : nil }
    }

    /// Takes over the star and labels of a renamed picture.
    func rename(_ old: String, to new: String) {
        guard var entry = entries.removeValue(forKey: old) else { return }
        entry.bookmark = Self.bookmark(new) ?? entry.bookmark
        entries[new] = entry
        save()
    }

    /// Forgets a picture; `restore` brings its star and labels back.
    func remove(_ path: String) -> Entry? {
        guard let entry = entries.removeValue(forKey: path) else { return nil }
        save()
        return entry
    }

    func restore(_ entry: Entry, at path: String) {
        var entry = entry
        entry.bookmark = Self.bookmark(path) ?? entry.bookmark
        // A label may have been deleted meanwhile.
        entry.labels = entry.labels.filter { id, _ in labels.contains { $0.id == id } }
        entries[path] = entry.isEmpty ? nil : entry
        save()
    }

    /// An empty name takes the name of the colour.
    @discardableResult
    func addLabel(name: String, color: LabelColor) -> ImageLabel {
        let label = ImageLabel(name: Self.clean(name, color), color: color)
        labels.append(label)
        save()
        return label
    }

    func updateLabel(_ id: String, name: String, color: LabelColor) {
        guard let index = labels.firstIndex(where: { $0.id == id }) else { return }
        labels[index].name = Self.clean(name, color)
        labels[index].color = color
        save()
    }

    func deleteLabel(_ id: String) {
        labels.removeAll { $0.id == id }
        for path in entries.keys where entries[path]?.labels[id] != nil {
            entries[path]?.labels[id] = nil
            if entries[path]?.isEmpty == true { entries[path] = nil }
        }
        save()
    }

    /// Follows pictures that were moved or renamed. Returns old path → new path.
    func followMovedFiles() async -> [String: String] {
        let candidates = entries.compactMapValues(\.bookmark)
        let moved = await Task.detached(priority: .utility) {
            var moved: [String: String] = [:]
            for (path, bookmark) in candidates where !FileManager.default.fileExists(atPath: path) {
                var stale = false
                guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                         bookmarkDataIsStale: &stale),
                      url.filePath != path, !url.path.contains("/.Trash/"),
                      FileManager.default.fileExists(atPath: url.path) else { continue }
                moved[path] = url.filePath
            }
            return moved
        }.value
        guard !moved.isEmpty else { return [:] }
        for (old, new) in moved {
            guard var entry = entries.removeValue(forKey: old) else { continue }
            if let there = entries[new] {
                entry.starred = entry.starred ?? there.starred
                entry.labels.merge(there.labels) { min($0, $1) }
            }
            entry.bookmark = Self.bookmark(new) ?? entry.bookmark
            entries[new] = entry
        }
        save()
        return moved
    }

    private func change(_ path: String, _ body: (inout Entry) -> Void) {
        var entry = entries[path] ?? Entry(bookmark: Self.bookmark(path))
        body(&entry)
        entries[path] = entry.isEmpty ? nil : entry
        save()
    }

    private static func clean(_ name: String, _ color: LabelColor) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? color.title : name
    }

    private static func bookmark(_ path: String) -> Data? {
        try? URL(fileURLWithPath: path).bookmarkData()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(Stored(labels: labels, entries: entries)).write(to: file, options: .atomic)
        } catch {
            NSLog("alview: could not save the library: \(error)")
        }
    }
}
