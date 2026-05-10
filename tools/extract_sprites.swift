// extract_sprites.swift
// Lifts Mega out of each input photo using the Vision framework's
// foreground-instance mask, crops tight, resizes for sprite use,
// and writes a transparent PNG.
//
// Run with:  swift tools/extract_sprites.swift <input.jpg> <output.png> [targetHeight]

import Foundation
import AppKit
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Args

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data(
        "usage: extract_sprites.swift <input> <output.png> [targetHeight=240] [flipHorizontally=0]\n".utf8))
    exit(2)
}
let inputPath = args[1]
let outputPath = args[2]
let targetHeight: CGFloat = args.count >= 4 ? CGFloat(Double(args[3]) ?? 240) : 240
let flipHorizontally = args.count >= 5 && (args[4] == "1" || args[4].lowercased() == "true")

// MARK: - Load image

guard let nsImage = NSImage(contentsOfFile: inputPath),
      let tiff = nsImage.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let cgImage = bitmap.cgImage else {
    FileHandle.standardError.write(Data("error: could not load \(inputPath)\n".utf8))
    exit(1)
}

// Honour any EXIF orientation hidden in the bitmap. We render to a
// fresh bitmap so we are working in the displayed orientation rather
// than the raw sensor orientation.
let pixelWidth = cgImage.width
let pixelHeight = cgImage.height

let imageOrientation: CGImagePropertyOrientation = {
    // NSBitmapImageRep does not expose orientation directly; fall back
    // to .up. The Vision request honours whatever orientation we pass.
    return .up
}()

// MARK: - Run Vision foreground-instance mask request

let handler = VNImageRequestHandler(cgImage: cgImage, orientation: imageOrientation, options: [:])
let request = VNGenerateForegroundInstanceMaskRequest()

do {
    try handler.perform([request])
} catch {
    FileHandle.standardError.write(Data("vision error: \(error)\n".utf8))
    exit(1)
}

guard let observation = request.results?.first else {
    FileHandle.standardError.write(Data("no foreground instance found in \(inputPath)\n".utf8))
    exit(1)
}

// generateMaskedImage returns a CVPixelBuffer of the original image
// with non-foreground pixels alpha-cleared.
let pixelBuffer: CVPixelBuffer
do {
    pixelBuffer = try observation.generateMaskedImage(
        ofInstances: observation.allInstances,
        from: handler,
        croppedToInstancesExtent: true)
} catch {
    FileHandle.standardError.write(Data("mask error: \(error)\n".utf8))
    exit(1)
}

let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
let context = CIContext(options: nil)

// MARK: - Trim to actual non-zero alpha bounds (croppedToInstancesExtent
// only crops to the mask bounding box, but if the mask is loose we
// can still tighten further by scanning alpha rows/cols below).

guard let workingCG = context.createCGImage(ciImage, from: ciImage.extent) else {
    FileHandle.standardError.write(Data("cgimage conversion failed\n".utf8))
    exit(1)
}

func tightCropAlpha(_ image: CGImage, threshold: UInt8 = 8) -> CGImage {
    let w = image.width
    let h = image.height
    let bytesPerRow = w * 4
    let cs = CGColorSpaceCreateDeviceRGB()
    var data = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &data,
                              width: w,
                              height: h,
                              bitsPerComponent: 8,
                              bytesPerRow: bytesPerRow,
                              space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return image
    }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var minX = w, maxX = -1, minY = h, maxY = -1
    for y in 0..<h {
        let row = y * bytesPerRow
        for x in 0..<w {
            let a = data[row + x * 4 + 3]
            if a > threshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }

    guard maxX >= minX, maxY >= minY else { return image }

    // pad 2px to avoid clipped antialiasing
    let pad = 2
    let cx = max(0, minX - pad)
    let cy = max(0, minY - pad)
    let cw = min(w - cx, (maxX - minX + 1) + pad * 2)
    let ch = min(h - cy, (maxY - minY + 1) + pad * 2)

    let cropRect = CGRect(x: cx, y: cy, width: cw, height: ch)
    return image.cropping(to: cropRect) ?? image
}

let cropped = tightCropAlpha(workingCG)

// MARK: - Resize to target sprite height

let aspect = CGFloat(cropped.width) / CGFloat(cropped.height)
let outH = targetHeight
let outW = (targetHeight * aspect).rounded()

let cs = CGColorSpaceCreateDeviceRGB()
guard let outCtx = CGContext(data: nil,
                             width: Int(outW),
                             height: Int(outH),
                             bitsPerComponent: 8,
                             bytesPerRow: 0,
                             space: cs,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    FileHandle.standardError.write(Data("output context failed\n".utf8))
    exit(1)
}
outCtx.interpolationQuality = .high

if flipHorizontally {
    outCtx.translateBy(x: outW, y: 0)
    outCtx.scaleBy(x: -1, y: 1)
}

outCtx.draw(cropped, in: CGRect(x: 0, y: 0, width: outW, height: outH))

guard let finalCG = outCtx.makeImage() else {
    FileHandle.standardError.write(Data("final image failed\n".utf8))
    exit(1)
}

// MARK: - Save as PNG

let rep = NSBitmapImageRep(cgImage: finalCG)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("png encode failed\n".utf8))
    exit(1)
}

do {
    try pngData.write(to: URL(fileURLWithPath: outputPath))
    print("wrote \(outputPath) (\(Int(outW))x\(Int(outH)) from \(pixelWidth)x\(pixelHeight))")
} catch {
    FileHandle.standardError.write(Data("write error: \(error)\n".utf8))
    exit(1)
}
