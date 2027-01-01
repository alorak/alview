import SwiftUI

struct TopBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            brand
            if model.isBrowsing {
                if !isFolderInSidebar { chip }
                if !model.isListBlocked {
                    Text(Self.pictures(model.items.count, selected: model.selection.count))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text2)
                }
            } else if let current = model.current {
                if !isFolderInSidebar { chip }
                Text(current.fileName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(current)
                LabelNames(labels: model.library.labels(of: current))
            }
            Spacer(minLength: 5)
            if model.isBrowsing { if !model.isListBlocked { sortMenu } } else if let current = model.current { tools(current) }
            IconButton(symbol: "sidebar.left", isOn: model.showsSidebar, isBoxed: true,
                       help: String(localized: "Sidebar (B)")) { model.showsSidebar.toggle() }
        }
        .padding(.leading, 94)
        .padding(.trailing, 14)
        .frame(height: 52)
        .background(Theme.surface, ignoresSafeAreaEdges: [])
        .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }

    private static func pictures(_ count: Int, selected: Int) -> String {
        let all = count == 1 ? String(localized: "1 picture") : String(localized: "\(count) pictures")
        guard selected > 0 else { return all }
        let count = selected
        return all + " · " + String(localized: "\(count) selected")
    }

    /// The sidebar names the open folder itself.
    private var isFolderInSidebar: Bool { model.tab == .folder && model.showsSidebar }

    private var brand: some View {
        (Text("al").foregroundStyle(Theme.text)
            + Text("view").foregroundStyle(Color(nsColor: Theme.dynamic(0x2a8f7c, 0x6fcdb9)))
            + Text(".").foregroundStyle(Theme.accentText))
            .font(.system(size: 22, weight: .heavy))
            .tracking(-1.3)
            .fixedSize()
    }

    /// The open list. From a picture it leads back to all pictures of the list.
    private var chip: some View {
        Button { model.browse() } label: {
            HStack(spacing: 6) {
                switch model.tab {
                case .folder:
                    Text((model.folder ?? "").fileName)
                case .star:
                    Image(systemName: "star.fill").font(.system(size: 10))
                    Text(String(localized: "Starred"))
                case .label:
                    if let label = model.library.labels.first(where: { $0.id == model.labelFilter }) {
                        Circle().fill(label.tint).frame(width: 9, height: 9)
                        Text(label.name)
                    } else {
                        Image(systemName: "tag").font(.system(size: 10, weight: .bold))
                        Text(String(localized: "Labels"))
                    }
                }
                if !model.isBrowsing { Image(systemName: "square.grid.2x2").font(.system(size: 10, weight: .semibold)).opacity(0.7) }
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Theme.accentText)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Theme.accentSoft, in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(Theme.border) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 200, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .allowsHitTesting(!model.isBrowsing)
        .help(model.isBrowsing ? "" : String(localized: "Show all pictures (Esc)"))
    }

    private var sortMenu: some View {
        let sort = model.sort, directions = sort.key.directions
        return Menu {
            Picker(String(localized: "Sort by"), selection: Binding { sort.key } set: { model.sort = ListSort($0) }) {
                ForEach(model.sortKeys, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.inline)
            Picker(String(localized: "Order"), selection: Binding { sort.ascending } set: { model.sort = ListSort(sort.key, ascending: $0) }) {
                Text(directions.0).tag(true)
                Text(directions.1).tag(false)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: sort.ascending ? "arrow.up" : "arrow.down").font(.system(size: 11, weight: .semibold))
                Text(sort.key.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.7)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(BarButtonStyle(isOn: false, isBoxed: true, width: 122))
        .fixedSize()
        .help(String(localized: "Sort: \(sort.key.title), \(sort.ascending ? directions.0 : directions.1)"))
    }

    @ViewBuilder private func tools(_ current: String) -> some View {
        let items = model.items
        let isStarred = model.library.isStarred(current)
        HStack(spacing: 4) {
            IconButton(symbol: "chevron.left", help: String(localized: "Previous (←)")) { model.step(-1) }
                .disabled(!model.canStep(-1))
            HStack(spacing: 4) {
                Text(items.firstIndex(of: current).map { "\($0 + 1)" } ?? "–").fontWeight(.bold)
                Text("/").foregroundStyle(Theme.faint)
                Text("\(items.count)").foregroundStyle(Theme.faint)
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(Theme.text)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Theme.surface2, in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(Theme.border) }
            IconButton(symbol: "chevron.right", help: String(localized: "Next (→)")) { model.step(1) }
                .disabled(!model.canStep(1))
        }
        Theme.border.frame(width: 1, height: 26)
        HStack(spacing: 6) {
            IconButton(symbol: isStarred ? "star.fill" : "star", tint: isStarred ? Theme.star : nil, isBoxed: true,
                       help: isStarred ? String(localized: "Remove star (S)") : String(localized: "Star (S)")) { model.toggleStar() }
            IconButton(symbol: "tag", isOn: model.isLabelPickerOpen, isBoxed: true, help: String(localized: "Labels (L)")) {
                model.isLabelPickerOpen.toggle()
            }
            .popover(isPresented: $model.isLabelPickerOpen, arrowEdge: .bottom) { LabelPicker(model: model) }
            Button { model.canvas.toggleFit() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .medium))
                    Text("%\(model.zoomPercent)".percentFirst).font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
                .frame(width: 74)
            }
            .buttonStyle(BarButtonStyle(isOn: !model.fits, isBoxed: true, width: 74))
            .help(model.fits ? String(localized: "Actual size (⌘1)") : String(localized: "Fit to window (⌘0)"))
        }
    }
}

/// The labels of the open picture, with their names: colours alone are hard to tell apart.
private struct LabelNames: View {
    let labels: [ImageLabel]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(labels.prefix(3)) { label in
                HStack(spacing: 4) {
                    Circle().fill(label.tint).frame(width: 8, height: 8)
                    Text(label.name).lineLimit(1)
                }
            }
            if labels.count > 3 { Text(verbatim: "+\(labels.count - 3)") }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Theme.muted)
        .help(labels.map(\.name).joined(separator: ", "))
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    /// "%80" in Turkish, "80%" in English.
    var percentFirst: String { isTurkish ? self : String(dropFirst()) + "%" }
}

struct IconButton: View {
    var symbol: String
    var isOn = false
    var tint: Color?
    var isBoxed = false
    var help: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            if let tint {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(tint)
            } else {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
            }
        }
            .buttonStyle(BarButtonStyle(isOn: isOn, isBoxed: isBoxed, width: 34))
            .help(help)
            .accessibilityLabel(help)
    }
}

struct BarButtonStyle: ButtonStyle {
    var isOn: Bool
    var isBoxed: Bool
    var width: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Surface(style: self, configuration: configuration)
    }

    private struct Surface: View {
        let style: BarButtonStyle
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let isLit = style.isOn || (isHovered && isEnabled)
            configuration.label
                .foregroundStyle(isLit ? Theme.accentText : Theme.text2)
                .frame(width: style.width, height: 34)
                .background(isLit ? Theme.accentSoft : style.isBoxed ? Theme.surface2 : .clear, in: .rect(cornerRadius: 8))
                .overlay {
                    if style.isBoxed { RoundedRectangle(cornerRadius: 8).stroke(style.isOn ? Theme.accentBorder : Theme.border) }
                }
                .contentShape(.rect)
                .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
                .onHover { isHovered = $0 }
        }
    }
}
