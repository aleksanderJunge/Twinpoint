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
    require(out.count == 2 && !feed.accepts(7,frame:1,latest:3,now:ProcessInfo.processInfo.systemUptime),
            "Wrong frame acknowledgement ignored")
    feed.acknowledge(7,1)
    require(out.count == 3 && out[2].number == 3 && out[2].version == 5,"Only the latest queued update is sent")
    feed.acknowledge(9,1)
    feed.acknowledge(7,3)
    feed.forget(7,pause:true)
    offer(a,4)
    require(out.count == 3 && !feed.accepts(7,frame:3,latest:3,now:ProcessInfo.processInfo.systemUptime),
            "Paused feed drops images and prior input context")
    feed.forget(7)
    offer(a,5,size:1_800_000)
    offer(b,2,size:1_800_000)
    require(out.count == 4,"Large image budget")
    feed.acknowledge(7,5)
    require(out.count == 5 && out.last?.surface == 9,"Large images drain fairly")

    // Synthetic uptime exercises both a high frame rate and a slow or
    // delayed recipient without relying on the machine's display speed.
    let live = WindowFeed { _ in }
    func refresh(_ number: Int, _ at: TimeInterval) {
        live.offer(ImagePacket(surface:a,number:number,jpeg:Data(repeating:0,count:8))!,now:at)
    }
    refresh(1,0)
    live.acknowledge(7,1)
    require(live.accepts(7,frame:1,latest:1,now:120),"An acknowledged still image remains current")
    for n in 2...45 { refresh(n,120+Double(n-2)/60) }
    require(live.accepts(7,frame:1,latest:45,now:120.8),"A burst of frames does not block current input")
    require(!live.accepts(7,frame:45,latest:45,now:120.8),"Unacknowledged newer image refused")
    require(!live.accepts(7,frame:1,latest:45,now:121.51),"Changing frames cannot keep an old view alive")
    live.acknowledge(7,2)
    require(!live.accepts(7,frame:2,latest:45,now:122),"A delayed acknowledgement cannot revive a stale view")
    live.acknowledge(7,45)
    require(live.accepts(7,frame:45,latest:45,now:122),"Newest displayed frame restores input")
    refresh(46,122.1)
    require(!live.accepts(7,frame:45,latest:46,now:124),"A single unseen change also expires an old view")
    live.forget(7)
    live.acknowledge(7,46)
    require(!live.accepts(7,frame:46,latest:46,now:124),"A geometry reset invalidates late acknowledgements")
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

func pipelineChecks() {
    let s=Surface(id:1,version:1,title:"Motion",size:CGSize(width:420,height:300),interactive:true)
    var sent=[Int]()
    let feed=WindowFeed { sent.append(ImagePacket($0)!.number) }
    func offer(_ n:Int,_ time:TimeInterval,_ size:Int=512) {
        feed.offer(ImagePacket(surface:s,number:n,jpeg:Data(repeating:0,count:size))!,now:time)
    }
    func ack(_ n:Int,_ time:TimeInterval) { feed.acknowledge(1,n,pipeline:true,now:time) }
    offer(1,0); offer(2,0.04)
    require(sent==[1],"Use one frame until a viewer confirms pipeline support")
    ack(1,0.08); offer(3,0.09); offer(4,0.13); offer(5,0.17)
    require(sent==[1,2,3],"At most two small frames can be in flight")
    ack(3,0.18)
    require(sent.count==3 && !feed.accepts(1,frame:3,latest:5,now:0.18),
            "Out-of-order acknowledgements cannot enable clicks or release credit")
    ack(2,0.19)
    require(sent==[1,2,3,5] && feed.accepts(1,frame:2,latest:5,now:0.19),
            "Pipelining keeps only the newest queued image")
    ack(3,0.21)
    require(!feed.accepts(1,frame:2,latest:5,now:0.21) && !feed.accepts(1,frame:3,latest:5,now:1.7),
            "Neither an earlier ACK nor a stale second frame authorizes input")
    ack(5,0.53)
    offer(6,0.54); offer(7,0.58)
    require(sent.last==6,"High latency backs off to a single frame")
    ack(6,0.61); offer(8,0.62)
    require(sent.suffix(2)==[7,8],"Low latency restores two-frame delivery")
    feed.forget(1,pause:true)
    ack(7,0.66); ack(8,0.67)
    require(!feed.accepts(1,frame:8,latest:8,now:0.69),"Pause discards both in-flight frames")
    feed.forget(1)
    offer(9,0.7); ack(9,0.74)
    offer(10,0.75,800_000); offer(11,0.79)
    require(sent.last==10,"Large pictures cannot build a second-frame backlog")
    ack(10,0.81)
    require(sent.last==11,"A queued final picture drains after a large frame")
}
