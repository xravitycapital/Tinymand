import AppKit

@main
enum MakeIcon {
    static func main() throws {
        let dest = URL(fileURLWithPath:CommandLine.arguments[1])
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let n = size * scale
                let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:n, pixelsHigh:n,
                    bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
                    colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
                Orbit.drawIcon(size:CGFloat(n))
                NSGraphicsContext.restoreGraphicsState()
                let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent(name))
            }
        }
    }
}
