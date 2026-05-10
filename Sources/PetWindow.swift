import AppKit

/// Borderless transparent window that hosts the pet sprite. Sized just
/// large enough to contain the sprite (plus a hit-test margin), and
/// repositioned every frame as the pet moves around the screen. Drawn
/// at a level above the Dock and most ordinary windows so the pet is
/// always visible.
final class PetWindow: NSWindow {

    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: contentView.bounds.width, height: contentView.bounds.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))
        self.collectionBehavior = [
            .canJoinAllSpaces,            // ride along across desktops
            .stationary,                  // don't migrate when desktop changes
            .ignoresCycle,                // not in cmd-tab
            .fullScreenAuxiliary          // visible over fullscreen windows
        ]
        self.isMovableByWindowBackground = false
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        self.hidesOnDeactivate = false
        self.contentView = contentView
        // Leave sharingType at the default (.readOnly) so screenshots
        // and screen sharing include Mega — otherwise the user can't
        // even see him in their own screen captures.
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
