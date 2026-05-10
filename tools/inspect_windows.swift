// Inspect on-screen windows. Used to verify MegaPet's pet window
// shows up where we expect during functional tests.
import Foundation
import CoreGraphics

let opts: CGWindowListOption = [.optionOnScreenOnly]
guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}
let filterOwner = CommandLine.arguments.dropFirst().first
for w in list {
    let owner = (w[kCGWindowOwnerName as String] as? String) ?? "?"
    if let f = filterOwner, owner != f { continue }
    let layer = (w[kCGWindowLayer as String] as? Int) ?? -1
    let pid = (w[kCGWindowOwnerPID as String] as? Int) ?? -1
    let id = (w[kCGWindowNumber as String] as? Int) ?? -1
    let bd = (w[kCGWindowBounds as String] as? [String: CGFloat]) ?? [:]
    let alpha = (w[kCGWindowAlpha as String] as? Double) ?? 1.0
    let bounds = "\(Int(bd["X"] ?? 0)),\(Int(bd["Y"] ?? 0)) \(Int(bd["Width"] ?? 0))x\(Int(bd["Height"] ?? 0))"
    print("owner=\(owner) pid=\(pid) wid=\(id) layer=\(layer) alpha=\(alpha) bounds=\(bounds)")
}
