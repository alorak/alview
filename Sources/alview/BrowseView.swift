import SwiftUI

/// The pictures of a label, of the stars or of a folder side by side.
/// A click opens one; the arrow keys then stay in the same list.
struct BrowseView: View {
    let model: AppModel
    private static let gap: CGFloat = 12, margin: CGFloat = 24

    /// ⌘+ and ⌘- change the width; the height keeps the same proportion.
    private var cell: CGSize { CGSize(width: model.gridWidth, height: (model.gridWidth * 0.905).rounded()) }

    var body: some View {
        let items = model.items
        GeometryReader { space in
            let columns = max(1, Int((space.size.width - 2 * Self.margin + Self.gap) / (cell.width + Self.gap)))
            Group {
                if items.isEmpty {
                    if model.isListBlocked { PermissionNotice() } else { empty }
                } else { grid(items, columns) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: columns, initial: true) { model.browseColumns = columns }
        }
        .background(Color(nsColor: Theme.canvas), ignoresSafeAreaEdges: [])
        .clipped()
        .contentShape(.rect)
    }

    private func grid(_ items: [String], _ columns: Int) -> some View {
        ScrollViewReader { reader in
            PictureScroll {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) {
                    ForEach(items, id: \.self) { path in
                        Thumbnail(model: model, path: path, isCurrent: path == model.browsed, cell: cell).id(path)
                    }
                }
                .padding(Self.margin)
            }
            .onChange(of: model.browsed, initial: true) { _, browsed in
                if let browsed { reader.scrollTo(browsed) }
            }
        }
        .id("\(model.tab.rawValue)\(model.labelFilter ?? "")\(model.sort.stored)")
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 38, weight: .light)).foregroundStyle(Theme.faint)
            Text(String(localized: "No pictures here yet")).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
            if model.tab == .label {
                Text(String(localized: "Press L while a picture is open, or right-click one, to label it."))
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
        }
        .padding(40)
    }
}
