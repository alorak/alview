import AppKit
import ImageIO

/// Shows one picture: fits it to the window, zooms, pans and plays GIFs.
final class CanvasView: NSView {
    var onStep: (Int) -> Void = { _ in }
    var onZoom: (_ percent: Int, _ fits: Bool) -> Void = { _, _ in }
    /// Called when a picture is on screen (true) or cannot be read (false).
    var onLoad: (Bool) -> Void = { _ in }
    /// Without the space around the picture, for full screen.
    var isBare = false { didSet { sheet.isBare = isBare; needsLayout = true; needsDisplay = true } }

    private let sheet = SheetView()
    private let scroll = CanvasScrollView()
    private let page = NSView()
    /// The picture itself, turned by a transform: turning it costs no memory.
    private let image = CALayer()
    private var picture: Picture?
    private var path: String?
    /// Quarter turns clockwise, as the picture was turned in alview.
    private var turns = 0
    private var fits = true
    private var generation = 0
    private var isLoadingDetail = false

    /// Enough for a picture that fills the screen.
    var screenPixels: Int {
        guard let screen = window?.screen ?? NSScreen.main else { return 2880 }
        return min(4096, Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor))
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Without this macOS lets a view draw beyond its own place, here over the top bar and the sidebar.
        clipsToBounds = true
        // The page hosts a layer of our own, with the picture inside it.
        page.layer = CALayer()
        page.wantsLayer = true
        image.contentsGravity = .resize
        image.minificationFilter = .trilinear
        page.layer?.addSublayer(image)

        scroll.contentView = CenteringClipView()
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.isHidden = true
        scroll.onStep = { [weak self] in self?.onStep($0) }
        scroll.onDoubleClick = { [weak self] in self?.toggleFit(at: $0) }
        sheet.isHidden = true
        addSubview(sheet)
        addSubview(scroll)

