import AppKit

let path = CommandLine.arguments[1]
for base in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let pixels = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        let rect = NSRect(x: 95, y: 95, width: 834, height: 834)
        let tile = NSBezierPath(roundedRect: rect, xRadius: 190, yRadius: 190)
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0,height: -16)
        shadow.shadowBlurRadius = 24
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(srgbRed: 0.79, green: 0.9, blue: 0.86, alpha: 1), ending: NSColor(srgbRed: 0.97, green: 1, blue: 0.96, alpha: 1))!.draw(in: tile, angle: 84)
        for i in 0...1 {
            NSGraphicsContext.saveGraphicsState()
            if i == 1 { ctx.cgContext.translateBy(x:1024,y:1024); ctx.cgContext.rotate(by: .pi) }
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: 223,y: 772))
            arrow.curve(to: CGPoint(x: 261,y: 807), controlPoint1: CGPoint(x: 213,y: 803), controlPoint2: CGPoint(x: 231,y: 820))
            arrow.line(to: CGPoint(x: 676,y: 657))
            arrow.curve(to: CGPoint(x: 680,y: 616),controlPoint1:CGPoint(x:708,y:646),controlPoint2:CGPoint(x:706,y:626))
            arrow.line(to: CGPoint(x: 461,y: 540))
            arrow.line(to: CGPoint(x: 388,y: 357))
            arrow.curve(to: CGPoint(x: 345,y: 364),controlPoint1:CGPoint(x:378,y:332),controlPoint2:CGPoint(x:353,y:338))
            arrow.close()
            let tone = i == 0 ? NSColor(srgbRed: 0.02,green:0.45,blue:0.4,alpha:1) : NSColor(srgbRed:0.93,green:0.35,blue:0.19,alpha:1)
            tone.setFill()
            arrow.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path + "/icon_\(base)x\(base)\(suffix).png"))
    }
}

// Assemble the standard PNG chunks without depending on Icon Services.
func block(_ code: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(code.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var chunks = Data()
for (id, size) in [("icp4","16x16"), ("ic11","16x16@2x"), ("icp5","32x32"), ("ic12","32x32@2x"),
                   ("ic07","128x128"), ("ic13","128x128@2x"), ("ic08","256x256"), ("ic14","256x256@2x"),
                   ("ic09","512x512"), ("ic10","512x512@2x")] {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: path + "/icon_" + size + ".png"))
    chunks.append(block(id, bytes))
}
try block("icns", chunks).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
