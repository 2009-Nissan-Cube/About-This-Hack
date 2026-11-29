import Cocoa

let application = NSApplication.shared
// Top-level code runs on the main thread. Keep this a global: NSApplication.delegate is weak.
let appDelegate = MainActor.assumeIsolated { AppDelegate() }
application.delegate = appDelegate
application.setActivationPolicy(.regular)
application.run()
