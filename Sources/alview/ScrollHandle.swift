import AppKit
import SwiftUI

/// A scroll view with our own bar for the pictures. The wide one of macOS pushes
/// them aside, and the thin one is gone before a mouse can reach it.
struct PictureScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var link = ScrollLink()

    var body: some View {
        ScrollView { content.background { ScrollFinder(link: link) } }
            .scrollIndicators(.never)
            // On top of the scroll view, not in it: SwiftUI keeps clicks from views added inside.
            .overlay(alignment: .trailing) { HandleView(link: link).frame(width: ScrollHandle.width) }
    }
}

/// Brings the scroll view that SwiftUI made and our bar together.
@MainActor private final class ScrollLink {
    weak var scroll: NSScrollView? { didSet { if let scroll { handle?.follow(scroll) } } }
    weak var handle: ScrollHandle? { didSet { if let scroll { handle?.follow(scroll) } } }
}

private struct ScrollFinder: NSViewRepresentable {
    let link: ScrollLink

    func makeNSView(context: Context) -> Finder { Finder(link) }
    func updateNSView(_ view: Finder, context: Context) {}

    final class Finder: NSView {
        private let link: ScrollLink

        init(_ link: ScrollLink) {
            self.link = link
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let scroll = enclosingScrollView, link.scroll !== scroll { link.scroll = scroll }
        }
    }
}

private struct HandleView: NSViewRepresentable {
    let link: ScrollLink

    func makeNSView(context: Context) -> ScrollHandle {
        let handle = ScrollHandle()
        link.handle = handle
        return handle
    }

    func updateNSView(_ view: ScrollHandle, context: Context) {}
}

/// Stays in view, and the whole strip takes the mouse, not just the thin knob.
final class ScrollHandle: NSView {
    static let width: CGFloat = 16
    private(set) weak var scroll: NSScrollView?
    /// Where the knob is held, from its top.
    private var grip: CGFloat?
    private var isHovered = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    /// Like the bars of macOS, it also works while another window is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init() {
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    func follow(_ scroll: NSScrollView) {
        let center = NotificationCenter.default
        center.removeObserver(self)
        self.scroll = scroll
        let clip = scroll.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        scroll.documentView?.postsFrameChangedNotifications = true
        center.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: scroll.documentView)
        needsDisplay = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func moved() { needsDisplay = true }

    /// How far the list can scroll.
    private var range: CGFloat {
        guard let scroll, let document = scroll.documentView else { return 0 }
        return max(0, document.frame.height - scroll.contentView.bounds.height)
    }

    /// Nil when everything is in view.
    var knob: NSRect? {
        guard let scroll, range > 1 else { return nil }
        let track = bounds.insetBy(dx: 0, dy: 4)
        let visible = scroll.contentView.bounds
        let height = min(track.height, max(36, track.height * visible.height / (visible.height + range)))
        let part = min(1, max(0, visible.minY / range))
        return NSRect(x: 0, y: track.minY + (track.height - height) * part, width: bounds.width, height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { knob == nil ? nil : super.hitTest(point) }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { knob != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .scrollBar }
    override func accessibilityOrientation() -> NSAccessibilityOrientation { .vertical }
    override func accessibilityLabel() -> String? { String(localized: "Scroll bar") }

    override func accessibilityValue() -> Any? {
        guard let scroll, range > 0 else { return NSNumber(value: 0) }
        return NSNumber(value: Double(min(1, max(0, scroll.contentView.bounds.minY / range))))
    }

    override func accessibilityPerformIncrement() -> Bool { page(1) }
    override func accessibilityPerformDecrement() -> Bool { page(-1) }

    /// One screen down (1) or up (-1).
    private func page(_ direction: CGFloat) -> Bool {
        guard let scroll, range > 0 else { return false }
        let clip = scroll.contentView
        let y = min(range, max(0, clip.bounds.minY + direction * clip.bounds.height * 0.9))
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
        needsDisplay = true
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let knob else { return }
        let isLit = isHovered || grip != nil
        let width: CGFloat = isLit ? 8 : 5
        let bar = NSRect(x: bounds.width - width - 3, y: knob.minY, width: width, height: knob.height)
        NSColor.labelColor.withAlphaComponent(grip != nil ? 0.55 : isLit ? 0.42 : 0.24).setFill()
        NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        guard let knob else { return }
        let y = convert(event.locationInWindow, from: nil).y
        // Next to the knob, it jumps to the mouse and can be dragged on from there.
        grip = knob.minY...knob.maxY ~= y ? y - knob.minY : knob.height / 2
        scroll(to: y)
    }

    override func mouseDragged(with event: NSEvent) { scroll(to: convert(event.locationInWindow, from: nil).y) }

    override func mouseUp(with event: NSEvent) {
        grip = nil
        needsDisplay = true
    }

    private func scroll(to y: CGFloat) {
        guard let scroll, let grip, let knob else { return }
        let track = bounds.insetBy(dx: 0, dy: 4), space = track.height - knob.height
        guard space > 0 else { return }
        let part = min(1, max(0, (y - grip - track.minY) / space))
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: part * range))
        scroll.reflectScrolledClipView(scroll.contentView)
        needsDisplay = true
    }
}
