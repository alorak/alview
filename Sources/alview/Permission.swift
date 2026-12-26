import AppKit
import SwiftUI

/// macOS asks by itself when alview first reads a protected folder, such as
/// Downloads. alview only speaks up where the answer was no.
enum Permission {
    /// Whether macOS privacy protection caused the error. Ordinary file
    /// permissions (EACCES) are not meant: System Settings cannot change those.
    static func isMissing(_ error: Error) -> Bool {
        var error: NSError? = error as NSError
        while let current = error {
            if current.domain == NSPOSIXErrorDomain { return current.code == Int(EPERM) }
            error = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    static func isMissing(for path: String) -> Bool {
        let file = open(path, O_RDONLY | O_NONBLOCK)
        guard file < 0 else { close(file); return false }
        return errno == EPERM
    }

    static let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")!
}

/// Says what is missing and leads to the right page of System Settings.
/// The folder is read again when the user comes back to alview.
struct PermissionNotice: View {
    /// For the narrow sidebar.
    var isCompact = false

    var body: some View {
        VStack(spacing: isCompact ? 9 : 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: isCompact ? 20 : 38, weight: .light)).foregroundStyle(Theme.faint)
            Text(L("Bu klasör için izin gerekiyor", "This folder needs permission"))
                .font(.system(size: isCompact ? 12 : 16, weight: .bold)).foregroundStyle(Theme.text)
            Text(L("macOS, alview'un buradaki görselleri görmesine izin vermiyor. Sistem Ayarları'nda alview'u bulup bu klasörü aç.",
                   "macOS does not let alview see the pictures here. Find alview in System Settings and turn this folder on."))
                .font(.system(size: isCompact ? 11 : 13)).lineSpacing(3).foregroundStyle(Theme.muted)
                .frame(maxWidth: 400)
                .fixedSize(horizontal: false, vertical: true)
            Button { NSWorkspace.shared.open(Permission.settings) } label: {
                Text(isCompact ? L("Ayarları aç", "Open Settings") : L("Sistem Ayarlarını aç", "Open System Settings"))
                    .font(.system(size: isCompact ? 11.5 : 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, isCompact ? 12 : 16)
                    .frame(height: isCompact ? 28 : 38)
                    .background(Theme.accent, in: .rect(cornerRadius: isCompact ? 7 : 9))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .multilineTextAlignment(.center)
        .padding(isCompact ? 12 : 40)
    }
}
