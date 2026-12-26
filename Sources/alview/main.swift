import AppKit

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate(library: Library()) }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
