import AppKit

/// Il foglio: un buffer di pixel RGBA, con l'origine in alto a sinistra.
final class Bitmap {
    let width: Int
    let height: Int
    let context: CGContext

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        context = CGContext(data: nil, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setShouldAntialias(false)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    convenience init(image: CGImage) {
        self.init(width: image.width, height: image.height)
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
    }

    var byteCount: Int { width * height * 4 }

    func snapshot() -> Data { Data(bytes: context.data!, count: byteCount) }

    func restore(_ data: Data) {
        data.withUnsafeBytes { context.data!.copyMemory(from: $0.baseAddress!, byteCount: byteCount) }
    }

    func contains(x: Int, y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < height }

    func color(x: Int, y: Int) -> NSColor {
        let p = context.data!.assumingMemoryBound(to: UInt8.self) + (y * width + x) * 4
        return NSColor(srgbRed: CGFloat(p[0]) / 255, green: CGFloat(p[1]) / 255,
                       blue: CGFloat(p[2]) / 255, alpha: 1)
    }

    /// Secchiello: riempie la zona contigua dello stesso colore.
    func floodFill(x: Int, y: Int, with color: NSColor) {
        guard contains(x: x, y: y), let c = color.usingColorSpace(.sRGB) else { return }
        let r = UInt32((c.redComponent * 255).rounded())
        let g = UInt32((c.greenComponent * 255).rounded())
        let b = UInt32((c.blueComponent * 255).rounded())
        let new = UInt32(littleEndian: r | g << 8 | b << 16 | 255 << 24)

        let pixels = context.data!.bindMemory(to: UInt32.self, capacity: width * height)
        let old = pixels[y * width + x]
        if old == new { return }

        var stack = [(x, y)]
        while let next = stack.popLast() {
            let (sx, sy) = next
            let row = sy * width
            if pixels[row + sx] != old { continue }
            var left = sx
            var right = sx
            while left > 0 && pixels[row + left - 1] == old { left -= 1 }
            while right < width - 1 && pixels[row + right + 1] == old { right += 1 }
            for i in left...right {
                pixels[row + i] = new
                if sy > 0 && pixels[row - width + i] == old { stack.append((i, sy - 1)) }
                if sy < height - 1 && pixels[row + width + i] == old { stack.append((i, sy + 1)) }
            }
        }
    }
}
