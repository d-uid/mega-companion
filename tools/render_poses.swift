// Render every pose of the cartoon cat into a single grid PNG so we
// can eyeball them without launching the full app. Each pose gets a row
// at multiple animation phases.

import AppKit
import Foundation

// Compile via:
//   swiftc -O -framework AppKit -o /tmp/render_poses \
//     Sources/CartoonCat.swift tools/render_poses.swift

@main
struct RenderPoses {
static func main() {
let cellW: CGFloat = 220
let cellH: CGFloat = 180

let allPoses: [(CatPose, String)] = [
    (.walking,  "walking"),
    (.sitting,  "sitting"),
    (.sleeping, "sleeping"),
    (.alert,    "alert"),
    (.jumping,  "jumping"),
]

let phases: [Double] = [0.0, 0.25, 0.5, 0.75]

let totalW = cellW * CGFloat(phases.count)
let totalH = cellH * CGFloat(allPoses.count)

let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil,
                          width: Int(totalW), height: Int(totalH),
                          bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("could not allocate context")
}

// Light grid background so the cat isn't lost on transparent pixels.
ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))
ctx.setStrokeColor(CGColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1))
ctx.setLineWidth(1)
for i in 0...phases.count {
    let x = CGFloat(i) * cellW
    ctx.move(to: CGPoint(x: x, y: 0))
    ctx.addLine(to: CGPoint(x: x, y: totalH))
}
for i in 0...allPoses.count {
    let y = CGFloat(i) * cellH
    ctx.move(to: CGPoint(x: 0, y: y))
    ctx.addLine(to: CGPoint(x: totalW, y: y))
}
ctx.strokePath()

for (rowIdx, (pose, _)) in allPoses.enumerated().reversed() {
    // Reverse so .walking (first in list) appears at TOP of the image
    // (image origin is bottom-left in CGContext).
    for (colIdx, phase) in phases.enumerated() {
        var st = CatState()
        st.pose = pose
        st.facing = .right
        st.walkPhase = phase
        st.tailPhase = phase
        st.breathPhase = phase
        st.blinkPhase = 1.0
        st.headTurn = 0
        st.hopOffset = pose == .jumping ? CGFloat(40 * sin(phase * .pi)) : 0

        let row = allPoses.count - 1 - rowIdx
        let originX = CGFloat(colIdx) * cellW
        let originY = CGFloat(row) * cellH

        let cellRect = CGRect(x: originX + 12, y: originY + 22,
                              width: cellW - 24, height: cellH - 44)
        CartoonCat.draw(in: ctx, bounds: cellRect, groundPad: 0, state: st)
    }
}

guard let cg = ctx.makeImage() else { fatalError("makeImage failed") }
let rep = NSBitmapImageRep(cgImage: cg)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png failed") }
let out = "/tmp/poses_grid.png"
try? png.write(to: URL(fileURLWithPath: out))
print("wrote \(out) (\(Int(totalW))x\(Int(totalH)))")
}
}
