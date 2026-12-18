#if TYPING_TEST
import AppKit
import ApplicationServices

// Uses the production guest responder, TLS, grants, WindowInteraction and
// MacWindow. Only the source image is synthetic so no screen permission or
// access to a user's running apps is needed. All text is received by a
// separate, bundled process and independently read back by that process.
@MainActor func crossProcessTyping() async throws {
    guard AXIsProcessTrusted() else {
        if CommandLine.arguments.contains("--request") {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
            try await Task.sleep(nanoseconds:900_000_000)
        }
        print("BLOCKED — Enable only Twinpoint Typing Check in Privacy & Security → \(ControlPermission.pane).")
        exit(77)
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,
                                            attributes:[.posixPermissions:0o700])
    defer { try? FileManager.default.removeItem(at:directory) }
    let report = directory.appendingPathComponent("state")
    let lab = Process()
    lab.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Typing Lab.app/Contents/MacOS/WindowLab")
    lab.arguments = [report.path]
    try lab.run()
    defer { if lab.isRunning { lab.terminate() } }
    func read() -> Message {
        guard let bytes = try? Data(contentsOf:report),
              let state = try? JSONSerialization.jsonObject(with:bytes) as? Message else { return [:] }
        return state
    }
    await waitFor("Isolated test app and offline WebKit page ready") { read().num("id") > 0 }
    try await Task.sleep(nanoseconds:600_000_000)
    let id = CGWindowID(read().num("id"))
    let targetApp = "local.twinpoint.windows.typinglab"
    var target = WindowTarget(pid:lab.processIdentifier,id:id,app:"Typing Lab",bundle:targetApp,bounds:.zero)
    guard let bounds=target.geometry(), lab.isRunning,
          NSRunningApplication(processIdentifier:target.pid)?.bundleIdentifier == targetApp else {
        throw CocoaError(.fileReadCorruptFile)
    }
    target.bounds = bounds
    let host = try HostRoom(ip:"127.0.0.1",name:"Owner",nativeWindows:true)
    let hub = WindowHub(host)
    let interaction = WindowInteraction<MacWindow>()
    var failures = [String]()
    var delivered = 0
    hub.onInput = { _, who, input in
        guard lab.isRunning else { return InputResult("Test app exited") }
        let response: String?
        var receipt:EditReceipt?
        switch MacWindow.resolve(target:target,overlay:-1,markers:[]) {
        case .failure(let issue): response = issue.message
        case .success(let surface):
            response = interaction.apply(input,by:who,to:surface)
            receipt = surface.takeReceipt()
        }
        if let response { failures.append(response) } else { delivered += 1 }
        return InputResult(response,receipt:receipt)
    }
    hub.onReset = { _,id in interaction.reset(id) }
    host.start()
    defer { host.stop() }
    await waitFor("Loopback TLS listener ready") { host.invitation != nil }
    let guest = GuestRoom(invite:host.invitation!,name:"Tester",nativeWindows:true)
    let windows = RemoteWindows(guest)
    defer { guest.stop(); windows.end() }
    var code = "", visitor = 0
    host.sendUI = { packet in
        if let members = packet["requests"] as? [Message], let first = members.first,
           first.str("name") == "Tester" { visitor = first.num("id"); code = first.str("code") }
    }
    var reply = ""
    guest.sendUI = { packet in
        if packet.str("t") == "waiting" { reply = packet.str("code") }
        windows.receive(packet)
    }
    guest.start()
    await waitFor("Matched request and admission code") { visitor > 0 && !code.isEmpty && code == reply }
    host.admit(visitor)
    hub.setAccess(visitor,allowed:true)
    let s = hub.register(title:"Typing check",size:bounds.size,interactive:true)!
    let img = NSImage(size:bounds.size,flipped:false) { rect in
        NSColor.windowBackgroundColor.setFill()
        rect.fill()
        return true
    }
    let jpg = NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
    hub.picture(s,jpeg:jpg)
    await waitFor("Authorized interactive guest with acknowledged image") {
        windows.windows[s]?.frameID == 1 && windows.windows[s]?.interactive == true
    }
    let copy = windows.windows[s]!
    copy.window.setFrameOrigin(NSPoint(x:bounds.minX+35,y:labWindowBottom(bounds)+16))
    NSApp.activate(ignoringOtherApps:true)
    copy.present()
    await waitFor("Guest is key and original app remains in the background") {
        copy.window.isKeyWindow && copy.window.firstResponder === copy.view &&
        NSWorkspace.shared.frontmostApplication?.processIdentifier != target.pid
    }
    func point(_ x:CGFloat, _ y:CGFloat) -> CGPoint {
        CGPoint(x:x/bounds.width,y:1-y/bounds.height)
    }
    func focusViewer() async {
        if !copy.window.isKeyWindow || copy.window.firstResponder !== copy.view {
            print("Viewer lost focus before next test. Original active:",
                NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid)
            NSApp.activate(ignoringOtherApps:true)
            copy.present()
            await waitFor("Guest copy regained focus") { copy.window.isKeyWindow && copy.window.firstResponder === copy.view }
        }
    }
    func keystroke(_ text:String, _ code:UInt16, flags:NSEvent.ModifierFlags = []) {
        let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,
            context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)!
        if flags.contains(.command) {
            require(copy.view.performKeyEquivalent(with:e),"Guest routes its local select-all shortcut")
        } else { copy.window.sendEvent(e) }
    }
    func commit(_ text:String) {
        copy.view.insertText(text,replacementRange:NSRange(location:NSNotFound,length:0))
    }
    var failed = [String]()
    func check(_ label:String,_ matches:()->Bool) async {
        for _ in 0..<35 {
            try? await Task.sleep(nanoseconds:50_000_000)
            if matches() { print("PASS",label); failures.removeAll(); return }
        }
        failed.append(label)
        let reading = read()
        print("FAIL",label,Array(Set(failures)),hub.status(visitor)?.lastRejection ?? "",
              "delivered",delivered,"key",copy.window.isKeyWindow,
              "lengths",["field","editor","search","web","notes"].map { reading.str($0).utf16.count },
              "events",reading.num("edits"))
        failures.removeAll()
    }
    click(copy, point(80,355))
    keystroke("a",0)
    keystroke("b",11)
    keystroke("c",8)
    await check("AppKit keyDown → NSTextField matches abc") { read().str("field") == "abc" }
    await focusViewer()
    keystroke("\u{7f}",51)
    commit("é")
    await check("Backspace and composed input") { read().str("field") == "abé" }
    await focusViewer()
    keystroke("a",0,flags:.command)
    commit("Café 🌊")
    await check("Select all and Unicode replacement") { read().str("field") == "Café 🌊" }
    await focusViewer()
    click(copy,point(120,292))
    commit("first")
    keystroke("\r",36)
    commit("second")
    await check("Multiline NSTextView with Return") { read().str("editor") == "first\nsecond" }
    await focusViewer()
    click(copy,point(270,419))
    commit("top")
    await check("Search field in the upper 36 points") { read().str("search") == "top" }
    await focusViewer()
    click(copy,point(94,180))
    keystroke("a",0)
    commit("bc")
    await check("WebKit search field updates the DOM") { read().str("web") == "abc" }
    await check("The web page received an input event") { read().num("edits") > 0 }
    await focusViewer()
    click(copy,point(94,112))
    commit("clear\nsky")
    await check("WebKit textarea") { read().str("notes") == "clear\nsky" }
    let beforeProtected=read()
    await focusViewer()
    click(copy,point(70,28))
    commit("never")
    try await Task.sleep(nanoseconds:400_000_000)
    await check("Secure input refused without stale field edits") {
        let after=read()
        return after.flag("protected") && !failures.isEmpty &&
            ["field","editor","search","web","notes"].allSatisfy { beforeProtected.str($0) == after.str($0) }
    }
    try Data().write(to:URL(fileURLWithPath:report.path+".cover"))
    await waitFor("Same-process window in front of shared document") { read().flag("covered") }
    await focusViewer()
    click(copy,point(318,28))
    await check("Covered checkbox in selected window") { read().flag("marked") }
    await focusViewer()
    click(copy,point(100,355))
    keystroke("a",0,flags:.command)
    commit("Behind")
    await check("Covered document only, unrelated sibling unchanged") {
        read().str("field") == "Behind" && read().str("sibling").isEmpty
    }
    hub.setAccess(visitor,allowed:false)
    await waitFor("Grant revoked") { !copy.interactive }
    commit("forbidden")
    try await Task.sleep(nanoseconds:300_000_000)
    await check("No editing after revocation or owner focus theft") {
        read().str("field") == "Behind" && read().str("sibling").isEmpty && copy.window.isKeyWindow
    }
    if !failed.isEmpty { throw CocoaError(.validationMultipleErrors) }
}

@MainActor private func labWindowBottom(_ bounds:CGRect) -> CGFloat {
    (NSScreen.screens.first?.frame.maxY ?? 0) - bounds.maxY
}
#endif
