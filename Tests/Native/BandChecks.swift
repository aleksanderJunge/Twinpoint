import AppKit
import CoreImage
import CoreVideo

// Synthetic BGRA buffers in the same layout as capture, no screen access.
// Put a small edit above the middle to catch flipped coordinates.
@MainActor func bandChecks() async {
    let w=897, h=640
    var allocated:CVPixelBuffer?
    guard CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,nil,&allocated)==kCVReturnSuccess,
          let buffer=allocated else { require(false,"Fixture pixel buffer"); return }
    func fill(_ range:Range<Int>,edit:Bool) {
        CVPixelBufferLockBaseAddress(buffer,[])
        defer { CVPixelBufferUnlockBaseAddress(buffer,[]) }
        let base=CVPixelBufferGetBaseAddress(buffer)!
        for y in range {
            let row=base.advanced(by:y*CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to:UInt32.self)
            for x in 0..<w {
                row[x]=edit && (40...160).contains(x) ? 0xffe22010 :
                    ((x/15 + y/14)%2 == 0 ? 0xfff4f6f8 : 0xff4466bb)
            }
        }
    }
    let context=CIContext(options:[.cacheIntermediates:false])
    let colors=CGColorSpace(name:CGColorSpace.sRGB)!
    let changes=ChangedRows()
    let key=CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
    func full()->Data { context.jpegRepresentation(of:CIImage(cvPixelBuffer:buffer),colorSpace:colors,options:[key:0.8])! }
    let s=Surface(id:1,version:1,title:"Test",size:CGSize(width:w,height:h),interactive:true)
    func frame(_ n:Int,_ data:Data)->ImagePacket { ImagePacket(surface:s,number:n,jpeg:data)! }
    fill(0..<h,edit:false)
    require(changes.compare(buffer)==nil,"First capture always produces a complete image")
    let a=frame(1,full())
    let original=Picture.decode(a)!
    fill(100..<116,edit:true)
    let complete=full()
    let b=frame(2,complete)
    guard let rows=changes.compare(buffer),
          let band=ChangedRows.encode(rows,in:CIImage(cvPixelBuffer:buffer),context:context,colors:colors)
    else { require(false,"Encode a small region"); return }
    require(rows == 80..<144 && band.jpeg.count<b.bytes.count/3,"Small edit uses a bounded, aligned strip")
    let patch=frame(2,band.payload)
    guard let shown=Picture.decode(patch,previous:original,number:1) else {
        require(false,"Decode the changed rows"); return
    }
    func rgb(_ image:CGImage,_ y:Int)->[Int] {
        var bytes=[UInt8](repeating:0,count:4)
        bytes.withUnsafeMutableBytes { ptr in
            let pixel=CGContext(data:ptr.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                                space:colors,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            pixel.draw(image.cropping(to:CGRect(x:100,y:y,width:1,height:1))!,in:CGRect(x:0,y:0,width:1,height:1))
        }
        return bytes.prefix(3).map(Int.init)
    }
    let color=rgb(shown,107)
    require(shown.width==w && shown.height==h && color[0]>190 && color[1]<70 &&
            rgb(shown,h-107)==rgb(original,h-107) && rgb(shown,11)==rgb(original,11),
            "The viewer updates the correct top-origin rows and keeps the other pixels")
    print("Small edit payload: \(patch.bytes.count) bytes instead of \(b.bytes.count)")
    require(Picture.decode(patch)==nil && Picture.decode(patch,previous:original,number:2)==nil,
            "An incremental update needs its exact predecessor")
    let clipped=PictureBand(top:624,height:h,jpeg:band.jpeg)!
    require(Picture.decode(frame(2,clipped.payload),previous:original,number:1)==nil &&
            PictureBand(Data("TPB1".utf8))==nil,"Reject clipped and truncated incremental images")
    var sent=[Data]()
    let feed=WindowFeed { sent.append($0) }
    feed.offer(a)
    feed.acknowledge(1,1,bands:true)
    feed.offer(b,band:patch)
    require(sent.last==patch.bytes,"A negotiated viewer receives the small update")
    feed.offer(frame(3,complete))
    feed.offer(frame(4,complete),band:frame(4,band.payload))
    feed.acknowledge(1,2,bands:true)
    require(sent.last==frame(4,complete).bytes,"Skipping an edit forces a complete frame")
    feed.forget(1)
    feed.offer(a)
    feed.acknowledge(1,1)
    feed.offer(b,band:patch)
    require(sent.last==b.bytes,"An older peer receives ordinary JPEGs")
    #if OFFSCREEN_TEST
    let viewer=RemoteWindow(s,host:"Fixture",offset:0)
    defer { viewer.finish() }
    var messages=[Message](), invalid=false
    viewer.send={ messages.append($0) }
    viewer.access(true,grant:1)
    func put(_ value:ImagePacket) { viewer.decode(value) { invalid=true } }
    func seen()->[Int] { messages.filter { $0.str("t")=="seen" }.map { $0.num("n") } }
    put(a)
    put(patch)
    await waitFor("Pipelined images are decoded and acknowledged in order") { seen()==[1,2] }
    require(!invalid && !viewer.window.isVisible,"The next strip uses the just-decoded base without activating the viewer")
    let p=CGPoint(x:0.42,y:0.51)
    func token()->Int {
        click(viewer,p)
        return messages.last?.num("click") ?? -1
    }
    let first=token()
    viewer.view.confirmClick(first+1)
    require(first>0 && !viewer.view.showingClick,"Only the corresponding click receipt can draw a ring")
    viewer.view.confirmClick(first)
    require(viewer.view.showingClick,"A matching release is acknowledged inside the copy")
    let second=token()
    viewer.access(false,grant:2)
    viewer.view.confirmClick(second)
    require(!viewer.view.showingClick,"Revocation clears pending and displayed click receipts")
    viewer.access(true,grant:3)
    let third=token()
    viewer.view.confirmClick(third)
    await waitFor("The click acknowledgement disappears automatically") { !viewer.view.showingClick }
    viewer.view.confirmClick(third)
    require(!viewer.view.showingClick,"A duplicate receipt cannot reappear")
    put(frame(3,complete))
    put(frame(4,band.payload))
    viewer.windowDidMiniaturize(Notification(name:NSWindow.didMiniaturizeNotification))
    viewer.windowDidDeminiaturize(Notification(name:NSWindow.didDeminiaturizeNotification))
    put(frame(4,band.payload))
    put(frame(5,complete))
    await waitFor("Restoring a copy discards in-flight pictures and restarts with a complete image") {
        seen()==[1,2,5] && viewer.frameID==5 && !invalid
    }
    put(frame(6,complete))
    put(frame(7,band.payload))
    let resized=Surface(id:s.id,version:2,title:s.title,size:CGSize(width:w+4,height:h),interactive:true)
    viewer.change(resized)
    put(frame(8,complete))
    put(ImagePacket(surface:resized,number:9,jpeg:complete)!)
    await waitFor("A geometry change invalidates both decodes and ignores late packets") {
        seen()==[1,2,5,9] && messages.last?.num("v")==2 && !invalid
    }
    #endif
    fill(0..<h,edit:true)
    require(changes.compare(buffer)==nil,"Large changes bypass strip encoding")
    changes.reset()
    require(changes.compare(buffer)==nil,"A reset never reuses a previous image")
}

