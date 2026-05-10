import AppKit

// We do not call NSApplicationMain — that would re-instantiate the
// shared application from Info.plist's NSPrincipalClass and replace
// our delegate. Setting up explicitly is more predictable for an app
// built without a main nib.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
