import AppKit

/// A single four-point star shared by the app, the wordmark and the menu bar.
enum Orbit {
    static func drawIcon(size: CGFloat, menu: NSColor? = nil) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.scaleBy(x:size/1024,y:size/1024)
        if menu == nil {
            let tile = NSBezierPath(roundedRect:NSRect(x:86,y:86,width:852,height:852),xRadius:196,yRadius:196)
            NSGradient(starting:NSColor(srgbRed:0.052,green:0.053,blue:0.065,alpha:1),
                       ending:NSColor(srgbRed:0.146,green:0.148,blue:0.162,alpha:1))!.draw(in:tile,angle:85)
            NSColor.white.withAlphaComponent(0.14).setStroke()
            tile.lineWidth = 5
            tile.stroke()
        }
        c.translateBy(x:512,y:512)
        let radius:CGFloat = menu == nil ? 298 : 426
        c.scaleBy(x:radius*0.95,y:radius)
        let star = NSBezierPath()
        star.move(to:.init(x:0,y:1))
        star.curve(to:.init(x:1,y:0),controlPoint1:.init(x:0.13,y:0.32),controlPoint2:.init(x:0.32,y:0.13))
        star.curve(to:.init(x:0,y:-1),controlPoint1:.init(x:0.32,y:-0.13),controlPoint2:.init(x:0.13,y:-0.32))
        star.curve(to:.init(x:-1,y:0),controlPoint1:.init(x:-0.13,y:-0.32),controlPoint2:.init(x:-0.32,y:-0.13))
        star.curve(to:.init(x:0,y:1),controlPoint1:.init(x:-0.32,y:0.13),controlPoint2:.init(x:-0.13,y:0.32))
        star.close()
        star.lineJoinStyle = .round
        star.lineWidth = menu != nil || size < 40 ? 0.11 : 0.075
        (menu ?? NSColor(srgbRed:0.941,green:0.806,blue:0.568,alpha:1)).set()
        star.fill()
        star.stroke()
    }

    static let mark: NSImage = {
        let image = NSImage(size: NSSize(width:19,height:19), flipped:false) { _ in
            drawIcon(size:19,menu:.black)
            return true
        }
        image.isTemplate = true
        return image
    }()
    /// The same mark with a dot in its corner. The gap around the dot keeps it readable in light and dark menu bars.
    static let news: NSImage = {
        let image = NSImage(size: NSSize(width:19,height:19), flipped:false) { _ in
            drawIcon(size:19,menu:.black)
            let dot = NSRect(x:14,y:14,width:4.5,height:4.5)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn:dot.insetBy(dx:-1.6,dy:-1.6)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill(); NSBezierPath(ovalIn:dot).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
