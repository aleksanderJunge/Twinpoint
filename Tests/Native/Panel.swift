import AppKit

// Run after both streams have reached the guest in the direct session.
@MainActor func panelChecks(_ host: NativeApp, _ guest: NativeApp) {
    guard let main = host.panel, let other = guest.panel, let menu = host.statusItem?.menu else {
        require(false,"Host and guest panels and status menu exist")
        return
    }
    require(main.isVisible && other.isVisible && host.step == .connected && guest.step == .connected,
            "Admission and incoming streams leave both panels open")
    require(host.guestCount == 1 && host.sharedCount == 2 && host.canAddWindow &&
            guest.sharedCount == 2 && guest.openCount == 2,"Panel counts track both sides of the session")
    require(main.styleMask.contains([.closable,.miniaturizable]) && !main.isReleasedWhenClosed,
            "The session panel can close and minimize without being destroyed")
    main.performClose(nil)
    host.hub?.onChange()
    require(!main.isVisible && host.active,"A session refresh respects a manually closed panel")
    host.menuNeedsUpdate(menu)
    let index = menu.indexOfItem(withTitle:"Show Twinpoint")
    require(index >= 0 && menu.item(withTitle:"Check Sharing Permissions…") != nil,
            "The host can always reopen Twinpoint or verify access")
    menu.performActionForItem(at:index)
    require(main.isVisible && host.panel === main && host.step == .connected,
            "Show Twinpoint reopens the same host panel without resetting the session")
    other.performClose(nil)
    guest.windows?.changed()
    require(!other.isVisible && guest.openCount == 2,"Closing the panel leaves remote windows open")
    _ = guest.applicationShouldHandleReopen(NSApp,hasVisibleWindows:true)
    require(other.isVisible && guest.panel === other && guest.openCount == 2,
            "Dock reopen restores the guest panel even with visible copies")
}
