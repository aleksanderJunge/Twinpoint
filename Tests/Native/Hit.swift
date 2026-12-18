import AppKit

@MainActor func hitChecks() async {
    let bounds = CGRect(x:-120,y:32,width:800,height:600)
    let offset = bounds.offsetBy(dx:2,dy:-2)
    let far = bounds.offsetBy(dx:3,dy:0)
    require(MacWindow.uniqueFrame([far,offset],matching:bounds) == .success(1),
            "A unique frame matches across a two-point display border difference")
    require(MacWindow.uniqueFrame([bounds,offset],matching:bounds) == .failure(.ambiguous),
            "Near-identical windows cannot be substituted")
    require(MacWindow.uniqueFrame([far,.null],matching:bounds) == .failure(.moved),
            "Missing or moved windows are rejected")
    let target = WindowTarget(pid:99,id:77,app:"Test",bundle:"test",bounds:bounds)
    func row(_ window:UInt32, _ rect:CGRect, pid:Int32 = 99) -> [String:Any] {
        [kCGWindowNumber as String:window,kCGWindowOwnerPID as String:pid,
         kCGWindowLayer as String:0,kCGWindowBounds as String:rect.dictionaryRepresentation,
         kCGWindowIsOnscreen as String:true]
    }
    require(target.validateVisibleWindows([row(77,bounds),row(78,offset)]) == .ambiguous,
            "A sibling omitted by Accessibility still prevents ambiguous input")
    require(target.validateVisibleWindows([row(77,bounds,pid:100)]) == .hidden &&
            target.validateVisibleWindows([row(77,offset)]) == .moved,
            "Changed process or window geometry invalidates input")
    require(target.validateVisibleWindows([row(78,bounds,pid:100),row(77,bounds)]) == nil,
            "An unrelated rectangle is not an Accessibility identity")
    // No system events or pointer movements. Only the test process owns
    // these small nonactivating panels, and they never become key windows.
    guard let screen = NSScreen.screens.first else { require(false,"Test display"); return }
    let rect = CGRect(x:screen.visibleFrame.minX+24,y:screen.visibleFrame.maxY-132,width:160,height:100)
    func panel(_ rect:CGRect, ignores:Bool = false) -> NSPanel {
        let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],
                            backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = ignores
        panel.level = .floating
        panel.backgroundColor = ignores ? .clear : .windowBackgroundColor
        panel.isOpaque = !ignores
        panel.hasShadow = false
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        return panel
    }
    let base = panel(rect)
    let cover = panel(CGRect(x:rect.midX,y:rect.minY,width:80,height:100))
    let outline = panel(rect, ignores:true)
    let marker = MarkerOverlay()
    defer { marker.clear(); outline.close(); cover.close(); base.close() }
    let actual = CGRect(x:rect.minX,y:screen.frame.maxY-rect.maxY,width:rect.width,height:rect.height)
    let win = WindowTarget(pid:getpid(),id:CGWindowID(base.windowNumber),app:"Test",bundle:"test",bounds:actual)
    let left = CGPoint(x:actual.minX+40,y:actual.midY)
    let right = CGPoint(x:actual.minX+120,y:actual.midY)
    await waitFor("An uncovered point accepts clicks through a click-through outline") {
        win.receivesMouse(at:left)
    }
    require(!win.receivesMouse(at:right) && !win.receivesMouse(at:CGPoint(x:actual.maxX+1,y:actual.midY)),
            "An actual overlapping window or a point outside the source blocks input")
    marker.point(Member(id:1,name:"A",color:1),CGPoint(x:0.25,y:0.5))
    marker.point(Member(id:2,name:"B",color:2),CGPoint(x:0.75,y:0.5))
    require(marker.visibleTips(in:win) == [left],"Only the unobstructed guest pointer is visible")
    marker.present(actual)
    cover.orderOut(nil)
    await waitFor("Both pointers return through the marker overlay after uncovering the window") {
        marker.visibleTips(in:win).count == 2
    }
    marker.remove(1)
    require(marker.visibleTips(in:win) == [right],"Removing one pointer leaves the other visible")
}
