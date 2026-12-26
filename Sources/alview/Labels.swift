import SwiftUI

extension LabelColor {
    var tint: Color { Color(nsColor: NSColor(hex: hex)) }
}

extension ImageLabel {
    var tint: Color { color.tint }
}

/// The labels of the current picture; opens from the toolbar.
struct LabelPicker: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.library.labels.isEmpty || model.isNamingLabel {
                LabelEditor(label: nil) { name, color in
                    let label = model.library.addLabel(name: name, color: color)
                    if let current = model.current { model.library.toggle(label.id, current) }
                    model.isNamingLabel = false
                } cancel: {
                    if model.library.labels.isEmpty { model.isLabelPickerOpen = false }
                    model.isNamingLabel = false
                }
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(model.library.labels.enumerated()), id: \.element.id) { index, label in
                            row(index, label)
                        }
                    }
                }
                .frame(height: min(CGFloat(model.library.labels.count) * 32 - 2, 320))
                Divider().padding(.vertical, 4)
                Button { model.isNamingLabel = true } label: {
                    Label(String(localized: "New label"), systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                }
                .buttonStyle(RowButtonStyle(isOn: false))
            }
        }
        .padding(8)
        .frame(width: 236)
        .onChange(of: model.current) { if model.current == nil { model.isLabelPickerOpen = false } }
    }

    private func row(_ index: Int, _ label: ImageLabel) -> some View {
        let isOn = model.current.map { model.library.has(label.id, $0) } ?? false
        return Button { if let current = model.current { model.library.toggle(label.id, current) } } label: {
            HStack(spacing: 8) {
                Circle().fill(label.tint).frame(width: 11, height: 11)
                Text(label.name).lineLimit(1)
                Spacer(minLength: 4)
                if isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                if index < 9 { Text("\(index + 1)").foregroundStyle(Theme.faint).font(.system(size: 11).monospacedDigit()) }
            }
            .font(.system(size: 12, weight: isOn ? .semibold : .medium))
            .foregroundStyle(isOn ? Theme.accentText : Theme.text)
        }
        .buttonStyle(RowButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Name and colour of a new or an existing label.
struct LabelEditor: View {
    let label: ImageLabel?
    let save: (String, LabelColor) -> Void
    let cancel: () -> Void
    @State private var name: String
    @State private var color: LabelColor
    @FocusState private var isNameFocused: Bool

    init(label: ImageLabel?, save: @escaping (String, LabelColor) -> Void, cancel: @escaping () -> Void) {
        self.label = label
        self.save = save
        self.cancel = cancel
        _name = State(initialValue: label?.name ?? "")
        _color = State(initialValue: label?.color ?? .red)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(label == nil ? String(localized: "New label") : String(localized: "Edit label"))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.text)
            TextField(color.title, text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
                .onSubmit { save(name, color) }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 5), spacing: 9) {
                ForEach(LabelColor.allCases, id: \.self) { choice in
                    Button { color = choice } label: {
                        Circle().fill(choice.tint).frame(width: 22, height: 22)
                            .padding(3)
                            .overlay { if choice == color { Circle().stroke(choice.tint, lineWidth: 2) } }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .help(choice.title)
                    .accessibilityLabel(choice.title)
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel"), action: cancel).keyboardShortcut(.cancelAction)
                Button(label == nil ? String(localized: "Add") : String(localized: "Save")) { save(name, color) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(8)
        .frame(width: 220)
        .onAppear { isNameFocused = true }
    }
}

struct RowButtonStyle: ButtonStyle {
    var isOn: Bool

    func makeBody(configuration: Configuration) -> some View { Surface(isOn: isOn, configuration: configuration) }

    private struct Surface: View {
        let isOn: Bool
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(isOn ? Theme.accentSoft : isHovered ? Theme.surface3 : .clear, in: .rect(cornerRadius: 7))
                .contentShape(.rect)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { isHovered = $0 }
        }
    }
}
