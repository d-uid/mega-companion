// split_grid.swift
// Splits a single grid image (multiple cartoon cats on a uniform
// background) into individual sprite PNGs. Uses Vision's foreground-
// instance mask to locate each cat, then orders the results in
// reading order (top-to-bottom, left-to-right) and saves them with
// caller-supplied filenames.
//
// Compile + run:
//   swiftc -O -framework AppKit -o /tmp/split_grid \
//     tools/split_grid.swift
//   /tmp/split_grid <input.jpg> <out_dir> <name1,name2,...>

import Foundation
import AppKit
import Vision
import CoreImage

@main
struct SplitGrid {
static func main() {
    let args = CommandLine.arguments
    guard args.count >= 4 else {
        FileHandle.standardError.write(Data(
            "usage: split_grid <input> <out_dir> <name1,name2,...>\n".utf8))
        exit(2)
    }
    let inputPath = args[1]
    let outDir = args[2]
    let names = args[3].split(separator: ",").map(String.init)

    try? FileManager.default.createDirectory(atPath: outDir,
                                             withIntermediateDirectories: true)

    guard let img = NSImage(contentsOfFile: inputPath),
          let tiff = img.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let cg = bitmap.cgImage else {
        FileHandle.standardError.write(Data("cannot load \(inputPath)\n".utf8))
        exit(1)
    }

    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    let request = VNGenerateForegroundInstanceMaskRequest()
    do { try handler.perform([request]) } catch {
        FileHandle.standardError.write(Data("vision failed: \(error)\n".utf8))
        exit(1)
    }
    guard let obs = request.results?.first else {
        FileHandle.standardError.write(Data("no foreground instances\n".utf8))
        exit(1)
    }

    print("found \(obs.allInstances.count) foreground instances")

    // For each instance, generate a full-size masked image so we can
    // measure its bounding box (Vision's normalized boundingBox isn't
    // available on the foreground-instance observation in this API).
    let context = CIContext(options: nil)
    struct Entry {
        var bbox: CGRect      // pixel-space bounding box (top-left origin)
        var cropped: CGImage  // the cat cropped to its tight bounds
    }
    var entries: [Entry] = []

    for index in obs.allInstances {
        let pb: CVPixelBuffer
        do {
            pb = try obs.generateMaskedImage(
                ofInstances: IndexSet([index]),
                from: handler,
                croppedToInstancesExtent: false  // keep full image so position is preserved
            )
        } catch {
            FileHandle.standardError.write(Data("instance \(index) mask failed: \(error)\n".utf8))
            continue
        }
        let ci = CIImage(cvPixelBuffer: pb)
        guard let full = context.createCGImage(ci, from: ci.extent) else { continue }

        // Find tight bounding box of non-transparent pixels.
        guard let bbox = nonzeroAlphaBox(full, threshold: 16) else { continue }
        // Pad a bit so antialiasing edges aren't clipped.
        let pad = 6
        let padded = CGRect(
            x: max(0, Int(bbox.minX) - pad),
            y: max(0, Int(bbox.minY) - pad),
            width: min(full.width - max(0, Int(bbox.minX) - pad),
                       Int(bbox.width) + pad * 2),
            height: min(full.height - max(0, Int(bbox.minY) - pad),
                        Int(bbox.height) + pad * 2)
        )
        guard let crop = full.cropping(to: padded) else { continue }
        entries.append(Entry(bbox: padded, cropped: crop))
    }

    // Group into rows by Y proximity (CGImage uses top-left origin —
    // SMALLER y means higher up, so sort ascending Y == reading order
    // top to bottom).
    entries.sort { $0.bbox.midY < $1.bbox.midY }

    var rows: [[Entry]] = []
    var currentRow: [Entry] = []
    var rowAnchorY: CGFloat = -10_000
    // Pick a row threshold based on median entry height. Cats in the
    // same row should be vertically overlapping; cats in different rows
    // should not.
    let medianH: CGFloat = {
        let hs = entries.map { $0.bbox.height }.sorted()
        return hs.isEmpty ? 100 : hs[hs.count / 2]
    }()
    let rowThreshold = medianH * 0.55

    for e in entries {
        if e.bbox.midY - rowAnchorY > rowThreshold {
            if !currentRow.isEmpty { rows.append(currentRow) }
            currentRow = [e]
            rowAnchorY = e.bbox.midY
        } else {
            currentRow.append(e)
            rowAnchorY = (rowAnchorY + e.bbox.midY) / 2  // running avg
        }
    }
    if !currentRow.isEmpty { rows.append(currentRow) }

    // Sort each row left-to-right.
    for i in 0..<rows.count {
        rows[i].sort { $0.bbox.minX < $1.bbox.minX }
    }

    // Flatten and write.
    var idx = 0
    for (rIdx, row) in rows.enumerated() {
        for (cIdx, entry) in row.enumerated() {
            let name: String
            if idx < names.count {
                name = names[idx]
            } else {
                name = "extra_r\(rIdx)c\(cIdx)"
            }
            let outPath = "\(outDir)/\(name).png"
            let rep = NSBitmapImageRep(cgImage: entry.cropped)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outPath))
                print("\(name): \(entry.cropped.width)x\(entry.cropped.height) at row \(rIdx) col \(cIdx) → \(outPath)")
            }
            idx += 1
        }
    }

    if idx != names.count {
        FileHandle.standardError.write(Data(
            "WARN: expected \(names.count) cats, got \(idx)\n".utf8))
    }
}

static func nonzeroAlphaBox(_ image: CGImage, threshold: UInt8) -> CGRect? {
    let w = image.width, h = image.height
    let bpr = w * 4
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &buf, width: w, height: h,
                              bitsPerComponent: 8, bytesPerRow: bpr,
                              space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var minX = w, maxX = -1, minY = h, maxY = -1
    for y in 0..<h {
        let row = y * bpr
        for x in 0..<w {
            if buf[row + x * 4 + 3] > threshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    return CGRect(x: CGFloat(minX), y: CGFloat(minY),
                  width: CGFloat(maxX - minX + 1),
                  height: CGFloat(maxY - minY + 1))
}
}
