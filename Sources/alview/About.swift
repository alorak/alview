import SwiftUI

/// Help → About, laid out like the one in alpdf.
struct AboutView: View {
    let close: () -> Void

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "ABOUT")).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Theme.accentText)
                    Text("alview").font(.system(size: 23, weight: .bold)).tracking(-0.9).foregroundStyle(Theme.text)
                    Text("\(String(localized: "Version")) \(version)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        .textSelection(.enabled)
                }
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(BarButtonStyle(isOn: false, isBoxed: true, width: 34))
                    .keyboardShortcut(.cancelAction)
                    .focusEffectDisabled()
                    .help(String(localized: "Close"))
                    .accessibilityLabel(String(localized: "Close"))
            }
            .padding(.bottom, 14)

            paragraph(String(localized: "A fast, simple picture viewer that works entirely on your computer. Browse the pictures of a folder, star your favourites, and bring pictures of different folders together with coloured labels. Your files never leave your computer."))

            heading(String(localized: "Source code"))
            paragraph(String(localized: "alview is open source under the MIT License. The source code and a place to report problems or suggest ideas are on GitHub."))
            link("github.com/alorak/alview", "https://github.com/alorak/alview")

            heading(String(localized: "Website"))
            paragraph(String(localized: "alview is an ALORAK project. alorak.com is an open collection of games, tools, education and science projects."))
            // Without www the site has no valid certificate.
            link("alorak.com", "https://www.alorak.com")
        }
        .padding(26)
        .frame(width: 480)
        .background(Theme.surface)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text).padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).lineSpacing(4).foregroundStyle(Theme.text2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func link(_ label: String, _ address: String) -> some View {
        Link(destination: URL(string: address)!) {
            Text(label).font(.system(size: 13, weight: .semibold)).underline().foregroundStyle(Theme.accentText)
        }
        .pointerStyleLink()
        .help(address)
    }
}

private extension View {
    @ViewBuilder func pointerStyleLink() -> some View {
        if #available(macOS 15, *) { pointerStyle(.link) } else { self }
    }
}
