import AppKit
import WebKit

// Start a test host and the actual portable guest binary. WebKit stands in
// for the default browser. The test contacts only local loopback addresses.
@main
class PortableTest {
    @MainActor static func run(_ path: String) async throws {
        let host=try HostRoom(ip: "127.0.0.1", name: "Studio")
        defer {host.stop()}
        var request: Message?
        var last: Message?
        host.sendUI={ m in
            if let pending=m["requests"] as? [Message] {request=pending.first}
            if m.str("t")=="cursor" {last=m}
        }
        host.start()
        let runner=Process()
        runner.executableURL=URL(fileURLWithPath:path)
        runner.arguments=["-no-open"]
        let pipe=Pipe()
        runner.standardOutput=pipe
        try runner.run()
        defer { if runner.isRunning {runner.terminate()} }
        let output=String(decoding:pipe.fileHandleForReading.availableData,as:UTF8.self)
        guard let url=URL(string:String(output.split(separator:"\n")[0])),url.host=="127.0.0.1" else {throw Problem.client}
        let conf=WKWebViewConfiguration()
        conf.preferences.inactiveSchedulingPolicy = .none
        conf.websiteDataStore = .nonPersistent()
        let browser=WKWebView(frame:NSRect(x:0,y:0,width:980,height:650),configuration:conf)
        let window=NSWindow(contentRect:browser.frame,styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView=browser
        browser.load(URLRequest(url:url))
        @MainActor func wait(_ label: String,_ condition: @MainActor () async throws -> Bool) async throws {
            for _ in 0..<90 {
                if (try? await condition())==true{print("PASS — "+label);return}
                try await Task.sleep(nanoseconds:80_000_000)
            }
            let msg=try? await browser.evaluateJavaScript("JSON.stringify({toast:document.querySelector('#toast')?.textContent,room:document.querySelector('#room')?.hidden,cardCount:document.querySelectorAll('.card').length,events:window.testEvents,error:window.testError})")
            print("Connected members",host.members.count)
            print("FAIL — "+label, msg as? String ?? "No message")
            throw Problem.client
        }
        @MainActor func js(_ expr:String)async throws -> Bool{
            try await browser.evaluateJavaScript(expr) as? Bool == true
        }
        try await wait("guest start") {try await js("typeof window.receive==='function' && !document.querySelector('#home').hidden")}
        _=try await js("""
            window.testEvents=[];window.testError=null;
            const uiReceive=window.receive;
            window.receive=m=>{window.testEvents.push(m.t);try{uiReceive(m)}catch(e){window.testError=e.message;throw e}};true
            """)
        let ticket=host.invitation!
        let wrong=Invitation(ip:ticket.ip,port:ticket.port,pin:randomBytes(32).token,secret:ticket.secret)
        @MainActor func join(_ ticket:Invitation) async throws{
            browser.callAsyncJavaScript("""
             document.querySelector('#name').value='Guest';
             document.querySelector('#code').value=ticket;
             document.querySelector('#start').click()
             """,arguments:["ticket":ticket.text],in:nil,in:.page,completionHandler:nil)
        }
        try await join(wrong)
        try await wait("wrong pin rejected"){try await js("!document.querySelector('#home').hidden && document.querySelector('#toast').textContent.includes('network')")}
        guard request == nil else {throw Problem.client}
        try await join(ticket)
        try await wait("waiting for host approval"){
            guard let request else{return false}
            return try await js("document.querySelector('#verify').textContent === '"+request.str("code")+"'")
        }
        host.admit(request!.num("id"))
        try await wait("initial board over TLS"){try await js("document.querySelectorAll('.card').length===2")}
        _=try await js("window.sendPacket({t:'cursor',x:.41,y:.23,epoch:1});window.sendPacket({t:'add',text:'hello',x:.2,y:.4,epoch:1})")
        try await wait("portable edits and cursor"){
            guard host.board.notes.count==3,last?.point==[0.41,0.23] else {return false}
            return try await js("document.querySelectorAll('.card').length===3")
        }
        host.surface("Demo")
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:8,pixelsHigh:8,bitsPerSample:8,samplesPerPixel:3,
                                hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        host.frame(rep.representation(using:.jpeg,properties:[:])!)
        try await wait("frame delivered"){try await js("document.getElementById('video').naturalWidth===8")}
        host.surface("")
        try await wait("stream ended"){try await js("!document.getElementById('video').hasAttribute('src')")}
        var input=[Message]()
        host.onVirtualInput={input.append($0)}
        host.surface("Linux desk",aspect:1.6,virtual:"desk")
        host.frame(rep.representation(using:.jpeg,properties:[:])!)
        try await wait("virtual desk in browser"){try await js("!document.querySelector('#vmBar').hidden && !document.querySelector('#video').hidden")}
        _=try await js("""
        (() => {
           const s=document.querySelector('#stage'),r=s.getBoundingClientRect();
           s.setPointerCapture=()=>{};
           for(const kind of ['pointerdown','pointermove','pointerup'])s.dispatchEvent(new PointerEvent(kind,{clientX:r.left+r.width*(kind==='pointerdown'?.41:.62),clientY:r.top+r.height*.34,pointerId:1}));
           window.dispatchEvent(new KeyboardEvent('keydown',{key:'A',bubbles:true,cancelable:true}));
        })()
        """)
        try await wait("browser click, drag, release and type"){
            input.map{$0.str("op")}==["down","move","up","key"] && input.last?.str("text")=="A"
        }
        host.surface("")
        try await wait("virtual desk closed"){try await js("document.getElementById('vmBar').hidden && document.querySelectorAll('.card').length===3")}
        _=try await js("document.querySelector('#leave').click()")
        try await wait("disconnection"){host.members.count==1}
        for i in 1...4 {
            try await join(ticket)
            try await wait("new request \(i)"){request != nil}
            host.admit(request!.num("id"))
            try await wait("restored quiet board \(i)"){try await js("document.querySelectorAll('.card').length===3")}
            _=try await js("document.querySelector('#leave').click()")
            try await wait("disconnect \(i)"){host.members.count==1}
        }
        _=try await js("document.querySelector('#demo').nextElementSibling.click()")
        try await wait("exit"){!runner.isRunning}
        print("PORTABLE TESTS PASSED")
    }
    enum Problem: Error {case client}
    @MainActor static func main() {
        let app=NSApplication.shared
        Task { @MainActor in
            do{try await run(CommandLine.arguments[1]);exit(0)}
            catch{print("TEST ERROR",error);exit(1)}
        }
        app.run()
    }
}
