import Foundation

/// The order of a list, in the grid, in the sidebar and for the arrow keys.
struct ListSort: Equatable {
    enum Key: String, CaseIterable {
        case added, name, date, taken, size

        var title: String {
            switch self {
            case .added: String(localized: "Date added")
            case .name: String(localized: "Name")
            case .date: String(localized: "Date")
            case .taken: String(localized: "Date taken")
            case .size: String(localized: "Size")
            }
        }

        /// The names of the two directions: ascending, descending.
        var directions: (String, String) {
            switch self {
            case .added, .date, .taken: (String(localized: "Oldest first"), String(localized: "Newest first"))
            case .name: (String(localized: "A to Z"), String(localized: "Z to A"))
            case .size: (String(localized: "Smallest first"), String(localized: "Largest first"))
            }
        }
    }

    struct FileInfo: Equatable {
        /// When the file was last changed; copies of photos usually keep it.
        var date: Date
        var size: Int
        /// When the photo was taken, as the camera wrote it. Read only for that order.
        var taken: Date?

        /// Keeps the date taken that was read before, as long as the file is the same.
        func keeping(_ old: FileInfo) -> FileInfo {
            var info = self
            if info.taken == nil, old.date == date, old.size == size { info.taken = old.taken }
            return info
        }
    }

    var key: Key
    var ascending: Bool

    /// Names start at A; dates and sizes with the newest and the largest.
    init(_ key: Key, ascending: Bool? = nil) {
        self.key = key
        self.ascending = ascending ?? (key == .name)
    }

    /// "date-down", as kept in the settings.
    init?(stored: String?) {
        guard let parts = stored?.split(separator: "-"), parts.count == 2, let key = Key(rawValue: String(parts[0])) else { return nil }
        self.init(key, ascending: parts[1] == "up")
    }

    var stored: String { "\(key.rawValue)-\(ascending ? "up" : "down")" }

    /// `paths` come with the newest addition first. Equal files go by name, unknown ones to the end.
    func apply(to paths: [String], info: [String: FileInfo]) -> [String] {
        func byName(_ a: String, _ b: String) -> Bool {
            let order = a.fileName.localizedStandardCompare(b.fileName)
            return order == .orderedSame ? a < b : order == .orderedAscending
        }
        func by<Value: Comparable>(_ value: (FileInfo) -> Value) -> [String] {
            paths.sorted { a, b in
                guard let left = info[a].map(value), let right = info[b].map(value) else {
                    return info[a] == nil && info[b] == nil ? byName(a, b) : info[a] != nil
                }
                return left == right ? byName(a, b) : ascending ? left < right : left > right
            }
        }
        switch key {
        case .added: return ascending ? paths.reversed() : paths
        case .name: return paths.sorted { ascending ? byName($0, $1) : byName($1, $0) }
        case .date: return by(\.date)
        // Pictures without a date taken, such as screenshots, go by their file date.
        case .taken: return by { $0.taken ?? $0.date }
        case .size: return by(\.size)
        }
    }

    /// With `taken`, also reads when each photo was taken, which takes longer; `known`
    /// saves reading it again for files that did not change.
    static func info(of paths: [String], taken: Bool = false, known: [String: FileInfo] = [:]) -> [String: FileInfo] {
        var result: [String: FileInfo] = [:]
        for path in paths {
            guard let values = try? FileManager.default.attributesOfItem(atPath: path),
                  let date = values[.modificationDate] as? Date, let size = values[.size] as? Int else { continue }
            var file = FileInfo(date: date, size: size)
            if taken { file.taken = known[path].flatMap { file.keeping($0).taken } ?? ImageFiles.dateTaken(path) }
            result[path] = file
        }
        return result
    }
}
