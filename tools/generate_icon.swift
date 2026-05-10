// generate_icon.swift
// Builds an iconset directory + .icns for the app from one source photo.
// Lifts Mega from the photo with Vision, draws him centered on a soft
// squircle background, exports the standard macOS icon size variants.
//
// Run with:  swift tools/generate_icon.swift <input.jpg> <out.iconset_dir>

import Foundation
import AppKit
import Vision
import CoreImage

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("usage: generate_icon.swift <input> <out.iconset>\n".utf8))
    exit(2)
}
let inputPath = args[1]
let outDir = args[2]

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

// MARK: - Lift cat with Vision

guard let nsImage = NSImage(contentsOfFile: inputPath),
      let tiff = nsImage.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let cgImage = bitmap.cgImage else {
    FileHandle.standardError.write(Data("cannot load \(inputPath)\n".utf8))
    exit(1)
}

let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
let request = VNGenerateForegroundInstanceMaskRequest()
do { try handler.perform([request]) } catch {
    FileHandle.standardError.write(Data("vision: \(error)\n".utf8))
    exit(1)
}
guard let obs = request.results?.first else {
    FileHandle.standardError.write(Data("no foreground\n".utf8))
    exit(1)
}
let pb: CVPixelBuffer
do {
    pb = try obs.generateMaskedImage(ofInstances: obs.allInstances,
                                     from: handler,
                                     croppedToInstancesExtent: true)
} catch {
    FileHandle.standardError.write(Data("mask: \(error)\n".utf8))
    exit(1)
}
let ciContext = CIContext(options: nil)
let ciImage = CIImage(cvPixelBuffer: pb)
guard let lifted = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
    FileHandle.standardError.write(Data("cgimage failed\n".utf8))
    exit(1)
}

// MARK: - Tight alpha crop helper (same as extract_sprites)

func tightCropAlpha(_ image: CGImage, threshold: UInt8 = 8, pad: Int = 4) -> CGImage {
    let w = image.width, h = image.height
    let bpr = w * 4
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &buf, width: w, height: h,
                              bitsPerComponent: 8, bytesPerRow: bpr,
                              space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var minX = w, maxX = -1, minY = h, maxY = -1
    for y in 0..<h {
        let row = y * bpr
        for x in 0..<w {
            if buf[row + x*4 + 3] > threshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard maxX >= minX else { return image }
    let cx = max(0, minX - pad), cy = max(0, minY - pad)
    let cw = min(w - cx, (maxX - minX + 1) + pad*2)
    let ch = min(h - cy, (maxY - minY + 1) + pad*2)
    return image.cropping(to: CGRect(x: cx, y: cy, width: cw, height: ch)) ?? image
}

let trimmed = tightCropAlpha(lifted)

// MARK: - Render at a given size

func render(size: Int) -> Data? {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high

    let rect = CGRect(x: 0, y: 0, width: size, height: size)

    // Squircle path (continuous-ish corners). We approximate with a
    // rounded rect at radius ~22% which matches Apple's icon mask
    // closely enough for self-built apps.
    let radius = CGFloat(size) * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.clip()

    // Soft warm gradient — cream → peach to match Mega's coat tones.
    let colors = [
        CGColor(red: 1.00, green: 0.94, blue: 0.86, alpha: 1.0), // top: cream
        CGColor(red: 0.98, green: 0.84, blue: 0.70, alpha: 1.0), // middle: light peach
        CGColor(red: 0.93, green: 0.74, blue: 0.55, alpha: 1.0), // bottom: warm tan
    ] as CFArray
    let locs: [CGFloat] = [0.0, 0.55, 1.0]
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs) {
        ctx.drawLinearGradient(grad,
                               start: CGPoint(x: 0, y: CGFloat(size)),
                               end: CGPoint(x: 0, y: 0),
                               options: [])
    }

    // Subtle inner highlight at the top.
    ctx.saveGState()
    ctx.setBlendMode(.softLight)
    let hi = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.55),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let g2 = CGGradient(colorsSpace: cs, colors: hi, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(g2,
            startCenter: CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 1.0),
            startRadius: 0,
            endCenter: CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 0.55),
            endRadius: CGFloat(size) * 0.65,
            options: [])
    }
    ctx.restoreGState()

    // Place lifted Mega centered, scaled to fill ~85% of the icon.
    let trimW = CGFloat(trimmed.width)
    let trimH = CGFloat(trimmed.height)
    let target = CGFloat(size) * 0.88
    let scale = min(target / trimW, target / trimH)
    let drawW = trimW * scale
    let drawH = trimH * scale
    let drawX = (CGFloat(size) - drawW) * 0.5
    let drawY = (CGFloat(size) - drawH) * 0.5 - CGFloat(size) * 0.02 // slight lift

    // Light drop shadow under Mega.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -CGFloat(size) * 0.012),
                  blur: CGFloat(size) * 0.04,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.30))
    ctx.draw(trimmed, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
    ctx.restoreGState()

    guard let cg = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cg)
    return rep.representation(using: .png, properties: [:])
}

// MARK: - Emit each iconset entry

struct Entry { let pixel: Int; let name: String }
let entries: [Entry] = [
    .init(pixel: 16,   name: "icon_16x16.png"),
    .init(pixel: 32,   name: "icon_16x16@2x.png"),
    .init(pixel: 32,   name: "icon_32x32.png"),
    .init(pixel: 64,   name: "icon_32x32@2x.png"),
    .init(pixel: 128,  name: "icon_128x128.png"),
    .init(pixel: 256,  name: "icon_128x128@2x.png"),
    .init(pixel: 256,  name: "icon_256x256.png"),
    .init(pixel: 512,  name: "icon_256x256@2x.png"),
    .init(pixel: 512,  name: "icon_512x512.png"),
    .init(pixel: 1024, name: "icon_512x512@2x.png"),
]

for e in entries {
    guard let d = render(size: e.pixel) else {
        FileHandle.standardError.write(Data("failed at \(e.name)\n".utf8))
        exit(1)
    }
    let p = "\(outDir)/\(e.name)"
    try d.write(to: URL(fileURLWithPath: p))
    print("wrote \(p)")
}
