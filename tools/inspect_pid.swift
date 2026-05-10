// Print every window owned by a given PID.
import Foundation
import CoreGraphics

guard let pidStr = CommandLine.arguments.dropFirst().first,
      let pid = Int(pidStr) else {
    FileHandle.standardError.write(Data("usage: inspect_pid <pid>\n".utf8))
    exit(2)
}

let opts: CGWindowListOption = [.optionOnScreenOnly, .optionAll]
guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}
var found = 0
for w in list {
    let p = (w[kCGWindowOwnerPID as String] as? Int) ?? -1
    if p != pid { continue }
    found += 1
    let owner = (w[kCGWindowOwnerName as String] as? String) ?? "?"
    let layer = (w[kCGWindowLayer as String] as? Int) ?? -1
    let id = (w[kCGWindowNumber as String] as? Int) ?? -1
    let bd = (w[kCGWindowBounds as String] as? [String: CGFloat]) ?? [:]
    let alpha = (w[kCGWindowAlpha as String] as? Double) ?? 1.0
    let onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
    let bounds = "\(Int(bd["X"] ?? 0)),\(Int(bd["Y"] ?? 0)) \(Int(bd["Width"] ?? 0))x\(Int(bd["Height"] ?? 0))"
    print("owner=\(owner) wid=\(id) layer=\(layer) alpha=\(alpha) onScreen=\(onScreen) bounds=\(bounds)")
}
print("(found \(found) windows for pid \(pid))")
