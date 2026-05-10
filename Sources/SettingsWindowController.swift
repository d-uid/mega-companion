import AppKit

/// Small floating window with knobs for the pet. Shown when the user
/// clicks the Dock icon while the app is already running.
final class SettingsWindowController: NSWindowController {

    private weak var petController: PetController?
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var enabledSwitch: NSSwitch!
    private var autoHopSwitch: NSSwitch!

    init(petController: PetController) {
        self.petController = petController
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 240),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Mega"
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI()
        syncFromController()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let win = window else { return }

        let content = NSView(frame: win.contentLayoutRect)
        content.autoresizingMask = [.width, .height]

        // header
        let header = NSTextField(labelWithString: "Mega Settings")
        header.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        header.frame = NSRect(x: 20, y: 195, width: 320, height: 24)
        content.addSubview(header)

        // enabled switch
        let enabledLabel = NSTextField(labelWithString: "Show Mega")
        enabledLabel.frame = NSRect(x: 20, y: 160, width: 200, height: 20)
        content.addSubview(enabledLabel)
        let es = NSSwitch(frame: NSRect(x: 290, y: 156, width: 50, height: 28))
        es.target = self
        es.action = #selector(toggleEnabled(_:))
        content.addSubview(es)
        enabledSwitch = es

        // speed slider
        let speedHeader = NSTextField(labelWithString: "Speed")
        speedHeader.frame = NSRect(x: 20, y: 124, width: 80, height: 20)
        content.addSubview(speedHeader)
        let sl = NSSlider(value: 1.0, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(speedChanged(_:)))
        sl.frame = NSRect(x: 90, y: 122, width: 200, height: 24)
        content.addSubview(sl)
        speedSlider = sl
        let sLabel = NSTextField(labelWithString: "1.0×")
        sLabel.frame = NSRect(x: 295, y: 124, width: 50, height: 20)
        content.addSubview(sLabel)
        speedLabel = sLabel

        // auto-hop
        let hopLabel = NSTextField(labelWithString: "Hop between windows on his own")
        hopLabel.frame = NSRect(x: 20, y: 90, width: 270, height: 20)
        content.addSubview(hopLabel)
        let hs = NSSwitch(frame: NSRect(x: 290, y: 86, width: 50, height: 28))
        hs.target = self
        hs.action = #selector(toggleAutoHop(_:))
        content.addSubview(hs)
        autoHopSwitch = hs

        // send home button
        let home = NSButton(title: "Send Mega Home", target: self, action: #selector(sendHome(_:)))
        home.bezelStyle = .rounded
        home.frame = NSRect(x: 20, y: 36, width: 160, height: 28)
        content.addSubview(home)

        // quit button
        let quit = NSButton(title: "Quit", target: self, action: #selector(quit(_:)))
        quit.bezelStyle = .rounded
        quit.frame = NSRect(x: 280, y: 36, width: 60, height: 28)
        content.addSubview(quit)

        // hint text
        let hint = NSTextField(labelWithString: "Click Mega on the Dock to send him to your active window. Drag him back to the Dock to settle him down.")
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byWordWrapping
        hint.frame = NSRect(x: 20, y: 0, width: 320, height: 32)
        hint.maximumNumberOfLines = 2
        content.addSubview(hint)

        win.contentView = content
    }

    private func syncFromController() {
        guard let c = petController else { return }
        enabledSwitch.state = c.settings.enabled ? .on : .off
        autoHopSwitch.state = c.settings.allowAutoHop ? .on : .off
        speedSlider.doubleValue = c.settings.speedMultiplier
        speedLabel.stringValue = String(format: "%.1f×", c.settings.speedMultiplier)
    }

    @objc private func speedChanged(_ sender: NSSlider) {
        petController?.settings.speedMultiplier = sender.doubleValue
        speedLabel.stringValue = String(format: "%.1f×", sender.doubleValue)
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        petController?.settings.enabled = sender.state == .on
    }

    @objc private func toggleAutoHop(_ sender: NSSwitch) {
        petController?.settings.allowAutoHop = sender.state == .on
    }

    @objc private func sendHome(_ sender: Any?) {
        petController?.sendHome()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
