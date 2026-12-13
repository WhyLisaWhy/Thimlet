import AppKit
import zlib

@main struct MakeIcon {
    /// Writes a standards-compliant, zlib-level-9 straight-alpha sRGB .icns file
    /// directly (or an .iconset directory if the destination ends with .iconset).
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        var pngs: [Int: Data] = [:]
        for size in [16, 32, 64, 128, 256, 512, 1024] {
            let ctx = CGContext(
                data: nil, width: size, height: size,
                bitsPerComponent: 8, bytesPerRow: size * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            Brand.drawIcon(in: NSRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()

            // Convert premultiplied RGBA to straight-alpha 8-bit sRGB as required by PNG.
            let raw = ctx.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
            var straight = [UInt8](repeating: 0, count: size * size * 4)
            for i in stride(from: 0, to: size * size * 4, by: 4) {
                let a = Int(raw[i + 3])
                if a == 0 {
                    straight[i] = 0; straight[i + 1] = 0; straight[i + 2] = 0; straight[i + 3] = 0
                } else if a == 255 {
                    straight[i] = raw[i]; straight[i + 1] = raw[i + 1]; straight[i + 2] = raw[i + 2]; straight[i + 3] = 255
                } else {
                    straight[i]     = UInt8(min(255, (Int(raw[i])     * 255 + a / 2) / a))
                    straight[i + 1] = UInt8(min(255, (Int(raw[i + 1]) * 255 + a / 2) / a))
                    straight[i + 2] = UInt8(min(255, (Int(raw[i + 2]) * 255 + a / 2) / a))
                    straight[i + 3] = UInt8(a)
                }
            }
            pngs[size] = encodeOptimizedPNG(rgba: straight, width: size, height: size)
        }

        if output.pathExtension.lowercased() == "icns" {
            // Complete standard macOS 1x + Retina PNG .icns representation set.
            let entries: [(String, Int)] = [
                ("icp4", 16),
                ("ic11", 32),
                ("icp5", 32),
                ("ic12", 64),
                ("ic07", 128),
                ("ic13", 256),
                ("ic08", 256),
                ("ic14", 512),
                ("ic09", 512),
                ("ic10", 1024),
            ]
            var body = Data()
            for (tag, size) in entries {
                let payload = pngs[size]!
                body.append(contentsOf: tag.utf8)
                var chunkLen = UInt32(8 + payload.count).bigEndian
                withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
                body.append(payload)
            }
            var icns = Data("icns".utf8)
            var totalLen = UInt32(8 + body.count).bigEndian
            withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
            icns.append(body)
            try icns.write(to: output)
        } else {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            for (size, data) in pngs {
                let name: String
                switch size {
                case 64: name = "icon_32x32@2x.png"
                case 1024: name = "icon_512x512@2x.png"
                default: name = "icon_\(size)x\(size).png"
                }
                try data.write(to: output.appendingPathComponent(name))
                let retinaNames = [32: "icon_16x16@2x.png", 256: "icon_128x128@2x.png", 512: "icon_256x256@2x.png"]
                if let retinaName = retinaNames[size] { try data.write(to: output.appendingPathComponent(retinaName)) }
            }
        }
    }

    /// Encodes straight-alpha sRGB RGBA pixels as a minimal PNG with Paeth filtering and zlib level 9.
    private static func encodeOptimizedPNG(rgba: [UInt8], width: Int, height: Int) -> Data {
        let rowBytes = width * 4
        var filtered = [UInt8]()
        filtered.reserveCapacity(height * (1 + rowBytes))
        var prevRow = [UInt8](repeating: 0, count: rowBytes)
        var curRow = [UInt8](repeating: 0, count: rowBytes)
        for y in 0..<height {
            let offset = y * rowBytes
            for x in 0..<rowBytes { curRow[x] = rgba[offset + x] }
            filtered.append(4) // Paeth filter
            for x in 0..<rowBytes {
                let a = x >= 4 ? Int(curRow[x - 4]) : 0
                let b = Int(prevRow[x])
                let c = x >= 4 ? Int(prevRow[x - 4]) : 0
                let p = a + b - c
                let pa = abs(p - a), pb = abs(p - b), pc = abs(p - c)
                let pred = (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c)
                filtered.append(UInt8(truncatingIfNeeded: Int(curRow[x]) - pred))
            }
            swap(&prevRow, &curRow)
        }
        var bound = compressBound(uLong(filtered.count))
        var compressed = [UInt8](repeating: 0, count: Int(bound))
        let status = filtered.withUnsafeBufferPointer { src in
            compressed.withUnsafeMutableBufferPointer { dst in
                compress2(dst.baseAddress!, &bound, src.baseAddress!, uLong(src.count), Z_BEST_COMPRESSION)
            }
        }
        precondition(status == Z_OK)
        compressed.removeSubrange(Int(bound)..<compressed.count)

        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        func appendChunk(_ type: String, _ payload: Data) {
            var len = UInt32(payload.count).bigEndian
            withUnsafeBytes(of: &len) { png.append(contentsOf: $0) }
            let typeBytes = Data(type.utf8)
            png.append(typeBytes)
            png.append(payload)
            var crc = zlib.crc32(0, nil, 0)
            typeBytes.withUnsafeBytes { crc = zlib.crc32(crc, $0.baseAddress!.assumingMemoryBound(to: Bytef.self), uInt($0.count)) }
            if !payload.isEmpty {
                payload.withUnsafeBytes { crc = zlib.crc32(crc, $0.baseAddress!.assumingMemoryBound(to: Bytef.self), uInt($0.count)) }
            }
            var crcBE = UInt32(truncatingIfNeeded: crc).bigEndian
            withUnsafeBytes(of: &crcBE) { png.append(contentsOf: $0) }
        }
        var ihdr = Data()
        var wBE = UInt32(width).bigEndian, hBE = UInt32(height).bigEndian
        withUnsafeBytes(of: &wBE) { ihdr.append(contentsOf: $0) }
        withUnsafeBytes(of: &hBE) { ihdr.append(contentsOf: $0) }
        ihdr.append(contentsOf: [8, 6, 0, 0, 0]) // 8-bit RGBA
        appendChunk("IHDR", ihdr)
        appendChunk("sRGB", Data([0])) // Perceptual sRGB intent
        appendChunk("IDAT", Data(compressed))
        appendChunk("IEND", Data())
        return png
    }
}
