// Draws Resources/icon.svg into an .icns file: swift scripts/icon.swift out.icns
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let drawing = NSImage(contentsOfFile: "Resources/icon.svg")!
let folder = FileManager.default.temporaryDirectory.appending(path: "alview-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        drawing.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                           arguments: ["-c", "icns", folder.path, "-o", output.path])
tool.waitUntilExit()
try FileManager.default.removeItem(at: folder)
exit(tool.terminationStatus)
