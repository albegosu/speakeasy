// Rasterizes the SpeakEasy app icon (macos/app-icon.svg) into PNGs for an
// .icns iconset. The SVG is the source of truth: edit it, rebuild, done.
// Usage: swift macos/make-icon.swift <output-dir> [source.svg]
import Cocoa

let args = CommandLine.arguments
guard args.count > 1 else { fputs("usage: make-icon.swift <outdir> [svg]\n", stderr); exit(1) }
let outDir = args[1]
let svgPath = args.count > 2 ? args[2]
    : (CommandLine.arguments[0] as NSString).deletingLastPathComponent + "/app-icon.svg"

guard let base = NSImage(contentsOfFile: svgPath) else {
    fputs("failed to load \(svgPath)\n", stderr); exit(1)
}

func render(side: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: side, height: side))
    img.lockFocus()
    NSColor.clear.set()
    NSRect(x: 0, y: 0, width: side, height: side).fill()
    base.draw(in: NSRect(x: 0, y: 0, width: side, height: side),
              from: .zero, operation: .copy, fraction: 1)
    img.unlockFocus()
    return img
}

// --- export iconset PNGs ---
let sizes: [(String, CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
let fm = FileManager.default
let iconset = (outDir as NSString).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(atPath: iconset)
try fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

for (name, size) in sizes {
    let img = render(side: size)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("failed to render \(name)\n", stderr); exit(1)
    }
    let path = (iconset as NSString).appendingPathComponent(name + ".png")
    try png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}
print("ICONSET_DONE")