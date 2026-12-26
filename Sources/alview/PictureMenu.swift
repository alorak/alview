import AppKit
import SwiftUI

/// The right-click menu of a picture, in the sidebar and on the canvas alike.
/// It is filled when it opens, so stars and labels are always up to date.
@MainActor
final class PictureMenu: NSMenu, NSMenuDelegate {
    private let model: AppModel
    private let path: () -> String?

    init(model: AppModel, path: @escaping () -> String?) {
        self.model = model
        self.path = path
        super.init(title: "")
        delegate = self
        autoenablesItems = false
    }

    required init(coder: NSCoder) { fatalError() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let path = path() else { return removeAllItems() }
        let model = model, library = model.library
        let isStarred = library.isStarred(path)
        let star = Item(isStarred ? String(localized: "menu.starred", defaultValue: "Starred") : String(localized: "Star"), key: "s") { library.toggleStar(path) }
        star.state = isStarred ? .on : .off

        let labels = NSMenuItem(title: String(localized: "Add Label"), action: nil, keyEquivalent: "")
        let list = NSMenu()
        list.items = library.labels.enumerated().map { index, label in
            let item = Item(label.name, key: index < 9 ? "\(index + 1)" : "") { library.toggle(label.id, path) }
            item.state = library.has(label.id, path) ? .on : .off
            item.image = Self.dot(label.color)
            return item
        }
        if !model.isFullScreen {
            if !list.items.isEmpty { list.addItem(.separator()) }
            list.addItem(Item(String(localized: "New Label…")) { model.addNewLabel(to: path) })
        }
        labels.submenu = list
        labels.isEnabled = !list.items.isEmpty

        items = [
            Item(String(localized: "Rename…"), key: "r") { model.askForName(path) },
            .separator(),
            Item(String(localized: "Move to Trash"), key: "\u{8}", .command) { model.trash(path) },
            .separator(),
            Item(String(localized: "Copy"), key: "c", .command) { model.copy(path) },
            Item(String(localized: "Copy Path")) { model.copyPath(path) },
            .separator(),
            star,
            labels,
            .separator(),
            Item(String(localized: "Rotate Right"), key: "r", .command) { model.rotate(path, by: 1) },
            Item(String(localized: "Rotate Left"), key: "r", [.command, .shift]) { model.rotate(path, by: -1) },
            .separator(),
            Item(String(localized: "Get Info"), key: "i", .command) { model.showInfo(path) },
            Item(String(localized: "Show in Finder"), key: "r", [.command, .option]) { model.reveal(path) },
        ]
    }

    private static func dot(_ color: LabelColor) -> NSImage {
        NSImage(size: NSSize(width: 11, height: 11), flipped: false) { rect in
            NSColor(hex: color.hex).setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
    }

    private final class Item: NSMenuItem {
        private let run: () -> Void

        init(_ title: String, key: String = "", _ modifiers: NSEvent.ModifierFlags = [], run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(choose), keyEquivalent: key)
            keyEquivalentModifierMask = modifiers
            target = self
        }

        required init(coder: NSCoder) { fatalError() }

        @objc private func choose() { run() }
    }
}

/// Lies over a SwiftUI view and takes only the clicks that open a menu.
struct RightClickArea: NSViewRepresentable {
    let model: AppModel
    let path: String

    func makeNSView(context: Context) -> Area { Area() }

    func updateNSView(_ area: Area, context: Context) {
        let path = path
        area.menu = PictureMenu(model: model) { path }
    }

    final class Area: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let opensMenu = event.type == .rightMouseDown
                || event.type == .leftMouseDown && event.modifierFlags.contains(.control)
            return opensMenu ? super.hitTest(point) : nil
        }
    }
}
