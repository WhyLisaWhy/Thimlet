import AppKit
import Foundation
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let pad = CGFloat(size) * 0.07
    let shape = NSBezierPath(roundedRect: rect.insetBy(dx: pad, dy: pad), xRadius: CGFloat(size) * 0.21, yRadius: CGFloat(size) * 0.21)
    NSGradient(starting: NSColor(calibratedRed: 0.18, green: 0.42, blue: 0.87, alpha: 1), ending: NSColor(calibratedRed: 0.23, green: 0.18, blue: 0.59, alpha: 1))!.draw(in: shape, angle: -60)
    let text = "P" as NSString
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: CGFloat(size) * 0.66, weight: .bold), .foregroundColor: NSColor.white]
    let measured = text.size(withAttributes: attrs)
    text.draw(at: NSPoint(x: (CGFloat(size) - measured.width) / 2 - CGFloat(size) * 0.03, y: (CGFloat(size) - measured.height) / 2), withAttributes: attrs)
    NSColor(calibratedRed: 1, green: 0.76, blue: 0.28, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: CGFloat(size) * 0.65, y: CGFloat(size) * 0.22, width: CGFloat(size) * 0.13, height: CGFloat(size) * 0.13)).fill()
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    let data = bitmap.representation(using: .png, properties: [:])!
    let name: String
    switch size {
    case 64: name = "icon_32x32@2x.png"
    case 1024: name = "icon_512x512@2x.png"
    default: name = "icon_\(size)x\(size).png"
    }
    try data.write(to: destination.appendingPathComponent(name))
    let retinaNames = [32: "icon_16x16@2x.png", 256: "icon_128x128@2x.png", 512: "icon_256x256@2x.png"]
    if let retinaName = retinaNames[size] { try data.write(to: destination.appendingPathComponent(retinaName)) }
}
