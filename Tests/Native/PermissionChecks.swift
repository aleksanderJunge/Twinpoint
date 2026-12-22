import AppKit

@MainActor func permissionLogicChecks() {
    let missing=HostAccess(accessibility:false,pointer:false),ready=HostAccess(accessibility:true,pointer:true)
    require(missing.shouldPromptOnLaunch(reviewed:false,hadControl:false,changedBuild:true),
            "First run uses the native request with no checklist")
    require(!missing.shouldPromptOnLaunch(reviewed:true,hadControl:false,changedBuild:true) &&
            !missing.shouldPromptOnLaunch(reviewed:true,hadControl:true,changedBuild:false),
            "No repeated startup requests for viewers or the same build")
    require(missing.shouldPromptOnLaunch(reviewed:true,hadControl:true,changedBuild:true) &&
            !ready.shouldPromptOnLaunch(reviewed:true,hadControl:true,changedBuild:true),
            "One new request after an update loses a previous grant")
    var calls = 0
    func postCheck() -> Bool { calls += 1; return true }
    require(!ControlPermission.pointerAllowed(trusted:false,preflight:postCheck) && calls == 0,
            "No premature pointer check while Accessibility is pending")
    require(ControlPermission.pointerAllowed(trusted:true,preflight:postCheck) && calls == 1,
            "Pointer authorization is checked after app control is granted")

    var access = HostAccess(accessibility:false,pointer:false)
    var prompts=[HostAccess]()
    let requests=HostVerification(prompt:{prompts.append($0)}, read:{ access })
    requests.request()
    requests.request()
    require(prompts == [access] && requests.needsSettings,"Repeated requests do not re-prompt macOS")
    access=HostAccess(accessibility:true,pointer:false)
    requests.refresh()
    requests.followGrant()
    requests.followGrant()
    require(prompts.count==2 && prompts.last==access,"One follow-up pointer prompt only after the Accessibility grant")
    access=HostAccess(accessibility:false,pointer:false)
    let check = HostVerification(read:{ access })
    check.verify(in:nil)
    require(check.result == .needsControl,"Missing control permission cannot pass verification")
    access = HostAccess(accessibility:true,pointer:false)
    check.verify(in:nil)
    require(check.result == .needsPointer,"An app-control grant alone cannot pass the pointer check")
    access = HostAccess(accessibility:true,pointer:true)
    check.verify(in:nil)
    require(check.result == .noReceipt,"Both permissions alone cannot claim a successful event delivery")
}

@MainActor func verificationChecks(_ panel:NSWindow) async {
    let sample=ControlTest()
    let ready=await sample.checkSampleLaunch()
    require(ready,"Separate signed sample opens a real offline WKWebView and reports untouched controls")
    permissionLogicChecks()
    var access=HostAccess(accessibility:true,pointer:true)
    let check=HostVerification(read:{access})
    check.refresh()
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

// Real NSWindow sheets and membership changes. Only the local TCC reader
// and the own-window test movement are replaced. Never show system prompts.
@MainActor func consentChecks() async {
    let host=NativeApp(), guest=NativeApp()
    var permission=HostAccess(accessibility:false,pointer:false)
    var prompts=0
    host.verification=HostVerification(deliver:{ event in
        NSApp.postEvent(NSEvent(cgEvent:event)!,atStart:true)
    },prompt:{ _ in prompts += 1 },read:{permission})
    defer { guest.end(); host.end(); guest.hidePanel(); host.hidePanel() }
    host.showPanel()
    host.beginHost()
    await waitFor("Ready for a permission test invitation") { host.testInvite != nil }
    guest.invite=host.testInvite!
    guest.join()
    await waitFor("Permission test guest returns a reply") { guest.testReply != nil }
    host.reply=guest.testReply!
    host.answer()
    await waitFor("Permission test admission") { host.request != nil && guest.code == host.request?.code }
    let member=host.request!.id
    let hub=host.hub!
    // A test-only surface keeps the real picker out of this admission.
    let surface=hub.register(title:"Private sample title",size:CGSize(width:340,height:130),interactive:true)!
    NSApp.activate(ignoringOtherApps:true)
    host.showPanel()
    host.decide(member,allow:true)
    await waitFor("Local Allow Interaction presents a single system request") {
        host.panel?.attachedSheet != nil && host.waitingForControl && prompts == 1
    }
    require(host.guestCount==0 && !hub.controls(member),"No admission while awaiting permission")
    host.checkingAccess=false
    await waitFor("Cancelling Settings drops the pending grant") { host.panel?.attachedSheet == nil }
    permission=HostAccess(accessibility:true,pointer:true)
    host.permissionTick()
    require(host.guestCount==0 && !hub.controls(member) && !host.waitingForControl,
            "An unrelated change to macOS permissions cannot admit a viewer")
    permission=HostAccess(accessibility:false,pointer:false)
    host.decide(member,allow:true)
    await waitFor("Review the same local request without prompting twice") { host.panel?.attachedSheet != nil }
    hub.retire(surface)
    _=hub.register(title:"Replacement",size:CGSize(width:340,height:130),interactive:true)
    permission=HostAccess(accessibility:true,pointer:true)
    await waitFor("A different set of windows cancels the pending grant") { host.panel?.attachedSheet == nil }
    require(host.guestCount==0 && !hub.controls(member),"Changing windows requires a fresh local decision")
    permission=HostAccess(accessibility:false,pointer:false)
    host.decide(member,allow:true)
    await waitFor("Saved consent awaits the same guest and window") { host.panel?.attachedSheet != nil }
    permission=HostAccess(accessibility:true,pointer:true)
    await waitFor("Returning from Settings finishes the authorized admission automatically") {
        host.guestCount==1 && hub.controls(member) && host.panel?.attachedSheet == nil
    }
    require(prompts == 1,"Only one Accessibility prompt for the entire launch")
}
