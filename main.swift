import AppKit

// Anche le finestre di sistema usano la lingua scelta.
UserDefaults.standard.set([Language.code], forKey: "AppleLanguages")

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
