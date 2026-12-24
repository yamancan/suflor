// Draws the app icon: the panel under the notch, with the line to say now. `swift icon/icon.swift` writes icon/Suflor.icns.
import AppKit

func hex(_ v: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}
func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
}
func draw() {  // on a 1024 grid; macOS icons fill the middle 824
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = hex(0, 0.3); shadow.shadowBlurRadius = 24; shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set(); hex(0x34C796).setFill(); tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    tile.addClip()
    NSGradient(starting: hex(0x8FF3CB), ending: hex(0x159A72))!.draw(in: tile, angle: -90)

    let panel = NSBezierPath(roundedRect: NSRect(x: 232, y: 340, width: 560, height: 760), xRadius: 116, yRadius: 116)
    NSGraphicsContext.saveGraphicsState()
    let depth = NSShadow()
    depth.shadowColor = hex(0x04352A, 0.45); depth.shadowBlurRadius = 50; depth.shadowOffset = NSSize(width: 0, height: -18)
    depth.set(); hex(0x07090B).setFill(); panel.fill()
    NSGraphicsContext.restoreGraphicsState()

    bar(308, 716, 250, 44, hex(0x59616D))   // said
    bar(308, 584, 170, 72, .white)          // now, with its key phrase
    bar(502, 584, 214, 72, hex(0x6EE7B7))
    bar(308, 456, 340, 44, hex(0x59616D))   // next
}

let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Suflor.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! bitmap.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let tool = try! Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", set.path, "-o", folder.appendingPathComponent("Suflor.icns").path])
tool.waitUntilExit()
exit(tool.terminationStatus)
