import AppKit

// Runs in the real, separate Dock viewer. Only this test build understands
// these fixed steps, received through its private parent pipe. Events go to
// this NSWindow alone, never to the session or system event queue as keys.
@MainActor func typeInFixture(_ copy:RemoteWindow, step:String) async {
    if !copy.window.isKeyWindow {
        NSApp.activate(ignoringOtherApps:true)
        copy.present()
        for _ in 0..<30 where !copy.window.isKeyWindow { try? await Task.sleep(for:.milliseconds(30)) }
    }
    guard copy.window.isKeyWindow, copy.window.firstResponder === copy.view else { return }
    func tap(_ x:CGFloat,_ y:CGFloat) {
        let size=copy.info.size
        click(copy,CGPoint(x:x/size.width,y:1-y/size.height))
    }
    func key(_ chars:String,_ code:UInt16,_ modifiers:NSEvent.ModifierFlags = []) {
        let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,
            context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
        if modifiers.contains(.command) { _ = copy.view.performKeyEquivalent(with:e) }
        else { copy.window.sendEvent(e) }
    }
    func commit(_ value:String) {
        copy.view.insertText(value,replacementRange:NSRange(location:NSNotFound,length:0))
    }
    switch step {
    case "abc": tap(84,355); key("a",0); key("b",11); key("c",8)
    case "back": key("\u{7f}",51); commit("é")
    case "all": key("a",0,.command); commit("Café 🌊")
    case "editor": tap(120,292); commit("first"); key("\r",36); commit("second")
    case "top": tap(270,419); commit("top")
    case "web": tap(94,180); key("a",0); key("b",11); key("c",8)
    case "webReplace": key("a",0,.command); commit("Blue sky")
    case "burst": key("a",0,.command); for _ in 0..<16 { key("s",1) }
    case "changed": commit("not applied")
    case "notes": tap(94,112); commit("clear"); key("\r",36); commit("sky")
    case "secure": tap(70,28); commit("never")
    case "mark": tap(318,28)
    case "behind": tap(100,355); key("a",0,.command); commit("Behind")
    case "refused": tap(100,355); commit("forbidden")
    default: break
    }
}

