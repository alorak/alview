import AppKit

/// The questions alview asks in a window of macOS. The model only gets the answers,
/// and tests answer for the user.
@MainActor
struct Dialogs {
    /// The pictures or folder to open; empty if the user cancels.
    var chooseFile: () -> [URL]
    /// Another folder, starting next to the open one so that its neighbours are in view.
    var chooseFolder: (_ current: String?) -> URL?
    /// A new name for a picture, without its extension; nil if the user cancels.
    var askForName: (_ name: String, _ extension: String) -> String?
    /// Whether to delete a label that some pictures have.
    var confirmDeletingLabel: (_ name: String, _ count: Int) -> Bool

    static let system = Dialogs(
        chooseFile: {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.allowedContentTypes = [.image]
            panel.message = String(localized: "Choose a picture or a folder")
            return panel.runModal() == .OK ? panel.urls : []
        },
        chooseFolder: { current in
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.message = String(localized: "Choose the folder whose pictures you want to see")
            if let current { panel.directoryURL = URL(fileURLWithPath: current.folderPath) }
            return panel.runModal() == .OK ? panel.url : nil
        },
        askForName: { name, ext in
            let field = NSTextField(string: name)
            field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            let alert = NSAlert()
            alert.messageText = String(localized: "Rename the picture")
            alert.informativeText = String(localized: "The extension stays the same: .\(ext)")
            alert.accessoryView = field
            alert.addButton(withTitle: String(localized: "Rename"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            alert.window.initialFirstResponder = field
            return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
        },
        confirmDeletingLabel: { name, count in
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete the label “\(name)”?")
            alert.informativeText = String(localized: "It is removed from \(count) picture(s). The pictures are not deleted.")
            alert.addButton(withTitle: String(localized: "Delete Label")).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel"))
            return alert.runModal() == .alertFirstButtonReturn
        }
    )
}
