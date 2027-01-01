import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Which files count as pictures, and the order they are shown in.
enum ImageFiles {
    static func isImage(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image)
    }

    static func isVector(_ path: String) -> Bool {
        (path as NSString).pathExtension.lowercased() == "svg"
    }

    /// The pictures of a folder, sorted like Finder sorts by name.
    static func list(folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder)
            .filter { !$0.hasPrefix(".") && isImage($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { (folder as NSString).appendingPathComponent($0) }
    }

    /// When the photo was taken, as the camera wrote it; nil for pictures without it.
    static func dateTaken(_ path: String) -> Date? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options)
                as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] else { return nil }
        let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? exif[kCGImagePropertyExifDateTimeDigitized] as? String
        return text.flatMap(exifDate)
    }

    /// "2024:07:14 18:22:10", as cameras write it, in the time of the place it was taken.
    static func exifDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// The files that are not there. A folder that macOS keeps from alview does not count.
    static func missing(_ paths: [String]) -> Set<String> {
        Set(paths.filter { path in
            var status = stat()
            return lstat(path, &status) != 0 && errno == ENOENT
        })
    }

    enum RenameError: Error { case invalidName, nameTaken }

    /// Renames a file and keeps its extension. Returns the new path.
    static func rename(_ path: String, to name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading dot would hide the file, and Finder shows ":" as "/".
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":") else { throw RenameError.invalidName }
        let ext = (path as NSString).pathExtension
        let new = (path.folderPath as NSString).appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)")
        guard new != path else { return path }
        // "a.jpg" and "A.jpg" are one file on most disks, so that change is allowed.
        guard !FileManager.default.fileExists(atPath: new) || isSameFile(path, new) else { throw RenameError.nameTaken }
        try FileManager.default.moveItem(atPath: path, toPath: new)
        return new
    }

    private static func isSameFile(_ a: String, _ b: String) -> Bool {
        let number = { (try? FileManager.default.attributesOfItem(atPath: $0))?[.systemFileNumber] as? Int }
        return a.lowercased() == b.lowercased() && number(a) != nil && number(a) == number(b)
    }

    /// The next (+1) or previous (-1) picture. If the current one has left the
    /// list, for example because its star was removed, `anchor` is where it was.
    static func neighbor(of current: String?, in items: [String], anchor: Int, step: Int) -> String? {
        guard !items.isEmpty else { return nil }
        let target: Int
        if let current, let index = items.firstIndex(of: current) {
            target = index + step
        } else {
            target = step > 0 ? anchor + step - 1 : anchor + step
        }
        return items.indices.contains(target) ? items[target] : nil
    }
}

extension URL {
    /// One spelling for every file: "/private/tmp/a.png" and "/tmp/a.png" are the same.
    var filePath: String { standardizedFileURL.path }
}

extension String {
    var fileName: String { (self as NSString).lastPathComponent }
    var folderPath: String { (self as NSString).deletingLastPathComponent }
}
