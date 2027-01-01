import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel
    @State private var isOverPicture = false
    @State private var isDropping = false

    var body: some View {
        VStack(spacing: 0) {
            if !model.isFullScreen { TopBar(model: model) }
            HStack(spacing: 0) {
                if model.showsSidebar && !model.isFullScreen { Sidebar(model: model) }
                viewer
                if model.showsInfoSidebar && !model.isFullScreen { InfoSidebar(model: model) }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if let path = model.infoPath {
                InfoPanel(path: path, turns: model.library.rotation(of: path), pin: { model.pinInfo() }, close: { model.closeInfo() })
            }
        }
        .onChange(of: model.library.entries.count, initial: true) { model.refreshMarked() }
        .sheet(isPresented: $model.isAboutOpen) { AboutView { model.isAboutOpen = false } }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls)
            return true
        } isTargeted: { isDropping = $0 }
    }

    private var viewer: some View {
        ZStack {
            Canvas(view: model.canvas)
            if model.current == nil { welcome }
            if model.isUnreadable, let current = model.current {
                if model.isPictureBlocked { PermissionNotice() } else { unreadable(current) }
            }
            if model.current != nil && !model.isFullScreen {
                HStack {
                    side("chevron.left", -1)
                    Spacer()
                    side("chevron.right", 1)
                }
                .padding(.horizontal, 14)
                .opacity(isOverPicture ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: isOverPicture)
            }
            if model.isBrowsing { BrowseView(model: model) }
            if isDropping {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [9, 6]))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color(nsColor: Theme.dynamic(0x263450, 0x35435c)), in: .rect(cornerRadius: 9))
                    .padding(.bottom, 20)
            }
        }
        .onHover { isOverPicture = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func side(_ symbol: String, _ step: Int) -> some View {
        if model.canStep(step) {
            Button { model.step(step) } label: {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text2)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface.opacity(0.92), in: .circle)
                    .overlay { Circle().stroke(Theme.border) }
                    .shadow(color: Theme.shadow, radius: 5, y: 2)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(step < 0 ? String(localized: "Previous") : String(localized: "Next"))
        }
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.faint)
            Text(String(localized: "Open a picture")).font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.text)
            Text(String(localized: "You can also drop a file or a folder here."))
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
            Button { model.chooseFile() } label: {
                Text(String(localized: "Choose picture"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Theme.accent, in: .rect(cornerRadius: 9))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private func unreadable(_ path: String) -> some View {
        let exists = FileManager.default.fileExists(atPath: path)
        return VStack(spacing: 10) {
            Image(systemName: "photo.badge.exclamationmark").font(.system(size: 38, weight: .light)).foregroundStyle(Theme.faint)
            Text(exists ? String(localized: "This picture cannot be opened") : String(localized: "The file is no longer here"))
                .font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
            Text(path).font(.system(size: 12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).textSelection(.enabled)
        }
        .padding(40)
    }
}

private struct Canvas: NSViewRepresentable {
    let view: CanvasView
    func makeNSView(context: Context) -> CanvasView { view }
    func updateNSView(_ view: CanvasView, context: Context) {}
}
