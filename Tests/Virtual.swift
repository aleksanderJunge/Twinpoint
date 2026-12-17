import Foundation
import AppKit

// A physical Linux guest, a Swift host and a TLS client. In this test the
// launched .py file is the sample from Examples, not a built-in program.
@main
struct VirtualChecks {
    enum Failed:Error {case connection, timeout, output}
    @MainActor static func run()async throws {
        let path=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let file=URL(fileURLWithPath:CommandLine.arguments[2])
        let dest=URL(fileURLWithPath:CommandLine.arguments[3],isDirectory:true)
        let program=try Data(contentsOf:file)
        let host=try HostRoom(ip:"127.0.0.1",name:"Local",demo:true)
        defer{host.stop()}
        host.start()
        @MainActor func wait(_ label:String,_ test:()->Bool)async throws{
            for _ in 0..<200 {
                if test(){print("PASS —",label);return}
                try await Task.sleep(nanoseconds:60_000_000)
            }
            print("FAIL —",label)
            throw Failed.timeout
        }
        try await wait("listener"){host.invitation != nil}
        let guest=GuestRoom(invite:host.invitation!,name:"Remote")
        defer{guest.stop()}
        var epoch = -1
        var frame:Data?
        var count=0
        var seen=[Message]()
        guest.sendUI={ [weak guest] m in
            if m.str("t")=="state"{epoch=m.num("epoch")}
            if m.str("t")=="frame"{
                frame=Data(base64Encoded:m.str("image"))
                count+=1
                guest?.event(["t":"ack","id":m.num("id")])
            }
        }
        guest.start()
        try await wait("guest entered"){epoch>0}
        let desk=VirtualDesk(mode:"python",folder:path,program:program)
        defer{desk.stop()}
        desk.log={FileHandle.standardOutput.write($0)}
        desk.onFrame={ [weak host] data in host?.frame(data) }
        desk.onEnd={r in print("VM stopped",r)}
        host.onVirtualInput={ [weak desk] m in seen.append(m);desk?.input(m) }
        host.surface("Swatches",aspect:1.6,virtual:"python")
        try desk.start()
        func color(_ x:Int,_ y:Int)->[Int]{
            guard let frame,let bitmap=NSBitmapImageRep(data:frame) else{return []}
            var rgb=[Int](repeating:0,count:5)
            bitmap.getPixel(&rgb,atX:x,y:y)
            return Array(rgb.prefix(3))
        }
        func matches(_ x:Int,_ wanted:[Int])->Bool{
            let c=color(x,270)
            return c.count==3 && zip(c,wanted).allSatisfy{abs($0-$1)<9}
        }
        func snap(_ name:String)throws{
            try frame?.write(to:dest.appendingPathComponent(name+".jpg"))
        }
        try await wait("host-selected Python program started"){matches(100,[13,135,121]) && matches(660,[240,112,58])}
        try snap("initial")
        func action(_ local:Bool,_ op:String,_ x:Double=0,_ y:Double=0,_ arg:Message=[:]){
            var packet:Message=["t":"vm","epoch":epoch,"op":op,"x":x/1152,"y":y/720,"s":local ? 1:0]
            for (k,v) in arg {packet[k]=v}
            if local{host.local(packet)}else{guest.event(packet)}
        }
        func click(_ local:Bool,_ x:Double,_ y:Double){action(local,"down",x,y);action(local,"up",x,y)}
        guest.event(["t":"virtual","mode":"desk"])
        action(false,"quit")
        action(false,"key",0,0,["k":"Super_L"])
        action(false,"down",1900,70)
        guest.event(["t":"vm","op":"key","epoch":epoch-1,"text":"stale"])
        click(true,330,181);click(false,880,181)
        action(true,"key",0,0,["k":"All"]);action(false,"key",0,0,["k":"All"])
        for (a,b) in zip("Glades","Citrus"){
            action(true,"key",0,0,["text":String(a)])
            action(false,"key",0,0,["text":String(b)])
        }
        try await wait("two independent keyboards"){seen.count>=18}
        guard seen.count==18,seen.filter({$0.num("s")==0}).map({$0.str("text")}).joined()=="Glades",
              seen.filter({$0.num("s")==1}).map({$0.str("text")}).joined()=="Citrus" else{throw Failed.output}
        print("PASS — seat spoofing, stale inputs, invalid coordinates and VM commands rejected")
        try await Task.sleep(nanoseconds:450_000_000)
        try snap("typed")
        action(true,"down",178,424);action(false,"down",848,480)
        try await wait("two overlapping drag starts"){seen.count>=20}
        action(true,"move",385,424);action(false,"move",763,480)
        try await wait("both slider values changed on screen"){
            let c=color(100,270),d=color(660,270)
            return c.count==3 && d.count==3 && c[0]>170 && d[1]<65 && c[1]>120 && d[0]>230
        }
        try snap("sliders")
        action(true,"up",385,424);action(false,"up",763,480)
        click(true,420,619);click(false,983,619)
        try await wait("two buttons invoked"){matches(100,[13,135,121]) && matches(660,[240,112,58])}
        click(true,180,619);click(false,726,619)
        try await wait("both inversions match expected colors"){matches(100,[242,120,134]) && matches(660,[15,143,197])}
        try snap("buttons")
        guard let export=desk.snapshot(),let rep=NSBitmapImageRep(data:export),
              rep.pixelsWide==1152,rep.pixelsHigh==720 else{throw Failed.output}
        try export.write(to:dest.appendingPathComponent("saved.png"))
        print("PASS — exported a full 1152 × 720 PNG")
        guest.stop()
        try await wait("disconnect clears seat"){seen.last?.str("op")=="reset" && seen.last?.num("s")==1}
        desk.stop()
        host.surface("")
        print("VM TESTS PASSED —",count,"frames delivered to guest")
    }
    @MainActor static func main(){
        Task{ @MainActor in
            do{try await run();exit(0)}catch{print(error);exit(1)}
        }
        RunLoop.main.run()
    }
}
