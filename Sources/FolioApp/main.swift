import AppKit

// Explicit entry point: initialize custom FolioDocumentController before NSApp runs
let _ = FolioDocumentController()

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let delegate = AppDelegate()
app.delegate = delegate

app.run()