#if OFFSCREEN_TEST
@MainActor func checkBandDelivery(_ hub:WindowHub,_ peer:InputPeer,_ actor:Int,_ id:Int,
                                  _ first:CGImage,_ second:CGImage) async throws {
    let context=CIContext(options:[.cacheIntermediates:false])
    let colors=CGColorSpace(name:CGColorSpace.sRGB)!
    let changes=ChangedRows()
    func encode(_ image:CGImage) -> (Data,PictureBand?) {
        var allocated:CVPixelBuffer?
        _=CVPixelBufferCreate(nil,image.width,image.height,kCVPixelFormatType_32BGRA,nil,&allocated)
        let buffer=allocated!
        context.render(CIImage(cgImage:image),to:buffer)
        let frame=CIImage(cvPixelBuffer:buffer)
        let band=changes.compare(buffer).flatMap { ChangedRows.encode($0,in:frame,context:context,colors:colors) }
        let key=CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        return (context.jpegRepresentation(of:frame,colorSpace:colors,options:[key:0.8])!,band)
    }
    let (full,_)=encode(first)
    let (other,b)=encode(second)
    let (_,a)=encode(first)
    require(a != nil && b != nil,"The rendered text edit is confined to a narrow region")
    hub.picture(id,jpeg:full)
    await waitFor("Complete picture seeds partial updates") { peer.lastFrame==63 }
    let start=hub.delivery(actor)!
    for i in 1...4 {
        let even=i%2==0
        hub.picture(id,jpeg:even ? full:other,band:even ? a:b)
        await waitFor("Viewer decodes incremental picture \(i)") { peer.lastFrame==63+i }
    }
    let sent=hub.delivery(actor)!
    print("Four text edits: \(sent.bytes-start.bytes) bytes vs \(2*(full.count+other.count+2*ImagePacket.header)) full")
}
#endif
