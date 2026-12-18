import AppKit

@MainActor func dockArtChecks() {
    let source = NSImage(size:CGSize(width:128,height:128),flipped:false) { _ in
        NSColor(srgbRed:0.12,green:0.18,blue:0.74,alpha:1).setFill()
        NSBezierPath(roundedRect:CGRect(x:12,y:12,width:104,height:104),xRadius:23,yRadius:23).fill()
        NSColor(srgbRed:0.96,green:0.33,blue:0.21,alpha:1).setFill()
        NSBezierPath(ovalIn:CGRect(x:22,y:67,width:52,height:40)).fill()
        return true
    }
    guard let encoded = DockArtwork.encode(source), let raw = Data(base64Encoded:encoded) else {
        require(false,"Encode the source artwork")
        return
    }
    require(raw.count == 65_536 && DockArtwork.valid(encoded) == encoded,"Dock artwork is fixed-size RGBA")
    let bad = String(encoded.dropLast(4)) + "AB=="
    require(DockArtwork.encode(nil) == nil && DockArtwork.valid(nil) == nil &&
            DockArtwork.valid(encoded+"A") == nil && DockArtwork.valid("!") == nil &&
            DockArtwork.valid(bad) == nil,"Reject oversized, incomplete and noncanonical icon payloads")

    let tile = DockArtwork.icon(encoded)
    let fallback = DockArtwork.icon(bad)
    guard let result = DockArtwork.encode(tile).flatMap({ Data(base64Encoded:$0) }),
          let generic = DockArtwork.encode(fallback).flatMap({ Data(base64Encoded:$0) }) else {
        require(false,"Render both Dock tiles")
        return
    }
    func pixel(_ x:Int, _ y:Int) -> Int { (y*128+x)*4 }
    let top = pixel(48,40), bottom = pixel(48,90)
    require(result[top] > 210 && result[top+2] < 90 && result[bottom+2] > 155 && result[bottom] < 65,
            "The source image keeps its orientation and colours")
    let arrow = pixel(90,90)
    require(result[arrow] < 70 && result[arrow+1] > 85 && result[arrow+2] < 145 &&
            result[arrow...arrow+3] == generic[arrow...arrow+3],"The local Twinpoint badge covers both lower-right corners")
    require(generic[top...top+3] != result[top...top+3] && generic[top+3] == 255,
            "Malformed artwork falls back to a visible window")
    for (name,image) in [("dock-preview",tile),("dock-fallback",fallback)] {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:tiff),
              let png = bitmap.representation(using:.png,properties:[:]) else {
            require(false,"Encode Dock preview")
            return
        }
        do { try png.write(to:URL(fileURLWithPath:name+".png")) }
        catch { require(false,"Write Dock preview (\(error))") }
    }
}
