import AppKit

final class Coordinator: NSObject, NSApplicationDelegate {
    var primary: Desktop?
    var companion: Desktop?
    private var original: NSRect?
    private var statusItem: NSStatusItem?
    private var sharedApp: String?
    private var permitted: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appMenu = NSMenu()
        menu.addItem(withTitle: "Twinpoint", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "About Twinpoint", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Twinpoint", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Twinpoint", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (name, key, selector) in [("Undo","z","undo:"), ("Cut","x","cut:"), ("Copy","c","copy:"), ("Paste","v","paste:"), ("Select All","a","selectAll:")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let windowMenu = NSMenu(title: "Window")
        menu.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Stop Sharing", action: #selector(stopSharing), keyEquivalent: "S").target = self
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu
        let space = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            space.addObserver(self, selector: #selector(stopSharing), name: name, object: nil)
        }
        primary = Desktop(self)
        #if UITEST
        renderTests(self)
        #else
        primary?.show()
        NSApp.activate(ignoringOtherApps: true)
        #endif
    }

    func openCompanion(_ invitation: Invitation) {
        guard let window = primary?.window, companion == nil else { return }
        let second = Desktop(self, companion: true)
        second.companionInvite = invitation
        companion = second
        let space = window.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        if !window.styleMask.contains(.fullScreen) {
            original = window.frame
            let w = max(552,min(920,(space.width-36)/2))
            let h = min(790, space.height-32)
            window.setFrame(CGRect(x:space.minX+12,y:space.midY-h/2,width:w,height:h), display:true)
            second.window.setFrame(CGRect(x:space.maxX-w-12,y:space.midY-h/2,width:w,height:h), display:true)
        }
        #if !UITEST
        second.show()
        #endif
    }

    func dismissCompanion() {
        if let second = companion {
            companion = nil
            second.window.close()
        }
        if let original {
            primary?.window.setFrame(original, display:true)
            self.original = nil
        }
    }

    func closed(_ desktop: Desktop) {
        if desktop === primary { NSApp.terminate(nil) }
        else if desktop === companion {
            companion = nil
            if primary?.host?.demo == true { primary?.end("The two-window demo has ended.") }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        primary?.end()
    }

    func status(app: String?) {
        sharedApp = app
        if app == nil {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            permitted = nil
            return
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "Twinpoint sharing")
        rebuild()
    }

    func control(_ name: String?) { permitted = name; rebuild() }

    func rebuild() {
        guard let sharedApp, let statusItem else { return }
        let menu = NSMenu()
        menu.addItem(withTitle: "Sharing \(sharedApp)", action: nil, keyEquivalent: "")
        if let permitted {
            menu.addItem(withTitle: "Revoke presses for \(permitted)", action: #selector(revoke), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "Stop sharing", action: #selector(stopSharing), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show Twinpoint", action: #selector(show), keyEquivalent: "").target = self
        statusItem.button?.title = permitted == nil ? "" : " Control"
        statusItem.menu = menu
    }

    @objc func show() { primary?.show(); NSApp.activate(ignoringOtherApps: true) }
    @objc func revoke() { primary?.host?.setControl(nil) }
    @objc func stopSharing() { primary?.stopSurface() }
}

let application = NSApplication.shared
let coordinator = Coordinator()
application.setActivationPolicy(.regular)
application.delegate = coordinator
application.run()
