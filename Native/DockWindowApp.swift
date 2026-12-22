import AppKit

// This entry point only runs in a bundled viewer. It has no listener,
// invitation, update check, permission prompt or persistent document state.
@MainActor final class DockWindowApp: NSObject, NSApplicationDelegate {
    private let slot:Int
    private let channel = DockChannel(read:.standardInput,write:.standardOutput)
    private let copies = RemoteWindows(nil)
    private var configured = false
    private var closing = false
    private var copy: RemoteWindow? { copies.windows.values.first }

    static func runIfEmbedded() {
        guard let slot = Bundle.main.object(forInfoDictionaryKey:"TwinpointWindowSlot") as? Int else { return }
        guard (1...Surface.limit).contains(slot), CommandLine.arguments.dropFirst() == ["--shared-window"],
              let parent = NSRunningApplication(processIdentifier:getppid())?.bundleURL,
              parent.resolvingSymlinksInPath().path == Bundle.main.bundleURL.deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath().path
              else { exit(0) }
        let app = NSApplication.shared
        let owner = DockWindowApp(slot:slot)
        #if OFFSCREEN_TEST
        app.setActivationPolicy(.accessory)
        #else
        app.setActivationPolicy(.regular)
        #endif
        app.delegate = owner
        withExtendedLifetime(owner) { app.run() }
        exit(0)
    }

    private init(slot:Int) { self.slot = slot; super.init() }

    func applicationDidFinishLaunching(_ note:Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        #if !OFFSCREEN_TEST
        installMenus()
        #endif
        copies.initialOffset = slot-1
        copies.send = { [weak self] event in self?.send(event) }
        copies.onError = { [weak self] _ in self?.exitWindow() }
        channel.onData = { [weak self] bytes in self?.receive(bytes) }
        channel.onEnd = { [weak self] in self?.exitWindow() }
        channel.start()
    }

    private func send(_ packet:Message) {
        if !closing, let bytes = json(packet) { channel.send(bytes) }
    }

    private func receive(_ data:Data) {
        guard !closing else { return }
        if data.first == 0x84 {
            guard copy != nil else { exitWindow(); return }
            copies.receiveImage(data)
            return
        }
        guard let m = try? JSONSerialization.jsonObject(with:data) as? Message else { exitWindow(); return }
        let type = m.str("t")
        if !configured {
            guard type == "configure", m.num("id") > 0 else { exitWindow(); return }
            configured = true
            copies.focusFirst = m.flag("focus")
            copies.receive(["t":"self","id":m.num("id")])
            return
        }
        switch type {
        case "present": showCopy()
        case "roster","access","marker","feedback","selection":
            copies.receive(m)
        case "surface":
            let first = copy == nil
            guard first || copy?.info.id == m.num("s") else { exitWindow(); return }
            copies.receive(m)
            guard let remote = copy else { exitWindow(); return }
            if first {
                #if !OFFSCREEN_TEST
                let icon = DockArtwork.icon(remote.info.icon)
                NSApp.applicationIconImage = icon
                NSApp.dockTile.display()
                remote.window.miniwindowImage = icon
                #endif
                remote.onClose = { [weak self] in
                    DispatchQueue.main.async { self?.exitWindow() }
                }
                #if !NATIVE_TEST
                if copies.focusFirst { showCopy() }
                #endif
                send(["t":"ready","s":remote.info.id])
            }
        #if NATIVE_TEST
        case "typingStep":
            guard let copy else { return }
            Task { @MainActor in await typeInFixture(copy, step:m.str("step"),wire:m.flag("wire")) }
        case "testClose": copy?.window.performClose(nil)
        case "testMinimize": copy?.window.miniaturize(nil)
        case "testClick":
            guard let copy else { return }
            for type:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
                let p = copy.view.convert(copy.view.location(CGPoint(x:0.3,y:0.5)),to:nil)
                guard let e = NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],
                     timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:copy.window.windowNumber,
                     context:nil,eventNumber:1,clickCount:1,pressure:0.5) else { return }
                if type == .leftMouseDown { copy.view.mouseDown(with:e) } else { copy.view.mouseUp(with:e) }
            }
        #endif
        default: exitWindow()
        }
    }

    @objc private func showCopy() {
        guard let copy else { return }
        #if !NATIVE_TEST
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps:true)
        #endif
        copy.present()
    }
    @objc private func showSession() { send(["t":"session"]) }
    private func exitWindow() {
        guard !closing else { return }
        closing = true
        channel.close()
        copies.end()
        NSApp.terminate(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        showCopy()
        return false
    }
    func applicationWillTerminate(_ notification:Notification) {
        closing = true
        channel.close()
        copies.end()
    }
    func applicationDockMenu(_ sender:NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle:copy?.info.title ?? "Shared window",action:#selector(showCopy),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Show Twinpoint",action:#selector(showSession),keyEquivalent:"").target = self
        return menu
    }

    private func installMenus() {
        let main = NSMenu()
        func submenu(_ title:String) -> NSMenu {
            let menu = NSMenu(title:title)
            main.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = menu
            return menu
        }
        let app = submenu("Twinpoint Window")
        app.addItem(withTitle:"Show Twinpoint",action:#selector(showSession),keyEquivalent:"0").target = self
        app.addItem(withTitle:"Hide This Window",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit This Copy",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = submenu("Edit")
        for (name,key,action) in [("Copy","c","copy:"),("Paste","v","paste:"),("Select All","a","selectAll:")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        let window = submenu("Window")
        window.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        window.addItem(withTitle:"Zoom",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        window.addItem(withTitle:"Close This Copy",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        window.addItem(withTitle:"Toggle Original Title Bar",action:#selector(RemoteView.toggleHeader(_:)),keyEquivalent:"")
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }
}
