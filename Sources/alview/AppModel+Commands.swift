import AppKit

/// The commands of the menus and the keys. Each acts on all the pictures it is given:
/// the selection in the grid, or one picture.
extension AppModel {
    // MARK: Stars and labels

    /// S: stars them all, or takes the star from all if each has one.
    func toggleStar() { toggleStar(subjects) }

    func toggleStar(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let star = !paths.allSatisfy { library.isStarred($0) }
        for path in paths where library.isStarred(path) != star { library.toggleStar(path) }
    }

    /// 1 to 9: the label of that place, like the star.
    func toggleLabel(at index: Int) {
        guard library.labels.indices.contains(index) else { return }
        toggleLabel(library.labels[index].id, for: subjects)
    }

    func toggleLabel(_ label: String, for paths: [String]) {
        guard !paths.isEmpty else { return }
        let give = !paths.allSatisfy { library.has(label, $0) }
        for path in paths where library.has(label, path) != give { library.toggle(label, path) }
    }

    func deleteLabel(_ label: ImageLabel) {
        let count = library.count(label.id)
        guard count == 0 || dialogs.confirmDeletingLabel(label.name, count) else { return }
        if labelFilter == label.id { labelFilter = nil }
        library.deleteLabel(label.id)
    }

    func addNewLabel(to path: String) {
        if isBrowsing || path != current { select(path) }
        isLabelPickerOpen = true
        isNamingLabel = true
    }

    // MARK: Turning

    /// Clockwise (1) or anticlockwise (-1). The files stay as they are: alview remembers
    /// the turn, like a star.
    func rotate(_ paths: [String], by turns: Int) {
        for path in paths { library.rotate(path, by: turns) }
        if let current, paths.contains(current) { canvas.show(current, turns: library.rotation(of: current)) }
    }

    // MARK: Files

    func copy(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        let count = paths.count
        say(count == 1 ? String(localized: "Picture copied") : String(localized: "\(count) pictures copied"))
    }

    func copyPath(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
        say(paths.count == 1 ? String(localized: "Path copied") : String(localized: "Paths copied"))
    }

    func askForName(_ path: String) {
        let name = path.fileName as NSString
        if let new = dialogs.askForName(name.deletingPathExtension, name.pathExtension) { rename(path, to: new) }
    }

    func rename(_ path: String, to name: String) {
        do {
            let new = try ImageFiles.rename(path, to: name)
            guard new != path else { return }
            library.rename(path, to: new)
            renamed(path, to: new)
            let old = (path.fileName as NSString).deletingPathExtension
            undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { model.rename(new, to: old) } }
            undo.setActionName(String(localized: "Rename"))
        } catch ImageFiles.RenameError.invalidName {
            say(String(localized: "This name cannot be used."))
        } catch ImageFiles.RenameError.nameTaken {
            say(String(localized: "There is already a file with this name."))
        } catch {
            say(error.localizedDescription)
        }
    }

    /// A picture in the Trash, with what is needed to put it back.
    struct Trashed: Sendable {
        let place: URL
        let path: String
        let entry: Library.Entry?
    }

    /// Moves on to the next picture. ⌘Z puts the files back with their stars, labels and turns.
    func trash(_ paths: [String]) {
        var moved: [(path: String, place: URL?)] = []
        for path in paths {
            var place: NSURL?
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &place)
                moved.append((path, place as URL?))
            } catch {
                say(error.localizedDescription)
            }
        }
        guard !moved.isEmpty else { return }
        let entries = removed(moved.map(\.path))
        let trashed = zip(moved, entries).compactMap { file, entry in
            file.place.map { Trashed(place: $0, path: file.path, entry: entry) }
        }
        let count = moved.count
        guard !trashed.isEmpty else {
            return say(count == 1 ? String(localized: "Moved to Trash") : String(localized: "\(count) pictures moved to Trash"))
        }
        undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { model.putBack(trashed) } }
        undo.setActionName(String(localized: "Move to Trash"))
        say(count == 1 ? String(localized: "Moved to Trash. Press ⌘Z to undo")
                       : String(localized: "\(count) pictures moved to Trash. Press ⌘Z to undo"))
    }

    private func putBack(_ trashed: [Trashed]) {
        var back: [String] = []
        for file in trashed {
            do {
                try FileManager.default.moveItem(at: file.place, to: URL(fileURLWithPath: file.path))
            } catch {
                say(error.localizedDescription)
                continue
            }
            if let entry = file.entry { library.restore(entry, at: file.path) }
            back.append(file.path)
        }
        if !back.isEmpty { restored(back) }
    }

    func reveal(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
    }
}
