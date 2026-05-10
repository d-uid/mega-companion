import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PetController?
    private var settingsController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        let c = PetController()
        controller = c
        c.start()

        // First launch: also show settings briefly so the user knows the app is alive,
        // then it auto-closes after a few seconds. Actually skip — Mega on the dock is
        // the visible signal that the app is alive.
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false  // closing the settings window does not quit the app
    }

    func showSettings() {
        guard let controller else { return }
        if settingsController == nil {
            settingsController = SettingsWindowController(petController: controller)
        }
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
