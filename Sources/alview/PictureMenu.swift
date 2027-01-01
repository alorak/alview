import AppKit
import SwiftUI

/// The right-click menu of a picture, in the sidebar and on the canvas alike.
/// It is filled when it opens, so stars and labels are always up to date.
@MainActor
final class PictureMenu: NSMenu, NSMenuDelegate {
    private let model: AppModel
    private let paths: () -> [String]

    init(model: AppModel, paths: @escaping () -> [String]) {
        self.model = model
        self.paths = paths
        super.init(title: "")
        delegate = self
        autoenablesItems = false
    }

    required init(coder: NSCoder) { fatalError() }

    /// With several pictures, each command acts on all of them; Rename and Get Info are for one.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let paths = paths()
        guard let first = paths.first else { return removeAllItems() }
        let model = model, library = model.library, isOne = paths.count == 1
        let isStarred = paths.allSatisfy { library.isStarred($0) }
        let star = Item(isStarred ? String(localized: "menu.starred", defaultValue: "Starred") : String(localized: "Star"), key: "s") {
            model.toggleStar(paths)
        }
        star.state = isStarred ? .on : .off

        let labels = NSMenuItem(title: String(localized: "Add Label"), action: nil, keyEquivalent: "")
        let list = NSMenu()
        list.items = library.labels.enumerated().map { index, label in
            let item = Item(label.name, key: index < 9 ? "\(index + 1)" : "") { model.toggleLabel(label.id, for: paths) }
            let count = paths.count { library.has(label.id, $0) }
            item.state = count == paths.count ? .on : count > 0 ? .mixed : .off
            item.image = Self.dot(label.color)
            return item
        }
        if !model.isFullScreen, isOne {
            if !list.items.isEmpty { list.addItem(.separator()) }
            list.addItem(Item(String(localized: "New Label…")) { model.addNewLabel(to: first) })
        }
        labels.submenu = list
        labels.isEnabled = !list.items.isEmpty

        let rename = Item(String(localized: "Rename…"), key: "r") { model.askForName(first) }
        rename.isEnabled = isOne
        let info = Item(String(localized: "Get Info"), key: "i", .command) { model.showInfo(first) }
        info.isEnabled = isOne
        var items: [NSMenuItem] = []
        if !isOne {
            let count = paths.count
            let title = NSMenuItem(title: String(localized: "\(count) pictures"), action: nil, keyEquivalent: "")
            title.isEnabled = false
            items += [title, .separator()]
        }
        items += [
            rename,
            .separator(),
            Item(String(localized: "Move to Trash"), key: "\u{7f}", .command) { model.trash(paths) },
            .separator(),
            Item(String(localized: "Copy"), key: "c", .command) { model.copy(paths) },
            Item(String(localized: "Copy Path")) { model.copyPath(paths) },
            .separator(),
            star,
            labels,
            .separator(),
            Item(String(localized: "Rotate Right"), key: "r", .command) { model.rotate(paths, by: 1) },
            Item(String(localized: "Rotate Left"), key: "R", .command) { model.rotate(paths, by: -1) },
            .separator(),
            info,
            Item(String(localized: "Show in Finder"), key: "r", [.command, .option]) { model.reveal(paths) },
        ]
        self.items = items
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
        area.menu = PictureMenu(model: model) { model.menuTargets(for: path) }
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
