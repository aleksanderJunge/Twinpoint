import AppKit

@MainActor func verificationChecks(_ panel:NSWindow) async {
    var calls = 0
    func postCheck() -> Bool { calls += 1; return true }
    require(!ControlPermission.pointerAllowed(trusted:false,preflight:postCheck) && calls == 0,
            "No premature pointer check while Accessibility is pending")
    require(ControlPermission.pointerAllowed(trusted:true,preflight:postCheck) && calls == 1,
            "Pointer authorization is checked after app control is granted")

    var access = HostAccess(accessibility:false,pointer:false)
    let check = HostVerification(read:{ access })
    check.verify(in:nil)
    require(check.result == .needsControl,"Missing control permission cannot pass verification")
    access = HostAccess(accessibility:true,pointer:false)
    check.verify(in:nil)
    require(check.result == .needsPointer,"An app-control grant alone cannot pass the pointer check")
    access = HostAccess(accessibility:true,pointer:true)
    check.verify(in:nil)
    require(check.result == .noReceipt,"Both permissions alone cannot claim a successful event delivery")

    let before = panel.acceptsMouseMovedEvents
    func enqueue(_ token:Int64) {
        // Only the test process's local event queue. No CG posting.
        let top = NSScreen.screens.first!.frame.maxY
        let frame = CGRect(x:panel.frame.minX,y:top-panel.frame.maxY,width:panel.frame.width,height:panel.frame.height)
        let target = WindowTarget(pid:getpid(),id:CGWindowID(panel.windowNumber),app:"Fixture",bundle:"fixture",bounds:frame)
        let event = WindowPointer.mouse(.mouseMoved,at:CGPoint(x:frame.midX,y:frame.midY),target:target,number:1,clicks:1)!
        event.setIntegerValueField(.eventSourceUserData,value:token)
        NSApp.postEvent(NSEvent(cgEvent:event)!,atStart:true)
    }
    check.listenForTest(in:panel,token:77)
    enqueue(99)
    try? await Task.sleep(nanoseconds:100_000_000)
    require(check.result == .checking,"Unrelated movement cannot satisfy the receipt check")
    enqueue(77)
    await waitFor("Only a matching local event confirms verification") { check.result == .passed }
    require(panel.acceptsMouseMovedEvents == before,"Verification restores previous mouse tracking")
    access = HostAccess(accessibility:false,pointer:false)
    check.refresh()
    require(check.result == .idle && check.access?.ready == false,"A changed permission clears prior verification")
    access = HostAccess(accessibility:true,pointer:true)
    check.listenForTest(in:panel,token:78)
    await waitFor("An unreceived test event times out cleanly") { check.result == .noReceipt }
    check.listenForTest(in:panel,token:79)
    check.stop()
    require(check.result == .idle && panel.acceptsMouseMovedEvents == before,"Leaving setup cancels the test")

    var deliveries = 0
    let automatic=HostVerification(deliver:{ event in
        deliveries += 1
        NSApp.postEvent(NSEvent(cgEvent:event)!,atStart:true)
    },read:{access})
    access = HostAccess(accessibility:false,pointer:false)
    automatic.verifyWhenReady(in:panel)
    automatic.returnedFromSettings()
    access = HostAccess(accessibility:true,pointer:true)
    automatic.verifyWhenReady(in:nil)
    require(deliveries == 0 && automatic.result == .idle,"Defer verification until the sheet is key")
    NSApp.activate(ignoringOtherApps:true)
    panel.makeKeyAndOrderFront(nil)
    await waitFor("Setup is active again") { panel.isKeyWindow && NSApp.isActive }
    automatic.verifyWhenReady(in:panel)
    await waitFor("Returning from Settings automatically verifies pointer delivery") { automatic.result == .passed }
    automatic.verifyWhenReady(in:panel)
    require(deliveries == 1,"Repeated permission polling does not generate extra events")
    access = HostAccess(accessibility:false,pointer:false)
    automatic.verifyWhenReady(in:panel)
    require(automatic.result == .idle && automatic.access?.ready == false,"Revocation clears the verified state automatically")
    automatic.stop()
}
