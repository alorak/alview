import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// What Get Info shows about a picture.
struct PictureInfo: Sendable {
    struct Row: Identifiable, Sendable {
        let title: String
        let value: String
        var id: String { title }
    }

    var rows: [Row] = []

    /// Reads the file; it takes a moment for a large one, so not on the main thread.
    static func read(_ path: String, turns: Int) -> PictureInfo {
        var info = PictureInfo()
        func add(_ title: String, _ value: String?) {
            if let value, !value.isEmpty { info.rows.append(Row(title: title, value: value)) }
        }
        let url = URL(fileURLWithPath: path)
        let ext = (path as NSString).pathExtension
        var properties: [CFString: Any] = [:]
        var frames = 0
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            frames = CGImageSourceGetCount(source)
            properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any] ?? [:]
        }
        let attributes = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        add(String(localized: "Folder"), path.folderPath)
        add(String(localized: "Kind"), UTType(filenameExtension: ext)?.localizedDescription ?? ext.uppercased())
        if let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int {
            // As shown: photos taken sideways are turned.
            let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let (shownWidth, shownHeight) = isTurned ? (height, width) : (width, height)
            var text = "\(shownWidth) × \(shownHeight) px"
            let megapixels = Double(width * height) / 1_000_000
            if megapixels >= 1 { text += " · " + megapixels.formatted(.number.precision(.fractionLength(1))) + " MP" }
            add(String(localized: "Dimensions"), text)
        } else if ImageFiles.isVector(path), let drawing = NSImage(contentsOfFile: path) {
            add(String(localized: "Dimensions"), "\(Int(drawing.size.width)) × \(Int(drawing.size.height)) pt")
        }
        if let bytes = attributes[.size] as? Int { add(String(localized: "File size"), Int64(bytes).formatted(.byteCount(style: .file))) }
        if frames > 1 { add(String(localized: "Frames"), frames.formatted()) }
        if turns != 0 { add(String(localized: "Rotation"), rotation(turns)) }

        let taken = (exif[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(exifDate)
        add(String(localized: "Taken"), taken?.formatted(date: .long, time: .shortened))
        add(String(localized: "Created"), (attributes[.creationDate] as? Date)?.formatted(date: .long, time: .shortened))
        add(String(localized: "Modified"), (attributes[.modificationDate] as? Date)?.formatted(date: .long, time: .shortened))

        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Many cameras repeat the maker in the model: "Canon" and "Canon EOS R6".
        let camera = model.map { model in make.map { model.hasPrefix($0) ? model : "\($0) \(model)" } ?? model } ?? make
        add(String(localized: "Camera"), camera)
        add(String(localized: "Lens"), exif[kCGImagePropertyExifLensModel] as? String)
        add(String(localized: "Exposure"), exposure(exif))
        add(String(localized: "Colour profile"), properties[kCGImagePropertyProfileName] as? String)
        add(String(localized: "Location"), location(properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]))
        return info
    }

    private static func rotation(_ turns: Int) -> String {
        switch ImageLoader.normal(turns) {
        case 1: String(localized: "90° to the right, in alview only")
        case 2: String(localized: "180°, in alview only")
        default: String(localized: "90° to the left, in alview only")
        }
    }

    /// "2024:07:14 18:22:10", as cameras write it.
    private static func exifDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// "1/250 s · f/1.8 · ISO 100 · 26 mm"
    private static func exposure(_ exif: [CFString: Any]) -> String {
        let short = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        var parts: [String] = []
        if let time = exif[kCGImagePropertyExifExposureTime] as? Double, time > 0 {
            parts.append(time >= 1 ? "\(time.formatted(short)) s" : "1/\(Int((1 / time).rounded())) s")
        }
        if let number = exif[kCGImagePropertyExifFNumber] as? Double { parts.append("f/" + number.formatted(short)) }
        if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { parts.append("ISO \(iso)") }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? Double { parts.append(focal.formatted(short) + " mm") }
        return parts.joined(separator: " · ")
    }

    private static func location(_ gps: [CFString: Any]?) -> String? {
        guard let gps, let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        let north = gps[kCGImagePropertyGPSLatitudeRef] as? String ?? "N"
        let east = gps[kCGImagePropertyGPSLongitudeRef] as? String ?? "E"
        let degrees = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(5))
        return "\(latitude.formatted(degrees))° \(north), \(longitude.formatted(degrees))° \(east)"
    }
}

/// The details of a picture over the window. Any key or a click beside it closes it.
struct InfoPanel: View {
    let path: String
    let turns: Int
    let close: () -> Void
    @State private var info: PictureInfo?

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .contentShape(.rect)
                .onTapGesture(perform: close)
            card
        }
        .task(id: "\(turns)|\(path)") {
            let path = path, turns = turns
            info = await Task.detached(priority: .userInitiated) { PictureInfo.read(path, turns: turns) }.value
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "INFO")).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Theme.accentText)
                    Text(path.fileName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(BarButtonStyle(isOn: false, isBoxed: true, width: 30))
                    .focusEffectDisabled()
                    .help(String(localized: "Close"))
                    .accessibilityLabel(String(localized: "Close"))
            }
            .padding(.bottom, 16)

            if let info {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(info.rows) { row in
                        GridRow {
                            Text(row.title).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                            Text(row.value)
                                .foregroundStyle(Theme.text)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.system(size: 12))
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            }

            Text(String(localized: "Press any key to close"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.faint)
                .padding(.top, 18)
        }
        .padding(22)
        .frame(width: 440, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Theme.border) }
        .shadow(color: Theme.shadow, radius: 18, y: 8)
        .accessibilityAddTraits(.isModal)
    }
}
