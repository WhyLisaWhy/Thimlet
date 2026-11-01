import AppKit

@main struct MakeIcon {
    static func main() throws {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for size in [16, 32, 64, 128, 256, 512, 1024] {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            Brand.drawIcon(in: NSRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()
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
    }
}
