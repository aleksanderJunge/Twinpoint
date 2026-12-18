import Foundation

func frameChecks() {
    let expected = CGSize(width:1520,height:894)
    require(CaptureSize.fits(CGSize(width:1520,height:898),requested:expected),"Border settle keeps the capture live")
    require(!CaptureSize.fits(CGSize(width:1520,height:956),requested:expected),"Earlier window geometry rejected")
    require(!CaptureSize.fits(CGSize(width:100,height:104),requested:CGSize(width:100,height:100)),"Border tolerance scales down for small windows")
    let a = Surface(id:7,version:5,title:"One",size:CGSize(width:400,height:300),interactive:true)
    let b = Surface(id:9,version:1,title:"Two",size:CGSize(width:410,height:500),interactive:true)
    var out = [ImagePacket]()
    let feed = WindowFeed { out.append(ImagePacket($0)!) }
    func offer(_ s: Surface, _ n: Int, size: Int = 180) {
        feed.offer(ImagePacket(surface:s,number:n,jpeg:Data(repeating:1,count:size))!)
    }
    offer(a,1)
    offer(a,2)
    offer(a,3)
    offer(b,1)
    require(out.map(\.surface) == [7,9],"One stalled window cannot overwrite another")
    feed.acknowledge(7,99)
    require(out.count == 2 && feed.visible[7] == nil,"Wrong frame acknowledgement ignored")
    feed.acknowledge(7,1)
    require(out.count == 3 && out[2].number == 3 && out[2].version == 5,"Only the latest queued update is sent")
    feed.acknowledge(9,1)
    feed.acknowledge(7,3)
    feed.forget(7,pause:true)
    offer(a,4)
    require(out.count == 3 && feed.visible[7] == nil,"Paused feed drops images and prior input context")
    feed.forget(7)
    offer(a,5,size:1_800_000)
    offer(b,2,size:1_800_000)
    require(out.count == 4,"Large image budget")
    feed.acknowledge(7,5)
    require(out.count == 5 && out.last?.surface == 9,"Large images drain fairly")
    require(ImagePacket(Data()) == nil && ImagePacket(Data(repeating:0,count:300)) == nil,"Bad image header rejected")
    require(Picture.decode(out.first!) == nil,"Invalid image content rejected")
    require(Surface.parse(a.packet) == a,"Window descriptor round trip")
    var p = a.packet; p["height"] = -100
    require(Surface.parse(p) == nil,"Unsafe geometry rejected")
    require(PlainText.valid("a\r\nb") == "a\nb" && PlainText.valid("a\u{0}b") == nil &&
            PlainText.valid(String(repeating:"e",count:4097)) == nil,"Plain-text controls and size limit")
    require(TextChange.plan(.text("x\ny"), selected:NSRange(location:0,length:0),in:"x",multiline:false) == nil,"Single-line paste cannot submit")
    for value in ["twinpoint3-test","twinpoint3r-test","twinpoint://test"] {
        require(NativeTicket.read(NativeTicket.export(value)) == value,"Versioned invitation")
    }
    require(NativeTicket.read("twinpoint3-obsolete").isEmpty,"Older guest invite rejected")
}
