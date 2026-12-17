import AppKit
import WebKit
import ScreenCaptureKit

// Compiled into the UI test target only. No OS input, window picker, actual
// clipboard access, or user applications participate. Both peers use loopback.
func renderTests(_ coordinator: Coordinator) {
    Task { @MainActor in
        guard let desktop = coordinator.primary else { exit(2) }
        let web = desktop.webView
        func delay(_ ms: UInt64 = 240) async {
            try? await Task.sleep(nanoseconds: ms*1_000_000)
        }
        @MainActor func js(_ code: String, _ w: WKWebView? = nil) async throws -> String {
            let result = try await (w ?? web).evaluateJavaScript("(() => {"+code+"})()")
            return result as? String ?? ""
        }
        @MainActor func expect(_ test: String, _ label: String, _ w: WKWebView? = nil) async throws {
            for _ in 0..<160 {
                if try await js("return ("+test+")?'ok':'no'",w) == "ok" {
                    print("PASS — " + label)
                    return
                }
                await delay(80)
            }
            print("FAIL — "+label)
            exit(1)
        }
        @MainActor func snapshot(_ name: String, _ w: WKWebView? = nil) async throws {
            await delay()
            let target = w ?? web
            let settings = WKSnapshotConfiguration()
            settings.snapshotWidth = NSNumber(value: target.bounds.width / (target.window?.backingScaleFactor ?? 1))
            let img = try await target.takeSnapshot(configuration: settings)
            guard let rep = NSBitmapImageRep(data: img.tiffRepresentation!),
                  let png = rep.representation(using: .png, properties: [:]) else { exit(2) }
            try png.write(to: URL(fileURLWithPath: name+".png"))
        }
        do {
            await delay(1300)
            let state = try await js("return document.readyState+' '+typeof window.receive")
            print(state, desktop.loaded)
            try await expect("!document.querySelector('#home').hidden","home and native bridge")
            _ = try await js("window.receive({t:'initial',native:true,vmAvailable:true,networks:[{label:'Local network',ip:'192.168.1.21',device:'en0'},{label:'This Mac only',ip:'127.0.0.1',device:'lo0'}]})")
            try await snapshot("home")
            _ = try await js("document.getElementById('joinTab').click()")
            try await snapshot("join")
            _ = try await js("document.getElementById('hostTab').click();document.getElementById('network').value='127.0.0.1';document.getElementById('start').click()")
            try await expect("document.querySelectorAll('.card').length===2","host session")
            _ = try await js("document.getElementById('invite').click()")
            try await snapshot("invite")
            _ = try await js("document.getElementById('dismiss').click()")
            guard let invite = desktop.host?.invitation else { exit(3) }
            coordinator.openCompanion(invite)
            guard let guest = coordinator.companion else { exit(3) }
            let gw = guest.webView
            try await expect("!document.getElementById('request').hidden","admission prompt")
            try await snapshot("request")
            _ = try await js("document.getElementById('accept').click()")
            try await expect("document.querySelectorAll('.card').length===2","guest snapshot",gw)
            try await snapshot("small",gw)
            _ = try await js("document.querySelector('[data-tool=note].tool').click();const a=document.getElementById('stage'),r=a.getBoundingClientRect();a.dispatchEvent(new PointerEvent('pointerdown',{clientX:r.left+r.width*.5,clientY:r.top+r.height*.78}));")
            try await expect("!!document.querySelector('textarea')","new note editor")
            _ = try await js("let a=document.querySelector('textarea');a.value='Try drawing together';a.dispatchEvent(new Event('input'));")
            try await snapshot("editor")
            _ = try await js("document.querySelector('#content .primary').click()")
            try await expect("document.querySelectorAll('.card').length===3","new note replication",gw)
            _ = try await js("document.querySelector('#people').click()")
            try await snapshot("people")
            _ = try await js("document.getElementById('dismiss').click()")
            guest.guest?.event(["t":"cursor","epoch":1,"x":0.68,"y":0.62])
            guest.guest?.event(["t":"ink","epoch":1,"p":[[0.46,0.23],[0.47,0.2],[0.49,0.19],[0.51,0.2],[0.54,0.23]],"start":true])
            try await expect("document.querySelector('#pointers .cursor b')?.textContent==='Sam'","named guest cursor")
            try await snapshot("collaboration")
            let config = Capture.config(CGSize(width: 2560, height: 1440))
            guard !config.capturesAudio, !config.captureMicrophone, !config.includeChildWindows,
                  !config.showsCursor, config.width <= 1600, config.height <= 1100 else { exit(4) }
            _ = try await js("window.receive({t:'apps',apps:[{name:'Example',pid:10001}]})")
            try await expect("document.querySelectorAll('#appList .app').length===1","app chooser")
            _ = try await js("document.getElementById('closeTray').click()")
            let rep = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: "home.png")))!
            let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])!
            desktop.host?.surface("Example", aspect: Double(rep.pixelsWide)/Double(rep.pixelsHigh))
            desktop.host?.frame(jpeg)
            try await expect("document.getElementById('video').naturalWidth>0 && !document.getElementById('video').hidden", "JPEG display",gw)
            desktop.host?.frame(jpeg)
            desktop.host?.setControl(desktop.host?.members.values.first(where: { $0.id != 0 })?.id)
            try await expect("!document.querySelector('.tool[data-tool=press]').hidden","temporary hand tool",gw)
            try await snapshot("shared",gw)
            _ = try await js("document.getElementById('revoke').click()")
            try await expect("document.querySelector('.tool[data-tool=press]').hidden","press access revoked",gw)
            _ = try await js("document.getElementById('stop').click()")
            try await expect("document.querySelectorAll('.card').length===3 && !document.getElementById('video').hasAttribute('src')","board and frame cleanup",gw)
            if VirtualDesk.bundled != nil {
                desktop.window.setFrame(NSRect(x:0,y:0,width:1192,height:924),display:true)
                await delay(300)
                _=try await js("document.querySelector('#virtual').click()")
                try await expect("!!document.querySelector('#run-poster')","virtual desk menu")
                try await snapshot("virtual-menu")
                _=try await js("document.querySelector('#run-poster').click()")
                try await expect("!document.querySelector('#video').hidden && document.querySelector('#video').naturalWidth===1152 && document.querySelector('#video').src.length>70000","Linux poster in guest",gw)
                try await expect("!document.querySelector('#video').hidden && document.querySelector('#video').naturalWidth===1152","Linux poster on host")
                await delay(330)
                let prepare="""
                const stage=document.querySelector('#stage');
                stage.setPointerCapture=()=>{};
                window.testPtr=(kind,x,y)=>{
                  const r=stage.getBoundingClientRect();
                  stage.dispatchEvent(new PointerEvent('pointer'+kind,{pointerId:3,buttons:kind==='up'?0:1,clientX:r.left+r.width*x/1152,clientY:r.top+r.height*y/720}));
                };
                window.testKey=(key,ctrlKey=false)=>window.dispatchEvent(new KeyboardEvent('keydown',{key,ctrlKey,bubbles:true,cancelable:true}));
                """
                _=try await js(prepare+"testPtr('down',968,210);testPtr('up',968,210);testKey('a',true);")
                _=try await js(prepare+"testPtr('down',950,385);testPtr('up',950,385);testKey('a',true);",gw)
                try await expect("document.querySelector('#vmBar').classList.contains('typing')","host keyboard armed")
                try await expect("document.querySelector('#vmBar').classList.contains('typing')","guest keyboard armed",gw)
                for (a,b) in zip("HORIZON","Two seats"){
                    _=try await js("testKey('\(a)')")
                    _=try await js("testKey('\(b)')",gw)
                }
                _=try await js("testKey('t');testKey('s');",gw)
                await delay(700)
                try await snapshot("typing")
                _=try await js("testPtr('down',947,271)")
                _=try await js("testPtr('down',865,439)",gw)
                _=try await js("testPtr('move',896,271)")
                _=try await js("testPtr('move',948,439)",gw)
                await delay(480)
                try await snapshot("virtual")
                _=try await js("testPtr('up',896,271)")
                _=try await js("testPtr('up',948,439)",gw)
                _=try await js("testPtr('down',911,558);testPtr('up',911,558);testPtr('down',330,203);",gw)
                _=try await js("testPtr('down',330,140);testPtr('move',257,113);")
                _=try await js("testPtr('move',416,196);",gw)
                await delay(600)
                _=try await js("testPtr('up',257,113);")
                _=try await js("testPtr('up',416,196);",gw)
                try await snapshot("dragged")
                let remote=try await js("return document.querySelector('#video').src",gw)
                let local=try await js("return document.querySelector('#video').src")
                guard remote==local && remote.count>70000 else { print("Display mismatch");exit(8) }
                print("PASS — identical final Linux frame for both peers")
                guard let png=desktop.testSnapshot,let image=NSBitmapImageRep(data:png),
                      image.pixelsWide==478,image.pixelsHigh==606 else {exit(9)}
                try png.write(to:URL(fileURLWithPath:"saved-poster.png"))
                print("PASS — exported poster without interface or cursors")
                _=try await js("document.getElementById('stop').click();document.querySelector('#content .danger').click()")
                try await expect("document.querySelectorAll('.card').length===3 && document.querySelector('#vmBar').hidden","VM shutdown restores guest board",gw)
            }
            _ = try await js("document.getElementById('leave').click();document.querySelector('#content .danger').click()")
            try await expect("!document.getElementById('home').hidden","host shutdown")
            _ = try await js("document.getElementById('demo').click()")
            try await expect("document.querySelectorAll('#people .avatar').length===2","two-window demo pair")
            coordinator.primary?.window.setFrame(NSRect(x:0,y:0,width:1090,height:720),display:true)
            await delay(400)
            _ = try await js("""
              const stage=document.getElementById('stage'), r=stage.getBoundingClientRect();
              stage.setPointerCapture=()=>{};
              const mouse=(kind,x,y)=>new PointerEvent(kind,{pointerId:7,bubbles:true,buttons:1,clientX:r.left+r.width*x,clientY:r.top+r.height*y});
              document.querySelector('.card').dispatchEvent(mouse('pointerdown',.31,.43));
              stage.dispatchEvent(mouse('pointermove',.32,.39));
              window.dispatchEvent(new KeyboardEvent('keydown',{code:'Space'}));
              window.dispatchEvent(new KeyboardEvent('keydown',{code:'ArrowRight'}));
            """)
            try await expect("document.querySelectorAll('.card.held').length===2 && document.querySelectorAll('#pointers .cursor').length===2","mouse and keyboard holding two notes")
            _ = try await js("window.dispatchEvent(new KeyboardEvent('keyup',{code:'ArrowRight'}))")
            try await snapshot("board")
            _ = try await js("""
              window.dispatchEvent(new KeyboardEvent('keyup',{code:'Space'}));
              const stage=document.getElementById('stage'), r=stage.getBoundingClientRect();
              stage.dispatchEvent(new PointerEvent('pointerup',{pointerId:7,clientX:r.left+r.width*.34,clientY:r.top+r.height*.36}));
            """)
            try await expect("document.querySelectorAll('.card.held').length===0","both release")
            guard let board=desktop.host?.board,board.notes.first(where:{ $0.id==1 })!.x>0.32,
                  board.notes.first(where:{ $0.id==2 })!.x>0.65 else { print("FAIL — drag results");exit(5) }
            _ = try await js("document.getElementById('leave').click();document.querySelector('#content .danger').click()")
            try await expect("!document.getElementById('home').hidden","end demo")
            _ = try await js("document.getElementById('demo').click()")
            try await expect("document.querySelectorAll('#people .avatar').length===2","restart demo")
            guard let other = coordinator.companion else { exit(6) }
            _ = try await js("document.getElementById('leave').click();document.querySelector('#content .danger').click()",other.webView)
            try await expect("!document.getElementById('home').hidden","end demo from the guest window")
            guard desktop.host == nil, coordinator.companion == nil else { exit(7) }
            // The UI-test-only Go build uses a loopback socket and emulates a
            // router that drops unsolicited packets. Never touches a real clipboard.
            _ = try await js("document.getElementById('directMode').click()")
            try await expect("!document.getElementById('onlineRoute').hidden", "Internet mode is opt-in")
            try await snapshot("internet")
            _ = try await js("document.getElementById('start').click()")
            try await expect("!!document.getElementById('answer')", "host one-use Internet invite")
            try await snapshot("internet-invite")
            guard let online = desktop.host, online.online, online.ip == "127.0.0.1",
                  let first = desktop.internet.invitation else {exit(11)}
            desktop.internet.create()
            for _ in 0..<100 {
                if let second=desktop.internet.invitation, second != first {break}
                await delay(50)
            }
            guard let offer=desktop.internet.invitation,offer != first else{exit(12)}
            let client = Desktop(coordinator)
            defer {client.window.close()}
            let otherWeb=client.webView
            try await expect("typeof window.receive==='function' && document.getElementById('home')?.hidden===false", "second Mac client loaded",otherWeb)
            otherWeb.callAsyncJavaScript("""
                document.getElementById('joinTab').click();
                document.getElementById('name').value='Sam';
                document.getElementById('code').value=offer;
                document.getElementById('start').click()
                """,arguments:["offer":offer],in:nil,in:.page,completionHandler:nil)
            try await expect("!document.getElementById('returnCode').hidden", "restricted router requests a reply",otherWeb)
            try await snapshot("internet-reply",otherWeb)
            guard let reply=client.internet.reply else{exit(13)}
            desktop.internet.answer("twinpoint3r-invalid")
            try await expect("!!document.querySelector('#content .warning')","forged reply rejected without consuming the offer")
            web.callAsyncJavaScript("""
                const input=document.getElementById('answer');input.value=reply;
                input.dispatchEvent(new Event('input'));document.getElementById('connectReply').click()
                """, arguments:["reply":reply],in:nil,in:.page,completionHandler:nil)
            try await expect("!document.getElementById('request').hidden","direct approval prompt")
            try await expect("document.querySelector('#verify').textContent.length===6 && document.getElementById('room').hidden","TLS approval before viewing the room",otherWeb)
            guard desktop.internet.invitation == nil, client.internet.reply == nil else{exit(14)}
            _=try await js("document.getElementById('accept').click()")
            try await expect("document.querySelectorAll('#people .avatar').length===2 && document.querySelectorAll('.card').length===2","board through encrypted peer transport",otherWeb)
            client.guest?.event(["t":"add","epoch":online.board.epoch,"text":"From guest","x":0.5,"y":0.5])
            try await expect("document.querySelectorAll('.card').length===3","direct remote edits")
            desktop.internet.create()
            try await expect("document.querySelectorAll('#people .avatar').length===2","new Internet invitation preserves active guest")
            online.rotate()
            try await expect("document.querySelectorAll('.card').length===3","rotation preserves direct state",otherWeb)
            // Run the native view adapter through the real guest input UI,
            // both encryption layers, grant checks, and a captured Mac window.
            let fixture=WindowFixture()
            let shareable=try await SCShareableContent.currentProcess
            guard let owned=shareable.windows.first(where:{$0.windowID==CGWindowID(fixture.window.windowNumber)}),
                desktop.capture.testOwnWindow(owned), let peer=online.members.keys.first(where:{$0>0}) else {exit(15)}
            online.onWindowInput={id,input in fixture.controller.apply(input,by:id,to:fixture)}
            online.onWindowReset={fixture.controller.reset($0)}
            try await expect("!document.getElementById('winBar').hidden && !document.getElementById('video').hidden","live AppKit window over direct link",otherWeb)
            await delay(450)
            _=try await js("document.getElementById('useWindow').click()",otherWeb)
            try await expect("!document.getElementById('controlRequest').hidden", "guest requests control without granting it")
            _=try await js("document.getElementById('reviewControl').click()")
            try await expect("!!document.getElementById('interactiveChoice') && !!document.getElementById('buttonChoice')","host permission choices")
            try await snapshot("control-choices")
            _=try await js("document.getElementById('dismiss').click()")
            guard !online.guestControlActive else{exit(16)}
            online.setControl(peer,interactive:true)
            online.setPreview(true)
            let activeWindow="document.getElementById('stage').dataset.tool==='press' && document.getElementById('winBar').classList.contains('controlling')"
            try await expect(activeWindow,"guest hand active",otherWeb)
            try await expect(activeWindow,"independent host preview active")
            let tools="""
              const stage=document.getElementById('stage');stage.setPointerCapture=()=>{};
              window.point=(kind,x,y)=>{
                const r=stage.getBoundingClientRect();
                const clientX=r.left+r.width*x/760,clientY=r.top+r.height*(y+\(Int(fixture.bounds.height)-415))/\(Int(fixture.bounds.height));
                const ev=kind==='wheel'?new WheelEvent(kind,{clientX,clientY,deltaY:25}):new PointerEvent('pointer'+kind,{clientX,clientY,pointerId:6,buttons:kind==='up'?0:1});
                stage.dispatchEvent(ev);
              };
              window.tap=(x,y)=>{point('down',x,y);point('up',x,y)};
              window.key=(key,ctrlKey=false)=>window.dispatchEvent(new KeyboardEvent('keydown',{key,ctrlKey,bubbles:true,cancelable:true}));
              """
            _=try await js(tools+"tap(140,126);key('a',true)",web)
            _=try await js(tools+"tap(480,126);key('a',true)",otherWeb)
            for (a,b) in zip("River","Fjord"){
                _=try await js("key('\(a)')",web);_=try await js("key('\(b)')",otherWeb)
            }
            await delay(360)
            guard fixture.title.stringValue=="River" && fixture.subtitle.stringValue=="Fjord" else{
                print("FAIL — independent fixture edits",fixture.title.stringValue,fixture.subtitle.stringValue)
                exit(17)
            }
            print("PASS — two live AppKit text fields edited through the host and guest previews")
            _=try await js("point('down',130,184);point('move',255,184);point('up',310,184);tap(410,184);point('wheel',530,260)",otherWeb)
            await delay(350)
            guard fixture.toggle.state == .on,fixture.scale.doubleValue>0.77,fixture.scrollCount==1 else{
                print("FAIL — fixture controls",fixture.toggle.state.rawValue,fixture.scale.doubleValue,fixture.scrollCount);exit(18)
            }
            _=try await js("point('down',140,300);point('move',170,300);point('up',238,300)",otherWeb)
            await delay(340)
            try await snapshot("interactive-window",otherWeb)
            guard fixture.gestureCount==1 else {exit(19)}
            print("PASS — AppKit checkbox, slider, scroll, and committed gesture")
            _=try await js("point('down',178,302);point('move',198,302)",otherWeb)
            await delay(80)
            _=try await js("document.getElementById('revoke').click()")
            try await expect("document.querySelector('.tool[data-tool=press]').hidden","revocation cancels a drag",otherWeb)
            _=try await js("point('up',222,302);key('Z')",otherWeb)
            await delay(220)
            guard fixture.gestureCount==1,fixture.edits==10 else {exit(20)}
            _=try await js("key('Escape')",web)
            try await expect("document.querySelector('.tool[data-tool=press]').hidden","Escape stops host preview")
            desktop.stopSurface()
            fixture.window.close()
            try await expect("document.querySelectorAll('.card').length===3 && document.getElementById('winBar').hidden","board returns after window control",otherWeb)
            if VirtualDesk.bundled != nil {
                _=try await js("document.getElementById('virtual').click();document.getElementById('run-poster').click()")
                try await expect("!document.getElementById('vmBar').hidden && !document.getElementById('video').hidden && document.getElementById('video').naturalWidth===1152","direct connection shows the actual Linux VM",otherWeb)
                await delay(300)
                let initial=desktop.testSnapshot
                _=try await js("""
                  const s=document.querySelector('#stage'),r=s.getBoundingClientRect();
                  for(const kind of ['pointerdown','pointerup'])s.dispatchEvent(new PointerEvent(kind,{clientX:r.left+r.width*910/1152,clientY:r.top+r.height*558/720,pointerId:8}));
                  """,otherWeb)
                for _ in 0..<40 {
                    if desktop.testSnapshot != initial {break}
                    await delay(70)
                }
                guard initial != nil,desktop.testSnapshot != initial else {print("FAIL — direct guest VM input");exit(22)}
                print("PASS — direct guest changed the VM poster")
                desktop.stopSurface()
            }
            desktop.end()
            try await expect("!document.getElementById('home').hidden","stop closes direct helper and guest",otherWeb)
            print("UI TESTS PASSED")
            exit(0)
        } catch { print("UI TEST ERROR", error as NSError); exit(2) }
    }
}
