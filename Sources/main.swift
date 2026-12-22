import AppKit

// Entry point for KeyBattery (pure menu bar accessory app, zero Dock icon).
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let delegate = AppDelegate()
app.delegate = delegate
app.run()
