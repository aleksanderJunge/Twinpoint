import AppKit
import ScreenCaptureKit

// This optional integration test creates its own colored window. No general
// screen enumeration, remote address, Accessibility or control requests.
@main
class StreamTest {
    @MainActor static func run() async throws {
        let window = NSWindow(contentRect:NSRect(x:125,y:145,width:245,height:160), styleMask:[.titled], backing:.buffered, defer:false)
        window.isReleasedWhenClosed=false
        window.title="Twinpoint color check"
        window.backgroundColor=NSColor.systemRed
        window.orderBack(nil)
        defer {window.close()}
        let host=try HostRoom(ip:"127.0.0.1",name:"Tester",demo:true)
        defer {host.stop()}
        host.start()
        for _ in 0..<45 {
            if host.running{break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        guard let room=host.invitation else{throw Failure.host}
        let guest=GuestRoom(invite:room,name:"Loopback")
        defer {guest.stop()}
        var ready=false,back=false,sawWindow=false
        var colors=[String]()
        var sizes=[Int]()
        guest.sendUI={ m in
            switch m.str("t") {
            case "state":
                ready=true
                if m.str("live")=="Color test"{sawWindow=true}
                if sawWindow && m.str("live").isEmpty{back=true}
            case "frame":
                guest.event(["t":"ack","id":m.num("id")])
                guard let data=Data(base64Encoded:m.str("image")),
                      let rep=NSBitmapImageRep(data:data),
                      let rgb=rep.colorAt(x:rep.pixelsWide/2,y:rep.pixelsHigh/2)?.usingColorSpace(.sRGB) else{return}
                sizes.append(rep.pixelsWide)
                let color=rgb.redComponent>0.68 && rgb.blueComponent<0.48 ? "red" :
                          rgb.blueComponent>0.68 && rgb.redComponent<0.48 ? "blue" : "unknown"
                colors.append(color)
                print("Frame",rep.pixelsWide,rep.pixelsHigh,color)
            default:break
            }
        }
        guest.start()
        for _ in 0..<50{
            if ready{break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        guard ready else {throw Failure.guest}
        let shareable=try await SCShareableContent.currentProcess
        guard let own=shareable.windows.first(where:{$0.windowID==CGWindowID(window.windowNumber) && $0.owningApplication?.processID==getpid()}) else {
            throw Failure.noWindow
        }
        let capture=Capture()
        capture.host=host
        capture.notify={print($0)}
        defer {capture.stop()}
        guard capture.testOwnWindow(own) else {throw Failure.filter}
        for _ in 0..<50{
            if colors.contains("red"){break}
            try await Task.sleep(nanoseconds:60_000_000)
        }
        guard colors.contains("red") else{throw Failure.firstFrame}
        window.backgroundColor=NSColor.systemBlue
        window.contentView?.needsDisplay=true
        for _ in 0..<40{
            if colors.contains("blue"){break}
            try await Task.sleep(nanoseconds:60_000_000)
        }
        guard colors.contains("blue") else{throw Failure.secondFrame}
        window.setContentSize(NSSize(width:350,height:220))
        for _ in 0..<40{
            if sizes.last != sizes.first{break}
            try await Task.sleep(nanoseconds:75_000_000)
        }
        guard sizes.last != sizes.first else {throw Failure.resize}
        capture.stop()
        for _ in 0..<20{
            if back{break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        guard back else{throw Failure.board}
        print("PASS — native window capture, changed live frame, resize and stop through TLS")
    }
    enum Failure:Error {case host, guest, noWindow, filter, firstFrame,secondFrame,resize,board}
    @MainActor static func main(){
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task{ @MainActor in
            do{try await run();exit(0)}
            catch{print("Stream test",error);exit(1)}
        }
        app.run()
    }
}
