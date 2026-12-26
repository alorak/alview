import SwiftUI

struct Sidebar: View {
    @Bindable var model: AppModel
    @State private var isAdding = false
    @State private var edited: ImageLabel?

    var body: some View {
        let items = model.items
        VStack(spacing: 0) {
            tabs
            if model.tab == .folder { folder }
            if model.tab == .label { labels }
            // An open label shows its pictures on the right; here they would only repeat.
            if !(model.tab == .label && model.isBrowsing) {
                if items.isEmpty { if !model.isListBlocked { empty } } else { thumbnails(items) }
            }
            Spacer(minLength: 0)
        }
        .frame(width: 208)
        .background(Theme.surface, ignoresSafeAreaEdges: [])
        .overlay(alignment: .trailing) { Theme.border.frame(width: 1) }
    }

    // MARK: Tabs

    private var tabs: some View {
        HStack(spacing: 3) {
            tab(.folder, "folder", model.folderItems.count, String(localized: "Folder"))
            tab(.star, "star", model.starredCount, String(localized: "Starred"))
            tab(.label, "tag", model.labelledCount(nil), String(localized: "Labels"))
        }
        .padding(3)
        .background(Theme.surface3, in: .rect(cornerRadius: 9))
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func tab(_ tab: AppModel.Tab, _ symbol: String, _ count: Int, _ title: String) -> some View {
        let isOn = model.tab == tab
        return Button { model.openTab(tab) } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 5)
                    .frame(minWidth: 19, minHeight: 15)
                    .background(isOn ? Theme.accentSoft : Theme.count, in: .capsule)
            }
            .foregroundStyle(isOn ? Theme.accentText : Theme.muted)
            .fixedSize()
            .padding(.horizontal, 7)
            .frame(height: 34)
            .background {
                if isOn { RoundedRectangle(cornerRadius: 7).fill(Theme.surface).shadow(color: Theme.shadow, radius: 2, y: 1) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Folder

    /// The open folder, which leads to all its pictures, and a button for another one.
    private var folder: some View {
        HStack(spacing: 6) {
            if let folder = model.folder {
                Button { model.browse() } label: {
                    HStack(spacing: 6) {
                        Text(folder.fileName).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if !model.isBrowsing { Image(systemName: "square.grid.2x2").font(.system(size: 10, weight: .semibold)).opacity(0.7) }
                    }
                }
                .buttonStyle(FolderButtonStyle(isOn: true))
                .allowsHitTesting(!model.isBrowsing)
                .help(folder)
                Button { model.chooseFolder() } label: {
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 12)
                }
                .buttonStyle(FolderButtonStyle(isOn: false))
                .help(String(localized: "Choose another folder…"))
                .accessibilityLabel(String(localized: "Choose another folder"))
            } else {
                Button { model.chooseFolder() } label: {
                    Label(String(localized: "Choose a folder…"), systemImage: "folder").frame(maxWidth: .infinity)
                }
                .buttonStyle(FolderButtonStyle(isOn: false))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: Labels

    private var labels: some View {
        VStack(spacing: 2) {
            if !model.library.labels.isEmpty {
                ScrollView {
                    VStack(spacing: 2) {
                        row(nil, String(localized: "All"), model.labelledCount(nil))
                        ForEach(model.library.labels) { label in
                            row(label, label.name, model.labelledCount(label.id))
                                .contextMenu {
                                    Button(String(localized: "Edit…")) { edited = label }
                                    Button(String(localized: "Delete"), role: .destructive) { model.deleteLabel(label) }
                                }
                                .popover(isPresented: Binding { edited?.id == label.id } set: { if !$0 { edited = nil } },
                                         arrowEdge: .trailing) {
                                    LabelEditor(label: label) {
                                        model.library.updateLabel(label.id, name: $0, color: $1)
                                        edited = nil
                                    } cancel: { edited = nil }
                                }
                        }
                    }
                }
                .frame(height: min(CGFloat(model.library.labels.count + 1) * 32 - 2, 222))
            }
            Button { isAdding = true } label: {
                Label(String(localized: "New label"), systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
            }
            .buttonStyle(RowButtonStyle(isOn: false))
            .popover(isPresented: $isAdding, arrowEdge: .trailing) {
                LabelEditor(label: nil) {
                    model.library.addLabel(name: $0, color: $1)
                    isAdding = false
                } cancel: { isAdding = false }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }

    private func row(_ label: ImageLabel?, _ name: String, _ count: Int) -> some View {
        let isOn = model.labelFilter == label?.id
        return Button { model.openLabel(label?.id) } label: {
            HStack(spacing: 8) {
                if let label {
                    Circle().fill(label.tint).frame(width: 11, height: 11)
                } else {
                    Image(systemName: "square.grid.2x2").font(.system(size: 11, weight: .medium)).frame(width: 11)
                }
                Text(name).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.faint)
            }
            .font(.system(size: 12, weight: isOn ? .semibold : .medium))
            .foregroundStyle(isOn ? Theme.accentText : Theme.text)
        }
        .buttonStyle(RowButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Thumbnails

    private func thumbnails(_ items: [String]) -> some View {
        ScrollViewReader { reader in
            PictureScroll {
                if model.tab == .folder && model.isFolderBlocked {
                    PermissionNotice(isCompact: true)
                        .frame(maxWidth: .infinity)
                        .background(Theme.surface2, in: .rect(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).stroke(Theme.border) }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }
                LazyVStack(spacing: 8) {
                    ForEach(items, id: \.self) { path in
                        Thumbnail(model: model, path: path, isCurrent: path == model.subject).id(path)
                    }
                }
                .padding(.vertical, 8)
            }
            .onChange(of: model.current, initial: true) { _, current in
                if let current { reader.scrollTo(current) }
            }
            .onChange(of: items.count) { if let current = model.current { reader.scrollTo(current) } }
        }
        .id("\(model.tab.rawValue)\(model.labelFilter ?? "")")
    }

    private var empty: some View {
        switch model.tab {
        case .folder: hint(String(localized: "Open a picture to see the others in its folder here."))
        case .star: hint(String(localized: "Pictures you star are collected here. Press S to star one."))
        case .label: hint(String(localized: "Pictures you label appear here, whichever folder they are in. Press L to label one."))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .lineSpacing(3)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 15)
            .background(Theme.surface2, in: .rect(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(Theme.border, style: StrokeStyle(dash: [4, 3])) }
            .padding(.horizontal, 16)
            .padding(.top, 12)
    }
}

private struct FolderButtonStyle: ButtonStyle {
    var isOn: Bool

    func makeBody(configuration: Configuration) -> some View { Surface(isOn: isOn, configuration: configuration) }

    private struct Surface: View {
        let isOn: Bool
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isOn || isHovered ? Theme.accentText : Theme.text2)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(isOn || isHovered ? Theme.accentSoft : Theme.surface2, in: .rect(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).stroke(Theme.border) }
                .contentShape(.rect)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { isHovered = $0 }
        }
    }
}

struct Thumbnail: View {
    let model: AppModel
    let path: String
    let isCurrent: Bool
    var cell = CGSize(width: 164, height: 142)
    @State private var image: CGImage?
    @State private var isMissing = false
    @State private var isHovered = false

    var body: some View {
        let labels = model.library.labels(of: path)
        let turns = model.library.rotation(of: path)
        Button { model.select(path) } label: {
            VStack(spacing: 6) {
                picture
                    .frame(width: cell.width - 20, height: cell.height - 38)
                HStack(spacing: 4) {
                    ForEach(labels.prefix(4)) { Circle().fill($0.tint).frame(width: 8, height: 8) }
                    Text(path.fileName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(isCurrent ? Theme.accentText : Theme.muted)
                .frame(maxWidth: cell.width - 16)
            }
            .padding(8)
            .frame(width: cell.width, height: cell.height)
            .background(isCurrent || isHovered ? Theme.accentSoft.opacity(isCurrent ? 1 : 0.55) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(([path] + labels.map(\.name)).joined(separator: "\n"))
        .accessibilityLabel(Self.description(of: path, isStarred: model.library.isStarred(path), labels: labels))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .overlay { RightClickArea(model: model, path: path) }
        .task(id: "\(turns)|\(path)") {
            guard let loaded = await ImageLoader.thumbnail(path, maxPixel: Int(cell.width - 20) * 2, turns: turns) else {
                if !Task.isCancelled { isMissing = true }
                return
            }
            image = loaded
        }
    }

    @ViewBuilder private var picture: some View {
        if let image {
            Image(decorative: image, scale: 2)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .background(Color(nsColor: Theme.checkDark))
                .clipShape(.rect(cornerRadius: 3))
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(isCurrent ? Color(nsColor: NSColor(hex: 0x4c72ef)) : Theme.border, lineWidth: isCurrent ? 2 : 1)
                }
                .overlay(alignment: .topTrailing) { if model.library.isStarred(path) { star } }
                .shadow(color: Theme.shadow, radius: 3, y: 2)
        } else {
            RoundedRectangle(cornerRadius: 3).fill(Theme.surface3)
                .overlay {
                    if isMissing { Image(systemName: "photo.badge.exclamationmark").font(.system(size: 22)).foregroundStyle(Theme.faint) }
                }
                .overlay(alignment: .topTrailing) { if model.library.isStarred(path) { star } }
        }
    }

    /// What VoiceOver says: the name, the star and the names of the labels.
    static func description(of path: String, isStarred: Bool, labels: [ImageLabel]) -> String {
        var parts = [path.fileName]
        if isStarred { parts.append(String(localized: "menu.starred", defaultValue: "Starred")) }
        if !labels.isEmpty {
            let names = labels.map(\.name).formatted(.list(type: .and))
            parts.append(String(localized: "Labels: \(names)"))
        }
        return parts.joined(separator: ", ")
    }

    private var star: some View {
        // The yellow of the star button in the top bar, with a dark star that stands out on it.
        Image(systemName: "star.fill")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color(nsColor: NSColor(hex: 0x3d2a00)))
            .frame(width: 19, height: 19)
            .background(Theme.star, in: .rect(cornerRadius: 6))
            .padding(4)
    }
}
