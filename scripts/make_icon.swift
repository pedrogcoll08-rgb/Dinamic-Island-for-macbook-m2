import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let bg = NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: S - 120, height: S - 120), xRadius: 230, yRadius: 230)
NSGradient(colors: [NSColor(white: 0.16, alpha: 1), NSColor(white: 0.04, alpha: 1)])!.draw(in: bg, angle: -90)
// la isla: pastilla negra con borde sutil y el «notch» arriba
NSColor(white: 1, alpha: 0.10).setFill()
NSBezierPath(roundedRect: NSRect(x: 190, y: 560, width: S - 380, height: 200), xRadius: 100, yRadius: 100).fill()
NSColor.black.setFill()
NSBezierPath(roundedRect: NSRect(x: 200, y: 570, width: S - 400, height: 180), xRadius: 90, yRadius: 90).fill()
NSColor(red: 0.3, green: 0.85, blue: 0.5, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 260, y: 625, width: 70, height: 70)).fill()
for (i, h) in [40.0, 80.0, 55.0, 95.0].enumerated() {
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 600 + CGFloat(i) * 50, y: 660 - h / 2, width: 26, height: h), xRadius: 13, yRadius: 13).fill()
}
NSColor(white: 1, alpha: 0.18).setFill()
NSBezierPath(roundedRect: NSRect(x: 300, y: 300, width: S - 600, height: 40), xRadius: 20, yRadius: 20).fill()
NSBezierPath(roundedRect: NSRect(x: 360, y: 220, width: S - 720, height: 30), xRadius: 15, yRadius: 15).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
