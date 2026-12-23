import AppKit

// Runs in the real, separate Dock viewer. Only this test build understands
// these fixed steps, received through its private parent pipe. Events go to
// this NSWindow alone, never to the session or system event queue as keys.
@MainActor func typeInFixture(_ copy:RemoteWindow, step:String, wire:Bool) async {
    #if OFFSCREEN_TEST
    precondition(wire && !copy.window.isVisible && !copy.window.isKeyWindow && !NSApp.isActive)
    #endif
    if wire {
        // Deliver AppKit text input directly to the hidden view. Only the
        // key-window state is modeled. Keep the real first responder,
        // grant, text parser, shortcut dispatch and window routing.
        if step=="replace" {
            copy.view.insertText("must stay local",replacementRange:NSRange(location:NSNotFound,length:0))
        }
        #if OFFSCREEN_TEST
        copy.view.fixtureFocus=true
        defer { copy.view.fixtureFocus=false }
        #endif
        func commit(_ value:String) {
            copy.view.insertText(value,replacementRange:NSRange(location:NSNotFound,length:0))
        }
        func key(_ chars:String,_ code:UInt16,_ modifiers:NSEvent.ModifierFlags=[]) {
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,
                context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
            if modifiers.contains(.command) { _=copy.view.performKeyEquivalent(with:event) }
            else { copy.view.keyDown(with:event) }
        }
        let size=copy.info.size
        func point(_ op:String, _ x:CGFloat, _ y:CGFloat) {
            // Exercise the actual AppKit view's event and scaling logic
            // directly. Never send an event to the user's desktop.
            let localY=step.hasPrefix("ax") ? y : 415-y
            let normalized=CGPoint(x:x/size.width,y:1-localY/size.height)
            let pt=copy.view.convert(copy.view.location(normalized),to:nil)
            let type:NSEvent.EventType = op == "down" ? .leftMouseDown : op == "drag" ? .leftMouseDragged : .leftMouseUp
            guard let e=NSEvent.mouseEvent(with:type,location:pt,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:op == "up" ? 0:1) else { return }
            switch type {
            case .leftMouseDown: copy.view.mouseDown(with:e)
            case .leftMouseUp: copy.view.mouseUp(with:e)
            default: copy.view.mouseDragged(with:e)
            }
        }
        switch step {
        case "axSelect":
            point("down",25,355); point("drag",150,355); point("up",370,355)
        case "axReplace":
            commit("Café 🌊")
        case "axWeb":
            point("down",352,181); point("up",352,181)
        case "axDraft":
            point("down",302,109); point("up",302,109)
            for char in "Shared draft" { commit(String(char)) }
        case "axSecure":
            point("down",63,29); point("up",63,29)
            commit("!")
        case "toggle":
            point("down",440,186)
            point("up",440,186)
        case "selection":
            point("down",46,130)
            point("drag",70,130)
            point("up",310,130)
        case "replace":
            commit("Café 🌊")
        case "edit":
            key("\u{7f}",51)
            for c in "abc" { commit(String(c)) }
        case "burst":
            key("a",0,.command)
            for c in "abcdefghijklmnopqrstuvwxyz" { commit(String(c)) }
        case "drag":
            point("down",110,304)
            point("drag",160,313)
            point("up",288,325)
        default: break
        }
        return
    }
    if !copy.window.isKeyWindow {
        NSApp.activate(ignoringOtherApps:true)
        copy.present()
        for _ in 0..<30 where !copy.window.isKeyWindow { try? await Task.sleep(for:.milliseconds(30)) }
    }
    if !copy.window.isKeyWindow || copy.window.firstResponder !== copy.view {
        fputs("Keyboard test needs an active Dock window. Use --test --offscreen for transport-only input.\n",stderr)
        return
    }
    var clickCount = 1
    func mouseEvent(_ kind:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
        let size=copy.info.size
        let point=CGPoint(x:x/size.width,y:1-y/size.height)
        let location=copy.view.convert(copy.view.location(point),to:nil)
        let event=NSEvent.mouseEvent(with:kind,location:location,modifierFlags:[],
             timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,context:nil,
             eventNumber:1,clickCount:clickCount,pressure:kind == .leftMouseUp ? 0:1)!
        copy.window.sendEvent(event)
    }
    func tap(_ x:CGFloat,_ y:CGFloat) {
        mouseEvent(.leftMouseDown,x,y)
        mouseEvent(.leftMouseUp,x,y)
    }
    func select(_ x:CGFloat,_ end:CGFloat,_ y:CGFloat) {
        mouseEvent(.leftMouseDown,x,y)
        mouseEvent(.leftMouseDragged,(x+end)/2,y)
        mouseEvent(.leftMouseUp,end,y)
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
    case "append": tap(367,355); key("z",6)
    case "fieldDrag": select(25,370,355)
    case "readOnly": commit("must stay unchanged")
    case "replace": commit("Replaced")
    case "double": tap(46,355); clickCount=2; tap(46,355)
    case "editorDrag": select(23.25,345,312)
    case "webDrag": select(49,216,180)
    case "nativePress": tap(67,384)
    case "webPress": tap(352,181)
    case "compose": tap(302,109); key("a",0); key("b",11); key("c",8)
    case "middle": key(String(UnicodeScalar(0xf702)!),123); key("d",2)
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
    let wire=CommandLine.arguments.contains("--offscreen")
    if !wire,(CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
        print("BLOCKED — The keyboard test needs an unlocked Mac. Run ./native.sh --test --offscreen for the separate network test.")
        exit(77)
    }
    print(wire ? "Network test with hidden AppKit and WebKit fixtures, simulated viewer focus" : "Guest AppKit mouse and keyboard events")
    let host = try HostRoom(ip:"127.0.0.1",name:"Owner",online:true,nativeWindows:true)
    let hub = WindowHub(host)
    let share = WindowSharing(hub:hub,room:host)
    var waiting:[Message]=[]
    host.sendUI = { message in
        if message.str("t") == "room" { waiting = message["requests"] as? [Message] ?? [] }
    }
    host.start()
    defer { share.stopAll(); host.stop() }
    await waitFor("Typing lab TLS listener on loopback") { host.invitation != nil }
    let offer=InternetRoom()
    offer.host(host,ipv6Only:false)
    defer { offer.stop() }
    await waitFor("Direct transport offer on test-only UDP loopback") { offer.invitation != nil }
    let peer=try InputPeer(offer:offer)
    defer { peer.stop() }
    var refusals = [String]()
    let handle=hub.onInput
    hub.onInput = { s,id,action in
        let feedback=handle(s,id,action)
        if let message=feedback.problem { refusals.append(message) }
        return feedback
    }
    await waitFor("Separate peer completes QUIC, TLS and admission code comparison") {
        !peer.code.isEmpty && waiting.first?.str("code") == peer.code
    }
    let actor=waiting[0].num("id")
    host.admit(actor)
    hub.setAccess(actor,allowed:true)
    if wire {
        try await exampleOverNetwork(hub,peer,actor)
        #if OFFSCREEN_TEST
        try await hiddenControlsOverNetwork(hub,peer,actor)
        #endif
        return
    }
    let fixture = TypingLab()
    fixture.begin()
    defer { fixture.close() }
    await waitFor("AppKit owner and offline WebKit document ready") { fixture.state.num("id") > 0 }
    try await Task.sleep(for:.milliseconds(400))
    let document = try await own(fixture.window)
    guard share.captureForTest(document) != nil else { require(false,"Capture typing fixture"); return }
    await waitFor("Dock viewer decoded the captured window over the network") {
        peer.visibleFrames > 0 && peer.controlled
    }
    require(Set([Int(getpid()),Int(peer.pid),peer.viewerPID]).count == 3 && peer.viewerPID > 1,
            "Host, guest and the Dock viewer have three different process IDs")
    var failed = [String]()
    func expect(_ step:String, _ label:String, _ matches:(Message)->Bool) async {
        refusals.removeAll()
        peer.run(step)
        for _ in 0..<42 {
            try? await Task.sleep(for:.milliseconds(50))
            if (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
                print("BLOCKED — macOS locked during the guest keyboard test.")
                exit(77)
            }
            if matches(fixture.state) {
                require(true,label)
                return
            }
        }
        print("FAIL",label,"refusals",Array(Set(refusals)),
              "frames",peer.visibleFrames,"grant",peer.controlled,"actions",hub.status(actor)?.actions ?? 0,
              "accepted",hub.status(actor)?.accepted ?? 0,"last",hub.status(actor)?.lastRejection ?? "none",
              "field lengths",["field","editor","search","web","notes"].map {fixture.state.str($0).utf16.count},
              "long range",fixture.state.num("longStart"), fixture.state.num("longSelection"),
              "web range",fixture.state.num("webStart"),fixture.state.num("webSelected"),
              "input events",fixture.state.num("edits"))
        failed.append(label)
    }
    fixture.field.stringValue="One two"
    await expect("append","Click to the right of text appends at the end") { $0.str("field") == "One twoz" }
    await expect("fieldDrag","Dragging in an inactive native field visibly selects its contents") {
        $0.num("selection") == $0.str("field").utf16.count && $0.num("selection") > 0
    }
    await expect("replace","Typing replaces just the native selection") { $0.str("field") == "Replaced" }
    fixture.field.stringValue="One two"
    await expect("double","Double-click selects the first word in a text field") {
        $0.num("selection") == 3 && $0.num("start") == 0
    }
    fixture.field.stringValue=""
    await expect("abc","Guest AppKit keyDown → owner’s native text field") { $0.str("field") == "abc" }
    require(!NSApp.isActive,"Owner remains inactive while edited by the guest process")
    await expect("back","Backspace and accent composition") { $0.str("field") == "abé" }
    await expect("all","Select All replaces text with Unicode") { $0.str("field") == "Café 🌊" }
    fixture.field.stringValue="Local change"
    await expect("changed","A concurrent owner edit invalidates the guest's old caret") {
        $0.str("field") == "Local change" && !refusals.isEmpty
    }
    await expect("editor","Multiline editor receives Return between two lines") { $0.str("editor") == "first\nsecond" }
    await expect("editorDrag","A drag past the first line selects only the first line") {
        $0.num("longSelection") == 5 && $0.num("longStart") == 0
    }
    fixture.editor.isEditable=false
    fixture.editor.isSelectable=true
    fixture.editor.setSelectedRange(NSRange(location:0,length:0))
    await expect("editorDrag","Read-only text supports real selection") { _ in
        fixture.editor.selectedRange == NSRange(location:0,length:5)
    }
    await expect("readOnly","Read-only selection cannot be replaced by typing") {
        $0.str("editor") == "first\nsecond" && refusals.contains(where:{ $0.contains("read only") })
    }
    fixture.editor.isEditable=true
    await expect("top","Editable header search inside the protected title strip") { $0.str("search") == "top" }
    await expect("web","WebKit receives typed search text and fires a page input event") {
        $0.str("web") == "abc" && $0.num("edits") > 0
    }
    let edits = fixture.state.num("edits")
    await expect("middle","Mid-word web typing preserves the visible insertion point") {
        $0.str("web") == "abdc" && $0.num("webStart") == 3
    }
    await expect("webReplace","Web search selection replacement reaches the page") {
        $0.str("web") == "Blue sky" && $0.num("edits") > edits
    }
    await expect("webDrag","HTML selection reaches the real DOM") { $0.num("webSelected") == 8 }
    await expect("burst","A burst of 16 key events reaches the page in order without loss or duplication") {
        $0.str("web") == String(repeating:"s",count:16)
    }
    require(!NSApp.isActive,"Focusing the HTML input does not activate its app")
    await expect("notes","WebKit textarea receives multiple lines") { $0.str("notes") == "clear\nsky" }
    await expect("nativePress","Native group with an explicit press action activates once") { $0.num("nativePresses")==1 }
    await expect("webPress","Nested web button activates exactly once") { $0.num("pagePresses")==1 }
    await expect("compose","HTML contenteditable receives plain text") { $0.str("htmlText") == "abc" }
    let prior=fixture.state
    await expect("secure","The protected field rejects typing") { $0.flag("protected") && !refusals.isEmpty }
    try await Task.sleep(for:.milliseconds(250))
    require(["field","editor","search","web","notes","htmlText"].allSatisfy { prior.str($0) == fixture.state.str($0) },
            "Rejected typing does not leak to the previously selected control")
    fixture.coverRequested = true
    await waitFor("Unshared sibling covers the owner's original document") { fixture.state.flag("covered") }
    await expect("mark","Covered checkbox responds through its exact Accessibility action") { $0.flag("marked") }
    await expect("behind","Typing goes to the covered document and leaves its sibling untouched") {
        $0.str("field") == "Behind" && $0.str("sibling").isEmpty
    }
    await waitFor("The guest receives only the confirmed readbacks over the private connection") {
        (peer.received[.text] ?? 0) > 16 && peer.received[.toggle] == 1 &&
        peer.received[.text] == hub.status(actor)?.totals.effects[.text]
    }
    let accepted = hub.status(actor)?.accepted
    let final=fixture.state.str("field")
    hub.setAccess(actor,allowed:false)
    await waitFor("Guest sees revocation over QUIC") { !peer.controlled }
    peer.run("refused")
    try await Task.sleep(for:.milliseconds(450))
    require(fixture.state.str("field") == final && fixture.state.str("sibling").isEmpty &&
            hub.status(actor)?.accepted == accepted, "Revocation closes the typing path")
    require(failed.isEmpty,"All expected field values matched independent observations")
}

// This test deliberately uses ExampleDocument, whose controls belong to
// Twinpoint. It tests the wire separately and cannot substitute for coverage
// of the OS input adapter, a guest key window or a third-party app.
@MainActor private func exampleOverNetwork(_ hub:WindowHub,_ peer:InputPeer,_ actor:Int) async throws {
    let example=ExampleDocument(0)
    // Render the NSView directly. No ordering, display capture, visible
    // window, remote desktop access or other app is required.
    guard let view=example.window.contentView,
          let surface=hub.register(title:example.label,size:example.bounds.size,interactive:true),
          let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {
        require(false,"Offscreen document")
        return
    }
    defer { hub.retire(surface) }
    hub.onReset = { _,who in example.reset(who) }
    hub.onInput = { _,who,input in InputResult(example.controller.apply(input,by:who,to:example)) }
    func render() throws {
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let jpeg=bitmap.representation(using:.jpeg,properties:[.compressionFactor:0.78]) else {
            throw CocoaError(.coderInvalidValue)
        }
        hub.picture(surface,jpeg:jpeg)
    }
    try render()
    await waitFor("Guest has a decoded network frame and an interaction grant") {
        peer.visibleFrames>0 && peer.controlled
    }
    require(Set([Int(getpid()),Int(peer.pid),peer.viewerPID]).count == 3 && peer.viewerPID > 1,
            "Owner, peer and Dock viewer use different processes")
    peer.run("toggle")
    await waitFor("Network click changes the checkbox") { example.toggle.state == .on && example.paper.guides }
    await waitFor("The viewer receives the click receipt from the owner") { peer.confirmedClicks==1 }
    peer.run("selection")
    await waitFor("Drag selects the exact field contents") { example.selection(actor) == "Field notes" }
    peer.run("replace")
    await waitFor("An unfocused responder stays silent and committed Unicode replaces the selection") { example.title.stringValue == "Café 🌊" }
    peer.run("edit")
    await waitFor("Backspace deletes the whole emoji and three keys arrive in order") {
        example.title.stringValue == "Café abc"
    }
    peer.run("burst")
    await waitFor("Select All and a burst of 26 keys arrive in order") {
        example.title.stringValue == "abcdefghijklmnopqrstuvwxyz"
    }
    peer.run("drag")
    await waitFor("The drag reaches the correct canvas position") {
        hypot(example.paper.position.x-244,example.paper.position.y-81)<0.5
    }
    try render()
    await waitFor("Viewer decodes the changed sample after edits") { peer.visibleFrames >= 2 }
    require(!example.window.isVisible,"The owner’s sample stayed off the desktop")
    require(hub.status(actor)?.accepted == 40 && hub.status(actor)?.actions == 40,
            "All 40 actions have exactly one acceptance")
    // Hold encode cost constant to measure delivery through the real
    // transport, viewer pipe and JPEG decoder, including dropped frames.
    guard let picture=bitmap.representation(using:.jpeg,properties:[.compressionFactor:0.78]) else {
        throw CocoaError(.coderInvalidValue)
    }
    let start=ProcessInfo.processInfo.systemUptime
    let initial=peer.visibleFrames
    for i in 0..<60 {
        let delay=start+Double(i)/24-ProcessInfo.processInfo.systemUptime
        if delay>0 { try await Task.sleep(for:.seconds(delay)) }
        hub.picture(surface,jpeg:picture)
        if i == 15 || i == 36 { peer.run("toggle") }
    }
    await waitFor("The last frame arrives even when motion stops") { peer.lastFrame == 62 }
    let elapsed=ProcessInfo.processInfo.systemUptime-start
    print("Delivery sample: \(peer.visibleFrames-initial)/60 frames of \(picture.count) bytes in \(Int(elapsed*1000)) ms")
    await waitFor("Live pictures do not swallow concurrent input") { hub.status(actor)?.accepted==44 && example.toggle.state == .on }
    #if OFFSCREEN_TEST
    // Exercise incremental frames across QUIC, TLS, viewer pipes and the
    // real decoder using two states of the same rendered example.
    let prior=hub.delivery(actor)!
    func snapshot() -> CGImage {
        view.layoutSubtreeIfNeeded()
        let fresh=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:fresh)
        return fresh.cgImage!
    }
    let baseline=snapshot()
    example.title.stringValue="a short change"
    let changed=snapshot()
    try await checkBandDelivery(hub,peer,actor,surface,baseline,changed)
    let later=hub.delivery(actor)!
    require(later.bands-prior.bands==4,"Incremental frames reached a real negotiated viewer")
    #endif
    let previous=hub.status(actor)?.actions
    hub.setAccess(actor,allowed:false)
    await waitFor("Revocation reaches the viewer") { !peer.controlled }
    peer.run("toggle")
    try await Task.sleep(for:.milliseconds(500))
    require(hub.status(actor)?.actions == previous && example.toggle.state == .on, "No input after revocation")
}
