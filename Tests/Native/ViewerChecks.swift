import AppKit

@MainActor func viewerChecks() async {
    let guest = RemoteWindows(nil,separate:true)
    defer { guest.end() }
    var events = [Message]()
    var failed = false
    guest.send = { events.append($0) }
    guest.onError = { _ in failed = true }
    guest.receive(["t":"self","id":1])
    guest.receive(["t":"roster","users":[Member(id:0,name:"Test",color:0).info,Member(id:1,name:"Copy",color:1).info]])
    guest.receive(["t":"access","active":true,"grant":1])
    let art = DockArtwork.encode(NSApp.applicationIconImage)!
    let a = Surface(id:1,version:1,title:"Example A",size:CGSize(width:320,height:200),interactive:true,icon:art)
    let b = Surface(id:2,version:1,title:"Example B",size:a.size,interactive:true)
    require(Surface.parse(a.packet) == a && Surface.parse(b.packet) == b,"Interoperate with hosts that include or omit app artwork")
    var malformed = a.packet
    malformed["icon"] = "X"
    require(Surface.parse(malformed)?.icon == nil,"Untrusted icon data is discarded")
    guest.receive(a.packet)
    guest.receive(b.packet)
    guard let one = guest.copies[1], let two = guest.copies[2],
          let first = one.process, let second = two.process else { require(false,"Launch signed viewers"); return }
    await waitFor("Two independent Dock viewers signal readiness") { one.ready && two.ready }
    let identity = NSRunningApplication(processIdentifier:first.processIdentifier)
    let identityB = NSRunningApplication(processIdentifier:second.processIdentifier)
    require(identity?.bundleIdentifier == DockCopy.bundleIDs[0] && identityB?.bundleIdentifier == DockCopy.bundleIDs[1] &&
            identity?.activationPolicy == .regular && identityB?.activationPolicy == .regular,
            "Each viewer registers a distinct regular application with macOS")
    func put(_ item:Surface,_ n:Int) {
        let image = NSImage(size:item.size,flipped:false) { rect in
            NSColor.windowBackgroundColor.setFill()
            rect.fill()
            return true
        }
        let jpg = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
        guest.receiveImage(ImagePacket(surface:item,number:n,jpeg:jpg)!.bytes)
    }
    func seen(_ id:Int,_ n:Int) ->Bool {
        events.contains { $0.str("t") == "seen" && $0.num("s") == id && $0.num("n") == n }
    }
    put(a,1)
    put(b,2)
    await waitFor("The owning viewer decodes and acknowledges each separate image") { seen(1,1) && seen(2,2) }
    await firstMouseChecks(a)
    one.forward(["t":"testClick"])
    await waitFor("The first viewer returns its click to its own session window") {
        events.filter { $0.str("t") == "action" && $0.num("s") == 1 && $0.num("grant") == 1 &&
            $0.num("n") == 1 }.map { $0.str("op") } == ["down","up"]
    }
    two.forward(["t":"testMinimize"])
    await waitFor("Minimizing a guest copy pauses it while retaining its Dock viewer") { two.hidden && second.isRunning }
    guest.present(2)
    await waitFor("Restoring a guest copy resumes the same viewer") { !two.hidden && two.process === second }
    one.forward(["t":"testClose"])
    await waitFor("Closing a copy stops only its viewer and pauses that document") {
        one.hidden && !first.isRunning && second.isRunning && !two.hidden && events.contains { $0.str("t") == "hidden" && $0.num("s") == 1 }
    }
    guest.present(1)
    await waitFor("Reopen the original Dock slot without losing the other copy") {
        one.ready && !one.hidden && one.process !== first && two.process === second &&
        events.contains { $0.str("t") == "show" && $0.num("s") == 1 }
    }
    let replacement = one.process!
    guest.receive(["t":"access","active":false,"grant":2])
    let resized = Surface(id:1,version:2,title:a.title,size:CGSize(width:360,height:256),interactive:true,icon:art)
    guest.receive(resized.packet)
    put(a,3)
    put(resized,4)
    await waitFor("A resized view acknowledges its current generation") { seen(1,4) }
    one.forward(["t":"testClick"])
    put(resized,5)
    await waitFor("View-only guest still receives images") { seen(1,5) }
    require(!events.contains { $0.str("t") == "action" && $0.num("v") == 2 },"A revoked viewer cannot forward a click")
    require(!failed && !seen(1,3) && guest.entries.count == 2,"Stale updates never reach a reused document")
    guest.receive(["t":"retire","s":2])
    await waitFor("Stopping a share removes just its Dock process") { !second.isRunning && replacement.isRunning && guest.entries.count == 1 }
    guest.end()
    await waitFor("Ending the session releases the final viewer") { !replacement.isRunning && guest.entries.isEmpty }
}

// Only query AppKit's first-click decision. Never send a system event.
@MainActor private func firstMouseChecks(_ surface:Surface) async {
    let copy = RemoteWindow(surface,host:"Test",offset:0)
    defer { copy.finish() }
    let image = NSImage(size:surface.size,flipped:false) { rect in
        NSColor.windowBackgroundColor.setFill()
        rect.fill()
        return true
    }
    let jpeg = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
    copy.decode(ImagePacket(surface:surface,number:1,jpeg:jpeg)!) { require(false,"First-click image") }
    await waitFor("The first-click test has a real image") { copy.frameID == 1 }
    let w = copy.window
    w.level = .floating
    w.orderFrontRegardless()
    w.layoutIfNeeded()
    let p = copy.view.convert(copy.view.location(CGPoint(x:0.5,y:0.5)),to:nil)
    func event(_ flags:NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with:.leftMouseDown,location:p,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                           windowNumber:w.windowNumber,context:nil,eventNumber:11,clickCount:1,pressure:1)!
    }
    require(!copy.view.acceptsFirstMouse(for:event()),"An inactive view-only copy cannot forward a first click")
    copy.access(true,grant:1)
    await waitFor("An exposed interactive copy accepts a deliberate first click") {
        copy.view.acceptsFirstMouse(for:event())
    }
    require(!copy.view.acceptsFirstMouse(for:event(.command)) &&
            !copy.view.acceptsFirstMouse(for:event(.control)),"Modified first clicks stay local")
    w.orderOut(nil)
    require(!copy.view.acceptsFirstMouse(for:event()),"An invisible copy cannot accept a first click")
}
