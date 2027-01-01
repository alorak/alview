import Foundation

/// Tells when pictures are added to, removed from or renamed in the open folder,
/// so that the list follows without coming back to alview.
@MainActor
final class FolderWatcher {
    private var source: DispatchSourceFileSystemObject?
    private(set) var path: String?

    /// Stops watching the last folder. Nil watches nothing.
    func watch(_ path: String?, onChange: @escaping @MainActor @Sendable () -> Void) {
        guard path != self.path else { return }
        source?.cancel()
        source = nil
        self.path = path
        guard let path else { return }
        // A folder that macOS keeps from alview cannot be watched either.
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { onChange() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }
}