// A guest in a different process is connected by the usual TLS transport to
// this process. The host owns the test document. MacWindow uses real AX
// attributes, and the observer reads NSTextView/NSTextField and the DOM.
@MainActor func ownedWindowTyping() async throws {
    let fixture = TypingLab()
    fixture.begin()
    defer { fixture.close() }
    await waitFor("AppKit owner and offline WebKit document ready") { fixture.state.num("id") > 0 }
    try await Task.sleep(for:.milliseconds(400))
    let host = try HostRoom(ip:"127.0.0.1",name:"Owner",nativeWindows:true)
    let hub = WindowHub(host)
    let share = WindowSharing(hub:hub,room:host)
    var waiting:[Message]=[]
    host.sendUI = { message in
        if message.str("t") == "room" { waiting = message["requests"] as? [Message] ?? [] }
    }
    host.start()
    defer { share.stopAll(); host.stop() }
    await waitFor("Typing lab TLS listener on loopback") { host.invitation != nil }
    let client = GuestRoom(invite:host.invitation!,name:"Keyboard",nativeWindows:true)
    let viewers = RemoteWindows(client,separate:true)
    defer { viewers.end();client.stop() }
    var code="", seen=false
    var refusals = [String]()
    let receiver=viewers.send
    viewers.send = { m in
        if m.str("t") == "seen" { seen=true }
        receiver(m)
    }
    let handle=hub.onInput
    hub.onInput = { s,id,action in
        let feedback=handle(s,id,action)
        if let message=feedback.problem { refusals.append(message) }
        return feedback
    }
    client.sendUI = { packet in
        if packet.str("t") == "waiting" { code=packet.str("code") }
        viewers.receive(packet)
    }
    client.start()
    await waitFor("Typing session authenticated") { !code.isEmpty && waiting.first?.str("code") == code }
    let actor=waiting[0].num("id")
    host.admit(actor)
    hub.setAccess(actor,allowed:true)
    let document = try await own(fixture.window)
    guard let s=share.captureForTest(document) else { require(false,"Capture typing fixture"); return }
    await waitFor("Separate Dock viewer decoded the actual captured window") { viewers.copies[s]?.ready == true && seen }
    let viewer=viewers.copies[s]!
    require(viewer.process?.processIdentifier != getpid() && viewer.process?.isRunning == true,
        "Guest responder runs outside the owner process")
    var failed = [String]()
    func expect(_ step:String, _ label:String, _ matches:(Message)->Bool) async {
        refusals.removeAll()
        viewer.forward(["t":"typingStep","step":step])
        for _ in 0..<42 {
            try? await Task.sleep(for:.milliseconds(50))
            if matches(fixture.state) {
                require(true,label)
                return
            }
        }
        print("FAIL",label,"refusals",Array(Set(refusals)),
              "accepted",hub.status(actor)?.accepted ?? 0,"last",hub.status(actor)?.lastRejection ?? "none",
              "field lengths",["field","editor","search","web","notes"].map {fixture.state.str($0).utf16.count},
              "input events",fixture.state.num("edits"))
        failed.append(label)
    }
    await expect("abc","Guest AppKit keyDown → owner’s native text field") { $0.str("field") == "abc" }
    require(!NSApp.isActive,"Owner remains inactive while edited by the guest process")
    await expect("back","Backspace and accent composition") { $0.str("field") == "abé" }
    await expect("all","Select All replaces text with Unicode") { $0.str("field") == "Café 🌊" }
    fixture.field.stringValue="Local change"
    await expect("changed","A concurrent owner edit invalidates the guest's old caret") {
        $0.str("field") == "Local change" && !refusals.isEmpty
    }
    await expect("editor","Multiline editor receives Return between two lines") { $0.str("editor") == "first\nsecond" }
    await expect("top","Editable header search inside the protected title strip") { $0.str("search") == "top" }
    await expect("web","WebKit receives typed search text and fires a page input event") {
        $0.str("web") == "abc" && $0.num("edits") > 0
    }
    let edits = fixture.state.num("edits")
    await expect("webReplace","Web search selection replacement reaches the page") {
        $0.str("web") == "Blue sky" && $0.num("edits") > edits
    }
    await expect("burst","A burst of 16 key events reaches the page in order without loss or duplication") {
        $0.str("web") == String(repeating:"s",count:16)
    }
    require(!NSApp.isActive,"Focusing the HTML input does not activate its app")
    await expect("notes","WebKit textarea receives multiple lines") { $0.str("notes") == "clear\nsky" }
    let prior=fixture.state
    await expect("secure","The protected field rejects typing") { $0.flag("protected") && !refusals.isEmpty }
    try await Task.sleep(for:.milliseconds(250))
    require(["field","editor","search","web","notes"].allSatisfy { prior.str($0) == fixture.state.str($0) },
            "Rejected typing does not leak to the previously selected control")
    fixture.coverRequested = true
    await waitFor("Unshared sibling covers the owner's original document") { fixture.state.flag("covered") }
    await expect("mark","Covered checkbox responds through its exact Accessibility action") { $0.flag("marked") }
    await expect("behind","Typing goes to the covered document and leaves its sibling untouched") {
        $0.str("field") == "Behind" && $0.str("sibling").isEmpty
    }
    let accepted = hub.status(actor)?.accepted
    let final=fixture.state.str("field")
    hub.setAccess(actor,allowed:false)
    viewer.forward(["t":"typingStep","step":"refused"])
    try await Task.sleep(for:.milliseconds(450))
    require(fixture.state.str("field") == final && fixture.state.str("sibling").isEmpty &&
            hub.status(actor)?.accepted == accepted, "Revocation closes the typing path")
    require(failed.isEmpty,"All expected field values matched independent observations")
}
