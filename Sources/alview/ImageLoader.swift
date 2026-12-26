import AppKit
import ImageIO

/// A decoded picture. `image` may be smaller than `size`, which is the size of the file.
final class Picture: @unchecked Sendable {
    let image: CGImage
    let size: CGSize
    let isVector: Bool
    let isAnimated: Bool

    init(image: CGImage, size: CGSize, isVector: Bool, isAnimated: Bool) {
        self.image = image
        self.size = size
        self.isVector = isVector
        self.isAnimated = isAnimated
    }

    var hasAlpha: Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }

    /// The same picture turned clockwise by quarter turns.
    func turned(_ turns: Int) -> Picture? {
        let turns = ImageLoader.normal(turns)
        guard turns != 0 else { return self }
        guard let image = ImageLoader.turn(image, turns) else { return nil }
        let size = turns.isMultiple(of: 2) ? size : CGSize(width: size.height, height: size.width)
        return Picture(image: image, size: size, isVector: isVector, isAnimated: isAnimated)
    }
    /// Whether decoding the file again can give more detail.
    var isReduced: Bool { !isVector && CGFloat(max(image.width, image.height)) < max(size.width, size.height) - 1 }
}

enum ImageLoader {
    /// Larger pictures are reduced to this: the graphics card takes no wider ones.
    static let largest = 16384

    // NSCache and OperationQueue may be used from any thread.
    nonisolated(unsafe) private static let pictures = cache(megabytes: 500)
    nonisolated(unsafe) private static let thumbnails = cache(megabytes: 160)
    nonisolated(unsafe) private static let thumbnailQueue = queue(6, .userInitiated)
    nonisolated(unsafe) private static let preloadQueue = queue(2, .utility)

    static func cached(_ path: String, maxPixel: Int, turns: Int = 0) -> Picture? {
        pictures.object(forKey: key(path, maxPixel, turns))
    }

    /// `turns` turns the picture clockwise, as it was turned in alview.
    static func picture(_ path: String, maxPixel: Int, turns: Int = 0) -> Picture? {
        let key = key(path, maxPixel, turns)
        if let hit = pictures.object(forKey: key) { return hit }
        let made = normal(turns) == 0 ? decode(path, maxPixel: maxPixel) : picture(path, maxPixel: maxPixel)?.turned(turns)
        guard let picture = made else { return nil }
        pictures.setObject(picture, forKey: key, cost: picture.image.bytesPerRow * picture.image.height)
        return picture
    }

    /// Decodes the neighbours early, so that moving on is instant.
    static func preload(_ paths: [(path: String, turns: Int)], maxPixel: Int) {
        preloadQueue.cancelAllOperations()
        for (path, turns) in paths {
            preloadQueue.addOperation { _ = picture(path, maxPixel: maxPixel, turns: turns) }
        }
    }

    static func thumbnail(_ path: String, maxPixel: Int, turns: Int = 0) async -> CGImage? {
        let cancelled = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                thumbnailQueue.addOperation {
                    guard !cancelled.isSet else { return done.resume(returning: nil) }
                    let key = key(path, maxPixel, turns)
                    if let hit = thumbnails.object(forKey: key) { return done.resume(returning: hit.image) }
                    let picture = decode(path, maxPixel: maxPixel)?.turned(turns)
                    if let picture {
                        thumbnails.setObject(picture, forKey: key, cost: picture.image.bytesPerRow * picture.image.height)
                    }
                    done.resume(returning: picture?.image)
                }
            }
        } onCancel: {
            cancelled.set()
        }
    }

    static func decode(_ path: String, maxPixel: Int) -> Picture? {
        if ImageFiles.isVector(path) { return decodeVector(path, maxPixel: maxPixel) }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }

        let type = CGImageSourceGetType(source) as String? ?? ""
        let isAnimated = count > 1 && ["com.compuserve.gif", "public.png", "org.webmproject.webp", "public.heics"].contains(type)
        // Icon files hold the same picture in several sizes.
        let isIcon = ["com.microsoft.ico", "com.apple.icns"].contains(type)
        let index = isIcon ? (0..<count).max { width(source, $0) < width(source, $1) } ?? 0 : CGImageSourceGetPrimaryImageIndex(source)

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
        return Picture(image: image, size: size(source, index) ?? CGSize(width: image.width, height: image.height),
                       isVector: false, isAnimated: isAnimated)
    }

    private static func decodeVector(_ path: String, maxPixel: Int) -> Picture? {
        guard let drawing = NSImage(contentsOfFile: path), drawing.size.width > 0, drawing.size.height > 0 else { return nil }
        let scale = CGFloat(min(maxPixel, 4096)) / max(drawing.size.width, drawing.size.height)
        let width = max(1, Int(drawing.size.width * scale)), height = max(1, Int(drawing.size.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        drawing.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { Picture(image: $0, size: drawing.size, isVector: true, isAnimated: false) }
    }

    /// The size as shown: photos taken sideways are turned.
    private static func size(_ source: CGImageSource, _ index: Int) -> CGSize? {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = info[kCGImagePropertyPixelHeight] as? CGFloat, width > 0, height > 0 else { return nil }
        let turned = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    private static func width(_ source: CGImageSource, _ index: Int) -> CGFloat { size(source, index)?.width ?? 0 }

    /// Contains the date of the file, so that an edited picture is read again.
    private static func key(_ path: String, _ maxPixel: Int, _ turns: Int) -> NSString {
        let date = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
        return "\(maxPixel)|\(normal(turns))|\(date?.timeIntervalSince1970 ?? 0)|\(path)" as NSString
    }

    /// 0 to 3 quarter turns.
    static func normal(_ turns: Int) -> Int { (turns % 4 + 4) % 4 }

    /// Draws the picture turned clockwise by quarter turns.
    static func turn(_ image: CGImage, _ turns: Int) -> CGImage? {
        let turns = normal(turns)
        guard turns != 0 else { return image }
        let width = turns.isMultiple(of: 2) ? image.width : image.height
        let height = turns.isMultiple(of: 2) ? image.height : image.width
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        // The y axis points up, so a negative angle turns clockwise.
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
        return context.makeImage()
    }

    private static func cache(megabytes: Int) -> NSCache<NSString, Picture> {
        let cache = NSCache<NSString, Picture>()
        cache.totalCostLimit = megabytes << 20
        return cache
    }

    private static func queue(_ width: Int, _ quality: QualityOfService) -> OperationQueue {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = width
        queue.qualityOfService = quality
        return queue
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
}