        scroll.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        center.addObserver(self, selector: #selector(pinchBegan), name: NSScrollView.willStartLiveMagnifyNotification, object: scroll)
        center.addObserver(self, selector: #selector(pinchEnded), name: NSScrollView.didEndLiveMagnifyNotification, object: scroll)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The picture covers this view, so each layer needs the menu.
    override var menu: NSMenu? {
        didSet { for view in [scroll, scroll.contentView, page] { view.menu = menu } }
    }

    // MARK: Showing

    /// `turns` turns the picture clockwise by quarter turns, as it was turned in alview.
    func show(_ path: String?, turns: Int = 0) {
        generation += 1
        isLoadingDetail = false
        let turns = ImageLoader.normal(turns)
        // The same picture turned: nothing to read again.
        if let path, path == self.path, let picture {
            self.turns = turns
            return present(picture)
        }
        self.path = path
        self.turns = turns
        guard let path else { return clear() }
        let pixels = screenPixels
        if let ready = ImageLoader.cached(path, maxPixel: pixels) { return present(ready) }
        // The old picture stays until the new one is ready, so nothing flashes.
        let mine = generation
        Task {
            let picture = await Task.detached(priority: .userInitiated) {
                ImageLoader.picture(path, maxPixel: pixels)
            }.value
            guard mine == self.generation else { return }
            if let picture { self.present(picture) } else { self.clear(); self.onLoad(false) }
        }
    }

    private func clear() {
        picture = nil
        image.contents = nil
        scroll.isHidden = true
        sheet.isHidden = true
    }

    private func present(_ picture: Picture) {
        self.picture = picture
        fits = true
        setContents(picture.image)
        sheet.hasAlpha = picture.hasAlpha
        scroll.isHidden = false
        page.frame = CGRect(origin: .zero, size: shownSize(of: picture))
        placeImage(picture)
        applyFit()
        onLoad(true)
        if picture.isAnimated { animate() }
    }

    private func setContents(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.image.contents = image
        CATransaction.commit()
    }

    /// The size on the page: a quarter turn swaps width and height.
    private func shownSize(of picture: Picture) -> CGSize {
        turns.isMultiple(of: 2) ? picture.size : CGSize(width: picture.size.height, height: picture.size.width)
    }

    /// Puts the picture in the middle of the page, turned.
    private func placeImage(_ picture: Picture) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        image.setAffineTransform(.identity)
        image.bounds = CGRect(origin: .zero, size: picture.size)
        image.position = CGPoint(x: page.bounds.midX, y: page.bounds.midY)
        // The y axis of these layers points up, so a negative angle turns clockwise.
        image.setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(turns) * .pi / 2))
        CATransaction.commit()
    }

    private func animate() {
        guard let path else { return }
        let mine = generation
        CGAnimateImageAtURLWithBlock(URL(fileURLWithPath: path) as CFURL, nil) { [weak self] _, frame, stop in
            MainActor.assumeIsolated {
                guard let self, self.generation == mine else { stop.pointee = true; return }
                self.setContents(frame)
            }
        }
    }

    /// Replaces the reduced picture with the whole one once the zoom needs it.
    private func loadDetailIfNeeded() {
        guard let picture, let path, picture.isReduced, !picture.isAnimated, !isLoadingDetail else { return }
        let shown = picture.size.width * scroll.magnification * (window?.backingScaleFactor ?? 2)
        guard shown > CGFloat(picture.image.width) * 1.05, picture.image.width < ImageLoader.largest,
              picture.image.height < ImageLoader.largest else { return }
        isLoadingDetail = true
        let mine = generation
        Task {
            let whole = await Task.detached(priority: .userInitiated) {
                ImageLoader.decode(path, maxPixel: ImageLoader.largest)
            }.value
            guard mine == self.generation, let whole else { return }
            self.picture = whole
            self.setContents(whole.image)
        }
    }

    // MARK: Focus

    /// The picture has the keyboard focus, or macOS would frame the first button.
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.initialFirstResponder = self
        window?.makeFirstResponder(self)
    }

    // MARK: Zooming

    private var fitScale: CGFloat {
        guard let picture else { return 1 }
        let space: CGFloat = isBare ? 0 : 48
        let width = max(40, bounds.width - space), height = max(40, bounds.height - space)
        let size = shownSize(of: picture)
        let scale = min(width / size.width, height / size.height)
        // Small photos keep their size, drawings may grow. Full screen fills the screen a bit more.
        return picture.isVector ? scale : min(scale, isBare ? 2 : 1)
    }

    private func applyFit() {
        guard picture != nil, bounds.width > 0 else { return }
        let scale = fitScale
        scroll.minMagnification = min(scale, 1) / 2
        scroll.maxMagnification = max(16, scale * 4)
        if fits { scroll.magnification = scale }
        moved()
    }

    func fit() { fits = true; applyFit() }

    func actualSize() { zoom(to: 1) }

    func zoom(by factor: CGFloat) {
        let target = scroll.magnification * factor
        if factor < 1, target <= fitScale { fit() } else { zoom(to: target) }
    }

    func toggleFit() { toggleFit(at: nil) }

    private func toggleFit(at point: NSPoint?) {
        guard picture != nil else { return }
        if !fits { return fit() }
        zoom(to: abs(fitScale - 1) < 0.01 ? 2 : 1, at: point.map { page.convert($0, from: nil) })
    }

    private func zoom(to scale: CGFloat, at point: NSPoint? = nil) {
        guard picture != nil else { return }
        fits = false
        let visible = scroll.documentVisibleRect
        scroll.setMagnification(scale, centeredAt: point ?? NSPoint(x: visible.midX, y: visible.midY))
        moved()
    }

    @objc private func pinchBegan() { fits = false }

    @objc private func pinchEnded() {
        if scroll.magnification < fitScale { fit() } else { moved() }
    }

    @objc private func moved() {
        guard picture != nil else { return }
        placeSheet()
        onZoom(Int((scroll.magnification * 100).rounded()), fits)
        loadDetailIfNeeded()
    }

    // MARK: Drawing

    override func layout() {
        super.layout()
        scroll.frame = bounds
        applyFit()
    }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    /// The background with its dots. It is drawn again only when the window
    /// changes size or colours, not while the picture moves.
    override func draw(_ dirtyRect: NSRect) {
        if isBare {
            NSColor.black.setFill()
            dirtyRect.fill()
            return
        }
        Theme.canvas.setFill()
        dirtyRect.fill()
        NSGraphicsContext.saveGraphicsState()
        // The dots start at the top left corner, whatever the height.
        NSGraphicsContext.current?.patternPhase = NSPoint(x: 0, y: bounds.height)
        Self.dots(dark: effectiveAppearance.isDark).setFill()
        dirtyRect.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Lays the sheet under the visible part of the picture.
    private func placeSheet() {
        guard let picture else { return sheet.isHidden = true }
        let frame = convert(page.bounds, from: page).intersection(bounds)
        sheet.isHidden = frame.isEmpty || (isBare && !picture.hasAlpha)
        guard !sheet.isHidden, sheet.frame != frame else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheet.frame = frame
        CATransaction.commit()
    }

    private static var dotPatterns: [Bool: NSColor] = [:]

    /// One dot every 19 points, as a pattern that fills the background in one go.
    private static func dots(dark: Bool) -> NSColor {
        if let pattern = dotPatterns[dark] { return pattern }
        let color = Theme.canvasDot.usingColorSpace(.sRGB) ?? .gray
        let image = NSImage(size: NSSize(width: 19, height: 19), flipped: true) { _ in
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: 9.5 - 0.8, y: 9.5 - 0.8, width: 1.6, height: 1.6)).fill()
            return true
        }
        let pattern = NSColor(patternImage: image)
        dotPatterns[dark] = pattern
        return pattern
    }
}

