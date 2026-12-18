import AppKit
import ScreenCaptureKit

private var checks = 0
func require(_ passed: Bool, _ detail: String) {
    guard passed else { print("FAIL",detail); exit(1) }
    checks += 1
    print("PASS",detail)
}

@MainActor func waitFor(_ message: String, _ check: @escaping () -> Bool) async {
    for _ in 0..<160 {
        if check() { require(true,message); return }
        try? await Task.sleep(nanoseconds:60_000_000)
    }
    require(false,message)
}
@MainActor private func settle(_ milliseconds: UInt64 = 260) async {
    try? await Task.sleep(nanoseconds:milliseconds*1_000_000)
}

@MainActor private func own(_ window: NSWindow) async throws -> SCWindow {
    let content = try await SCShareableContent.currentProcess
    let match = content.windows.first { $0.windowID == CGWindowID(window.windowNumber) && $0.owningApplication?.processID == getpid() }
    guard let match else { throw CocoaError(.fileNoSuchFile) }
    return match
}

@MainActor private func snapshot(_ window: NSWindow, _ filename:String) async throws {
    await settle(360)
    let selection = try await own(window)
    let config = SCStreamConfiguration()
    config.width = Int(selection.frame.width*2)
    config.height = Int(selection.frame.height*2)
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    config.includeChildWindows = false
    let img = try await SCScreenshotManager.captureImage(contentFilter:SCContentFilter(desktopIndependentWindow:selection), configuration:config)
    let rep = NSBitmapImageRep(cgImage:img)
    try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:filename+".png"))
}

@MainActor private func mouse(_ window: RemoteWindow, _ kind:NSEvent.EventType, _ point:CGPoint) {
    let p = window.view.convert(window.view.location(point),to:nil)
    let e = NSEvent.mouseEvent(with:kind,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:window.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:0.5)!
    switch kind {
    case .leftMouseDown: window.view.mouseDown(with:e)
    case .leftMouseUp: window.view.mouseUp(with:e)
    case .leftMouseDragged: window.view.mouseDragged(with:e)
    default: window.view.mouseMoved(with:e)
    }
}

@MainActor private func click(_ win: RemoteWindow, _ p: CGPoint) {
    mouse(win,.leftMouseDown,p)
    mouse(win,.leftMouseUp,p)
}

