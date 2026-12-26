import AppKit
import ImageIO

/// Shows one picture: fits it to the window, zooms, pans and plays GIFs.
final class CanvasView: NSView {
    var onStep: (Int) -> Void = { _ in }
    var onZoom: (_ percent: Int, _ fits: Bool) -> Void = { _, _ in }
    /// Called when a picture is on screen (true) or cannot be read (false).
    var onLoad: (Bool) -> Void = { _ in }
    /// Without the space around the picture, for full screen.
    var isBare = false { didSet { needsLayout = true; needsDisplay = true } }

    private let scroll = CanvasScrollView()
    private let page = NSView()
    private var picture: Picture?
    private var path: String?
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
        page.wantsLayer = true
        page.layerContentsRedrawPolicy = .never
        page.layer?.contentsGravity = .resize
        page.layer?.minificationFilter = .trilinear

        scroll.contentView = CenteringClipView()
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.isHidden = true
        scroll.onStep = { [weak self] in self?.onStep($0) }
        scroll.onDoubleClick = { [weak self] in self?.toggleFit(at: $0) }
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

    func show(_ path: String?) {
        generation += 1
        isLoadingDetail = false
        self.path = path
        guard let path else { return clear() }
        let pixels = screenPixels
        if let ready = ImageLoader.cached(path, maxPixel: pixels) { return present(ready) }
        // The old picture stays until the new one is ready, so nothing flashes.
        let mine = generation
        Task {
            let picture = await Task.detached(priority: .userInitiated) { ImageLoader.picture(path, maxPixel: pixels) }.value
            guard mine == self.generation else { return }
            if let picture { self.present(picture) } else { self.clear(); self.onLoad(false) }
        }
    }

    private func clear() {
        picture = nil
        page.layer?.contents = nil
        scroll.isHidden = true
        needsDisplay = true
    }

    private func present(_ picture: Picture) {
        self.picture = picture
        fits = true
        setContents(picture.image)
        scroll.isHidden = false
        page.frame = CGRect(origin: .zero, size: picture.size)
        applyFit()
        onLoad(true)
        if picture.isAnimated { animate() }
    }

    private func setContents(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.layer?.contents = image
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
        let scale = min(width / picture.size.width, height / picture.size.height)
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
        needsDisplay = true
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

    /// The background, and a sheet behind the picture for its transparent parts.
    override func draw(_ dirtyRect: NSRect) {
        (isBare ? NSColor.black : Theme.canvas).setFill()
        bounds.fill()
        if !isBare {
            Theme.canvasDot.setFill()
            for x in stride(from: 9.5, to: bounds.width, by: 19) {
                for y in stride(from: 9.5, to: bounds.height, by: 19) {
                    NSBezierPath(ovalIn: CGRect(x: x - 0.8, y: bounds.height - y - 0.8, width: 1.6, height: 1.6)).fill()
                }
            }
        }
        guard let picture else { return }
        let sheet = convert(page.bounds, from: page).intersection(bounds)
        guard !sheet.isEmpty else { return }
        if !isBare {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(hex: 0x1a2942).withAlphaComponent(effectiveAppearance.isDark ? 0.8 : 0.22)
            shadow.shadowBlurRadius = 14
            shadow.shadowOffset = NSSize(width: 0, height: -4)
            shadow.set()
            Theme.checkLight.setFill()
            sheet.insetBy(dx: 1, dy: 1).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        guard picture.hasAlpha else { return }
        Theme.checkLight.setFill()
        sheet.fill()
        Theme.checkDark.setFill()
        let side: CGFloat = 9
        for row in 0...Int(sheet.height / side) {
            for column in 0...Int(sheet.width / side) where (row + column).isMultiple(of: 2) {
                CGRect(x: sheet.minX + CGFloat(column) * side, y: sheet.maxY - CGFloat(row + 1) * side, width: side, height: side)
                    .intersection(sheet).fill()
            }
        }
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
