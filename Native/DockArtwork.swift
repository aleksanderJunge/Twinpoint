import AppKit

enum DockArtwork {
    // The wire format is exactly 128 × 128 pixels of straight, 8-bit sRGB
    // RGBA. No file format, dimensions or badge artwork come from the peer.
    private static let side = 128
    private static let byteCount = side * side * 4
    private static let space = CGColorSpace(name:CGColorSpace.sRGB)!
    private static let canvas = CGRect(x:0,y:0,width:128,height:128)

    private static func render(scale:Int, draw:() -> Void) -> CGContext? {
        let pixels = side * scale
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,
                                      bytesPerRow:pixels*4,space:space,bitmapInfo:format) else { return nil }
        context.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
        context.clear(canvas)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw()
        return context
    }

    static func encode(_ icon:NSImage?) -> String? {
        guard let icon, icon.isValid, icon.size.width > 0, icon.size.height > 0 else { return nil }
        let bitmap = render(scale:1) {
            icon.draw(in:canvas,from:.zero,operation:.copy,fraction:1)
        }
        guard let bitmap, let pixels = bitmap.data else { return nil }
        var raw = Data(bytes:pixels,count:byteCount)
        // Core Graphics draws premultiplied colours. Unassociate before
        // transport so all possible received RGBA tuples are well defined.
        for offset in stride(from:0,to:byteCount,by:4) {
            let alpha = Int(raw[offset+3])
            if alpha == 0 || alpha == 255 { continue }
            for i in offset...(offset+2) {
                raw[i] = UInt8(clamping:(Int(raw[i])*255 + alpha/2)/alpha)
            }
        }
        return raw.base64EncodedString()
    }

    private static func bytes(_ encoded:String?) -> Data? {
        guard let encoded, encoded.utf8.count == ((byteCount+2)/3)*4,
              let raw = Data(base64Encoded:encoded), raw.count == byteCount,
              raw.base64EncodedString() == encoded else { return nil }
        return raw
    }

    static func valid(_ encoded:String?) -> String? {
        bytes(encoded) == nil ? nil : encoded
    }

    private static func source(_ encoded:String?) -> CGImage? {
        guard let raw = bytes(encoded), let provider = CGDataProvider(data:raw as CFData) else { return nil }
        let format = CGBitmapInfo.byteOrder32Big.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue))
        return CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:side*4,
                       space:space,bitmapInfo:format,provider:provider,decode:nil,shouldInterpolate:true,
                       intent:.defaultIntent)
    }

    private static func backing(_ rect:CGRect, radius:CGFloat) -> NSBezierPath {
        let path = NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = CGSize(width:0,height:-2)
        shadow.shadowBlurRadius = 4
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.set()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        return path
    }

    private static func genericWindow() {
        let tile = backing(CGRect(x:12,y:12,width:104,height:104),radius:23)
        let blue = NSColor(srgbRed:0.12,green:0.36,blue:0.69,alpha:1)
        let aqua = NSColor(srgbRed:0.38,green:0.83,blue:0.88,alpha:1)
        NSGradient(starting:blue,ending:aqua)?.draw(in:tile,angle:66)
        let window = backing(CGRect(x:23,y:31,width:82,height:66),radius:9)
        NSColor(srgbRed:0.90,green:0.94,blue:0.98,alpha:1).setFill()
        window.fill()
        NSColor.white.setFill()
        NSBezierPath(roundedRect:CGRect(x:45,y:33,width:58,height:48),xRadius:7,yRadius:7).fill()
        for (index,color) in [NSColor.systemRed,.systemOrange,.systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn:CGRect(x:29+index*8,y:87,width:5,height:5)).fill()
        }
        blue.withAlphaComponent(0.28).setFill()
        for (index,width) in [29,42,36].enumerated() {
            NSBezierPath(roundedRect:CGRect(x:53,y:70-index*9,width:width,height:4),xRadius:2,yRadius:2).fill()
        }
    }

    static func icon(_ encoded:String?) -> NSImage {
        let logo = Bundle.main.url(forResource:"Twinpoint",withExtension:"icns").flatMap { NSImage(contentsOf:$0) }
        let bitmap = render(scale:2) {
            if let image = source(encoded) { NSGraphicsContext.current?.cgContext.draw(image,in:canvas) }
            else { genericWindow() }

            // The white rim and locally supplied mark are always painted
            // last. Crop the transparent padding of Resources/Icon.swift.
            let badge = CGRect(x:74,y:6,width:48,height:48)
            _ = backing(badge.insetBy(dx:-1.5,dy:-1.5),radius:12.5)
            NSBezierPath(roundedRect:badge,xRadius:11,yRadius:11).addClip()
            let margin = badge.width * 95 / 834
            logo?.draw(in:badge.insetBy(dx:-margin,dy:-margin),from:.zero,operation:.sourceOver,fraction:1)
        }
        guard let image = bitmap?.makeImage() else { return NSImage(size:canvas.size) }
        return NSImage(cgImage:image,size:canvas.size)
    }
}