@MainActor private func runWindows(_ host: NativeApp) async throws {
    frameChecks()
    updateChecks()
    gestureFeedbackChecks()
    addressingChecks()
    backgroundChecks()
    dockArtChecks()
    await dockChannelChecks()
    await viewerChecks()
    await hitChecks()
    try await peopleChecks()
    host.name = "Alex"
    require(!HostAccess(accessibility:false,pointer:true).ready &&
            !HostAccess(accessibility:true,pointer:false).ready &&
            HostAccess(accessibility:true,pointer:true).ready,"Host permission status checks both kinds of access")
    host.reviewPermissions()
    host.beginDemo()
    require(host.step == .permissions && !host.active,"Setup comes before opening any connection")
    try await snapshot(host.panel!,"permissions")
    await verificationChecks(host.panel!)
    host.finishPermissions()
    require(host.step == .start && !host.active,"Continue without host permissions for joining and examples")
    try await snapshot(host.panel!,"setup")
    host.beginHost()
    await waitFor("Direct room created on loopback") { host.testInvite != nil }
    try await snapshot(host.panel!,"invite")
    let first = WindowFixture(), second = WindowFixture()
    first.window.title = "Project A"
    second.window.title = "Project B"
    second.title.stringValue = "Map study"
    first.window.setFrameOrigin(NSPoint(x:30,y:100))
    second.window.setFrameOrigin(NSPoint(x:130,y:260))
    await settle()
    let a = try await own(first.window)
    let b = try await own(second.window)
    guard let share = host.sharing, let hub = host.hub,
          let one = share.captureForTest(a), let two = share.captureForTest(b) else {
        require(false,"Capture own windows")
        return
    }
    require(one != two && hub.surfaces.count == 2 && share.captureForTest(a) == nil,"Distinct same-app documents and duplicate refusal")

    // Keep the real capture, transport, AppKit guest windows, authorization
    // and input state machine. Replace only cross-process AX with controls
    // owned by this test. No system event is sent to another application.
    let fixtures = [one:first,two:second]
    let previousReset = hub.onReset
    hub.onReset = { s,id in previousReset(s,id); fixtures[s]?.controller.reset(id) }
    var calls = [Int:Int]()
    hub.onInput = { s,id,action in
        calls[s,default:0] += 1
        guard let f = fixtures[s] else { return "No fixture" }
        return f.controller.apply(action,by:id,to:f)
    }
    let guest = NativeApp()
    guest.name = "Sam"
    guest.joinMode = true
    guest.showPanel()
    guest.invite = host.testInvite!
    guest.join()
    await waitFor("Guest gets an authenticated return code") { guest.testReply != nil }
    host.reply = guest.testReply!
    host.answer()
    await waitFor("Six digits agree") { host.request != nil && guest.code.count == 6 && guest.code == host.request?.code }
    require(guest.windows?.windows.count == 0,"No window before host consent")
    try await snapshot(host.panel!,"admission")
    let user = host.request!.id
    host.decide(user,allow:false)
    var waitingFrames = 0
    await waitFor("Two live images in separate guest windows over direct QUIC and TLS") {
        waitingFrames += 1
        if waitingFrames == 28 || waitingFrames == 150 {
            print("Waiting for pictures",host.active,guest.active,host.message,guest.message,
                  hub.surfaces,guest.windows?.windows.mapValues { [$0.frameID,$0.info.version] } as Any,
                  share.captureStatus)
        }
        return (guest.windows?.windows[one]?.frameID ?? 0) > 0 && (guest.windows?.windows[two]?.frameID ?? 0) > 0
    }
    let winA = guest.windows!.windows[one]!, winB = guest.windows!.windows[two]!
    panelChecks(host,guest)
    try await snapshot(host.panel!,"hosting")
    host.showAccessCheck()
    await waitFor("Host can check permissions while connected") { host.panel?.attachedSheet != nil }
    try await snapshot(host.panel!.attachedSheet!,"access")
    host.checkingAccess = false
    await waitFor("Closing the check preserves the session") {
        host.panel?.attachedSheet == nil && host.step == .connected && guest.openCount == 2
    }
    require(winA.window.windowNumber != winB.window.windowNumber && winA.window.isVisible && winB.window.isVisible &&
            winA.window.styleMask.contains([.titled,.resizable,.miniaturizable,.closable]),"Separate movable native windows and local controls")
    let original = first.window.frame, other = winB.window.frame
    winA.window.setFrameOrigin(NSPoint(x:52,y:150))
    winA.window.setContentSize(NSSize(width:554,height:333))
    winA.window.layoutIfNeeded()
    require(first.window.frame == original && winB.window.frame == other,"Guest size and placement never resize or move the other windows")
    let testPoint = CGPoint(x:0.71,y:0.42)
    let norm = winA.view.normalized(winA.view.location(testPoint))!
    require(abs(norm.x-testPoint.x) < 0.00001 && abs(norm.y-testPoint.y) < 0.00001,"Guest resize and header mapping")
    require(winA.view.normalized(CGPoint(x:-10,y:-10)) == nil,"Letterbox rejection")
    let toggle = CGPoint(x:0.61,y:0.48)
    click(winA,toggle)
    await settle()
    require(calls.isEmpty && first.toggle.state == .off,"View-only clicks cannot edit")
    await waitFor("Guest marker arrives in document A") { share.hasMarker(one) }
    winB.pointer(testPoint)
    await waitFor("Guest marker follows to document B") { !share.hasMarker(one) && share.hasMarker(two) }
    hub.setAccess(user,allowed:true)
    await waitFor("Host grants interaction for the session") { winA.interactive && winB.interactive }
    mouse(winA,.leftMouseDown,toggle)
    mouse(winA,.leftMouseUp,toggle)
    await waitFor("Real NSView mouse methods route a click only to A") { first.toggle.state == .on && second.toggle.state == .off }
    let beforeB = winB.frameID
    let field = CGPoint(x:0.23,y:0.36)
    click(winB,field)
    winB.action("key",["k":"All"])
    for char in "Lighthouse" { winB.action("key",["text":String(char)]) }
    await waitFor("Guest edits B while A remains unchanged") { second.title.stringValue == "Lighthouse" && first.title.stringValue == "Field notes" }
    await waitFor("Edited pixels return to the correct guest") { winB.frameID > beforeB }
    let beforeA = winA.frameID
    first.subtitle.stringValue = "Copenhagen"
    first.subtitle.needsDisplay = true
    await waitFor("Host edits original normally while guest uses B") { winA.frameID > beforeA }
    winB.action("key",["k":"All"])
    winB.action("paste",["text":"North light"])
    await waitFor("Text paste with no host clipboard") { second.title.stringValue == "North light" }
    winB.action("down",["x":0.17,"y":0.48])
    winB.action("drag",["x":0.36,"y":0.48])
    winB.action("up",["x":0.38,"y":0.48])
    winB.action("wheel",["x":0.76,"y":0.75,"dir":1])
    await waitFor("Continuous slider drag and scroll") { second.scale.doubleValue > 0.69 && second.scrollCount > 0 }
    winB.action("down",["x":0.18,"y":0.74])
    winB.action("drag",["x":0.27,"y":0.76])
    winB.action("up",["x":0.29,"y":0.79])
    await waitFor("Completed canvas gesture") { second.gestureCount == 1 }
    hub.hostCursor(in:two,at:CGPoint(x:0.69,y:0.60))
    await waitFor("Host cursor visible on guest") { winB.view.hasCursor(0) }
    try await snapshot(winB.window,"guest")
    let oldGrant = winA.grant
    winA.action("down",["x":0.18,"y":0.74])
    await settle()
    hub.setAccess(user,allowed:false)
    await waitFor("Host revokes all windows immediately") { !winA.interactive && !winB.interactive }
    hub.setAccess(user,allowed:true)
    await waitFor("New access version") { winA.interactive && winA.grant != oldGrant }
    winA.action("up",["x":0.23,"y":0.71])
    let count = calls[one]
    func forged(_ version: Int, _ frame: Int, _ grant: Int) {
        guest.guest?.event(["t":"action","s":one,"v":version,"n":frame,"grant":grant,"op":"down","x":toggle.x,"y":toggle.y])
    }
    forged(winA.info.version,winA.frameID,oldGrant)
    forged(winA.info.version+1,winA.frameID,winA.grant)
    forged(winA.info.version,winA.frameID+100,winA.grant)
    await settle()
    require(first.gestureCount == 0 && calls[one] == count,"Cancelled drag and stale grant, geometry and frame rejected")
    // A freshly committed AppKit window may settle on different backing
    // geometry after initial capture. Compare B to its actual state just
    // before A's resize, not to a hard-coded startup revision.
    let version = winA.info.version, beforeResizeB = winB.info
    first.window.setContentSize(NSSize(width:800,height:460))
    await waitFor("Host resizing updates only A in place") {
        winA.info.version > version && winA.info.size == first.window.frame.size && winA.frameID > 0
    }
    require(guest.windows?.windows[one] === winA && guest.windows?.windows[two] === winB &&
            beforeResizeB == winB.info && winB.frameID > 0, "Window B retains its own original revision, geometry and image")
    winA.window.performClose(nil)
    await waitFor("Closing A locally leaves host A and guest B open") { winA.hidden && first.window.isVisible && winB.window.isVisible && hub.surfaces.count == 2 }
    require(guest.openCount == 1,"The panel counts open copies after a guest closes a document")
    winA.present()
    await waitFor("Reopen without a new share") { !winA.hidden && winA.frameID > 0 }
    winA.window.miniaturize(nil)
    await waitFor("Minimize pauses delivery") { winA.hidden }
    winA.window.deminiaturize(nil)
    await waitFor("Restore gets the latest picture") { !winA.hidden && winA.frameID > 0 }
    share.stop(one)
    await waitFor("Stop sharing only A") { guest.windows?.windows.count == 1 && !winA.window.isVisible && winB.window.isVisible }
    let a2 = try await own(first.window)
    let newID = share.captureForTest(a2)!
    await waitFor("A new selection opens another native window during the session") { (guest.windows?.windows[newID]?.frameID ?? 0) > 0 }
    require(newID != one,"Retired identities never reused")
    first.window.close()
    await waitFor("Closing the source retires only its copy") { guest.windows?.windows[newID] == nil && winB.window.isVisible }
    host.end()
    await waitFor("Teardown closes all guest windows and ends sharing") { !guest.active && !winB.window.isVisible && !host.active }
    require(host.panel?.isVisible == true && host.step == .start,"Ending a session returns to the open panel")
    second.window.close()
    guest.hidePanel()
    host.beginDemo()
    await waitFor("Try on this Mac uses its own private authenticated guest") { host.demo && host.step == .connected && host.room?.members.count == 2 }
    require(host.panel?.isVisible == true,"Demo session leaves the main window visible")
    try await snapshot(host.panel!,"try")
    host.examples()
    await waitFor("Two originals and two real guest windows without Accessibility") {
        host.sharing?.examples.count == 2 && host.windows?.windows.count == 2 &&
        host.windows!.windows.values.allSatisfy { $0.frameID > 0 && $0.interactive }
    }
    let ids = host.sharing!.examples.keys.sorted()
    let originalDoc = host.sharing!.examples[ids[0]]!, mirror = host.windows!.windows[ids[0]]!
    let otherDoc = host.sharing!.examples[ids[1]]!
    click(mirror,field)
    mirror.action("key",["k":"All"])
    mirror.action("paste",["text":"Garden"])
    await waitFor("The on-device example updates the intended original") {
        originalDoc.title.stringValue == "Garden" && otherDoc.title.stringValue == "North light"
    }
    click(mirror,toggle)
    await waitFor("On-device checkbox changes the original") { originalDoc.toggle.state == .on }
    host.sharing?.stop(ids[1])
    await waitFor("Stopping one example releases only that original") {
        host.windows?.windows.count == 1 && host.sharing?.examples.count == 1 && !otherDoc.window.isVisible
    }
    host.sharing?.stopAll()
    await waitFor("Example control and capture end together") {
        host.windows?.windows.isEmpty == true && host.hub?.controls(1) == false && !originalDoc.window.isVisible
    }
    host.end()
    require(host.room == nil && host.windows == nil && host.sharing == nil,"No session state after leave")
}

func runNativeTests(_ app: NativeApp) {
    Task { @MainActor in
        do {
            try await runWindows(app)
            print("PASS — \(checks) native window checks")
            exit(0)
        } catch {
            print("Integration error",error)
            exit(1)
        }
    }
}

@main
struct NativeTestApp {
    static func main() {
        setbuf(stdout,nil)
        DockWindowApp.runIfEmbedded()
        let app = NSApplication.shared
        let owner = NativeApp()
        app.setActivationPolicy(.accessory)
        startAddressReceiverIfNeeded()
        app.delegate = owner
        withExtendedLifetime(owner) { app.run() }
    }
}