/// White under a photo and a checkerboard under the transparent parts of a picture,
/// with a shadow around it. It is a layer of its own, so moving and zooming the
/// picture only moves it, and nothing is drawn again.
private final class SheetView: NSView {
    var hasAlpha = false { didSet { if hasAlpha != oldValue { needsDisplay = true } } }
    var isBare = false { didSet { if isBare != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    /// The clicks go to the picture above it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.isDark
        var fill = CGColor(gray: 1, alpha: 1)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            fill = (hasAlpha ? Self.checkerboard(dark: isDark) : Theme.checkLight).cgColor
        }
        layer.backgroundColor = fill
        layer.shadowColor = NSColor(hex: 0x1a2942).cgColor
        layer.shadowOpacity = isBare ? 0 : isDark ? 0.8 : 0.22
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: -4)
        updateShadowPath()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateShadowPath()
    }

    /// With a path the shadow costs nothing to draw.
    private func updateShadowPath() {
        layer?.shadowPath = CGPath(rect: bounds.insetBy(dx: 1, dy: 1), transform: nil)
    }

    private static var checkerboards: [Bool: NSColor] = [:]

    private static func checkerboard(dark: Bool) -> NSColor {
        if let pattern = checkerboards[dark] { return pattern }
        let light = Theme.checkLight.usingColorSpace(.sRGB) ?? .white
        let darker = Theme.checkDark.usingColorSpace(.sRGB) ?? .lightGray
        let side: CGFloat = 9
        let image = NSImage(size: NSSize(width: side * 2, height: side * 2), flipped: false) { rect in
            light.setFill()
            rect.fill()
            darker.setFill()
            NSRect(x: 0, y: side, width: side, height: side).fill()
            NSRect(x: side, y: 0, width: side, height: side).fill()
            return true
        }
        let pattern = NSColor(patternImage: image)
        checkerboards[dark] = pattern
        return pattern
    }
}

/// Keeps a picture smaller than the window in the middle.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let page = documentView?.frame else { return rect }
        if rect.width > page.width { rect.origin.x = (page.width - rect.width) / 2 }
        if rect.height > page.height { rect.origin.y = (page.height - rect.height) / 2 }
        return rect
    }
}

/// A sideways swipe changes the picture while the whole width is visible;
/// dragging moves a zoomed picture.
private final class CanvasScrollView: NSScrollView {
    var onStep: (Int) -> Void = { _ in }
    var onDoubleClick: (NSPoint) -> Void = { _ in }
    private var travelled = CGSize.zero
    private var hasStepped = false

    private var showsWholeWidth: Bool {
        guard let page = documentView else { return true }
        return page.frame.width <= contentView.bounds.width + 1
    }

    override func scrollWheel(with event: NSEvent) {
        guard showsWholeWidth, event.hasPreciseScrollingDeltas else { return super.scrollWheel(with: event) }
        if event.phase == .began { travelled = .zero; hasStepped = false }
        if event.momentumPhase.isEmpty {
            travelled.width += event.scrollingDeltaX
            travelled.height += event.scrollingDeltaY
            if !hasStepped, abs(travelled.width) > 45, abs(travelled.width) > abs(travelled.height) * 1.5 {
                hasStepped = true
                onStep(travelled.width < 0 ? 1 : -1)
            }
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick(event.locationInWindow) }
    }

    override func mouseDragged(with event: NSEvent) {
        var origin = contentView.bounds.origin
        origin.x -= event.deltaX / magnification
        origin.y += event.deltaY / magnification
        contentView.scroll(to: contentView.constrainBoundsRect(NSRect(origin: origin, size: contentView.bounds.size)).origin)
        reflectScrolledClipView(contentView)
    }
}
