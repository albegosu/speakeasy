// Draws the English Tutor app icon (purple squircle + white speech bubble
// with a microphone) and exports PNGs for an .icns iconset.
// Usage: swift macos/make-icon.swift <output-dir>
import Cocoa

let args = CommandLine.arguments
guard args.count > 1 else { fputs("usage: make-icon.swift <outdir>\n", stderr); exit(1) }
let outDir = args[1]

let purpleTop = NSColor(srgbRed: 0.55, green: 0.36, blue: 0.96, alpha: 1)   // #8C5CF5
let purpleBot = NSColor(srgbRed: 0.42, green: 0.20, blue: 0.85, alpha: 1)   // #6B33D9

func drawIcon(side: CGFloat) -> NSImage {
    return NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
        let s = side
        // --- squircle background with gradient ---
        let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: s, height: s),
                              xRadius: s * 0.225, yRadius: s * 0.225)
        bg.addClip()
        let grad = NSGradient(starting: purpleTop, ending: purpleBot)!
        grad.draw(in: NSRect(x: 0, y: 0, width: s, height: s), angle: -90)

        // --- speech bubble (white) ---
        let bw = s * 0.62            // bubble width
        let bh = s * 0.46            // bubble height
        let bx = (s - bw) / 2
        let by = (s - bh) / 2 + s * 0.045
        let bubble = NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: bw, height: bh),
                                  xRadius: bh * 0.32, yRadius: bh * 0.32)
        // tail: small triangle at bottom-left pointing down
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: bx + bw * 0.22, y: by + bh * 0.06))
        tail.line(to: NSPoint(x: bx + bw * 0.10, y: by - bh * 0.22))
        tail.line(to: NSPoint(x: bx + bw * 0.42, y: by + bh * 0.02))
        tail.close()
        NSColor.white.setFill()
        bubble.fill()
        tail.fill()

        // --- microphone (purple, knocked out of the bubble) ---
        purpleBot.setFill()
        let mw = s * 0.085                 // mic capsule width
        let mh = s * 0.185                 // mic capsule height
        let cx = s / 2
        let cy = by + bh * 0.56            // mic center y
        let capsule = NSBezierPath(roundedRect: NSRect(x: cx - mw / 2, y: cy - mh / 2,
                                                       width: mw, height: mh),
                                   xRadius: mw / 2, yRadius: mw / 2)
        capsule.fill()
        // stem + base under the capsule (simple, reads well at icon sizes)
        let stem = NSBezierPath(rect: NSRect(x: cx - mw * 0.21, y: cy - mh / 2 - s * 0.045,
                                             width: mw * 0.42, height: s * 0.045))
        stem.fill()
        let base = NSBezierPath(roundedRect: NSRect(x: cx - mw * 0.85, y: cy - mh / 2 - s * 0.062,
                                                    width: mw * 1.7, height: mw * 0.42),
                                xRadius: mw * 0.21, yRadius: mw * 0.21)
        base.fill()
        return true
    }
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
    let img = drawIcon(side: size)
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