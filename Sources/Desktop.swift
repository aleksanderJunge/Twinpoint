import AppKit
import WebKit
import UniformTypeIdentifiers
import ApplicationServices

private final class DragBar: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.zoom(nil) }
        else { window?.performDrag(with: event) }
    }
}

private final class LocalWebView: WKWebView {
    var acceptApp: ((URL) -> Void)?
    func app(_ sender: NSDraggingInfo) -> URL? {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL], urls.count == 1,
              let url = urls.first, ["app","py"].contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        app(sender) != nil ? .copy : super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        app(sender) != nil ? .copy : super.draggingUpdated(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        app(sender) != nil || super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let url = app(sender) { acceptApp?(url); return true }
        return super.performDragOperation(sender)
    }
}

// Only bundled HTML runs in the web view. Guests never receive a native bridge
// or access to a host action. A participant's packets terminate in HostRoom.
final class Desktop: NSObject, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    let window: NSWindow
    let capture = Capture()
    private var virtual:VirtualDesk?
    private let web: LocalWebView
    var webView: WKWebView { web }
    weak var coordinator: Coordinator?
    var host: HostRoom?
    var guest: GuestRoom?
    var isCompanion = false
    var companionInvite: Invitation?
    var loaded = false
    var busy: Bool { host != nil || guest != nil }
    private var showingDialog = false
    private var copyChange: Int?
    private var closing = false
    private var page: URL { Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "UI")! }

    init(_ coordinator: Coordinator, companion: Bool = false) {
        self.coordinator = coordinator
        isCompanion = companion
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let frame = NSRect(x: 0, y: 0, width: 1080, height: 705)
        web = LocalWebView(frame: frame, configuration: configuration)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = companion ? "Twinpoint • Guest" : "Twinpoint"
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .aqua)
        window.minSize = NSSize(width: 552, height: 510)
        window.backgroundColor = NSColor(srgbRed: 0.97, green: 0.97, blue: 0.95, alpha: 1)
        window.center()
        window.delegate = self
        let root = NSView(frame: frame)
        web.autoresizingMask = [.width,.height]
        web.registerForDraggedTypes([.fileURL])
        web.acceptApp = { [weak self] url in
            guard let self, self.host != nil else { self?.notice("Open a room to share an app."); return }
            if url.pathExtension.lowercased()=="py" {
                self.startVirtual("python",dropped:url)
                return
            }
            guard let app = self.apps.first(where: { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }) else {
                self.notice("Open the app first, then drag it here again.")
                return
            }
            self.choose(app.processIdentifier)
        }
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "twinpoint")
        root.addSubview(web)
        let bar = DragBar(frame: NSRect(x: 76, y: frame.height-36, width: 118, height: 36))
        bar.autoresizingMask = [.minYMargin]
        root.addSubview(bar)
        window.contentView = root
        capture.notify = { [weak self] in self?.notice($0) }
        capture.setStatus = { [weak self] app in self?.coordinator?.status(app: app) }
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allow = action.targetFrame?.isMainFrame == true && action.request.url == page
        decisionHandler(allow ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        end()
        if !closing { webView.reload() }
    }

    func deliver(_ packet: Message) {
        guard loaded, !closing else { return }
        web.callAsyncJavaScript("window.receive(packet)", arguments: ["packet": packet],
                                in: nil, in: .page, completionHandler: nil)
    }

    func notice(_ text: String) { deliver(["t": "notice", "text": text]) }

    func home(_ reason: String = "") {
        deliver(["t": "initial", "networks": Invitation.interfaces(), "message": reason, "native": true,
                 "vmAvailable":VirtualDesk.bundled != nil])
    }

    func end(_ reason: String = "") {
        if let host {
            stopSurface()
            capture.host = nil
            host.stop()
            self.host = nil
            clearClipboard()
            coordinator?.dismissCompanion()
        }
        guest?.stop()
        guest = nil
        if !closing {
            if isCompanion {
                if let parent = coordinator?.primary, parent.host?.demo == true {
                    parent.end(reason.isEmpty ? "The two-window demo has ended." : reason)
                } else { coordinator?.dismissCompanion() }
            }
            else { home(reason) }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !isCompanion, let host, host.members.count > 1 || host.board.sharing {
            return confirm("End this room?", "Everyone will disconnect. Notes and ink are only kept while the room is open.", "End room")
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        closing = true
        end()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "twinpoint")
        coordinator?.closed(self)
    }

    private func open(_ ip: String, name: String, demo: Bool) {
        guard !busy else { return }
        guard Invitation.interfaces().contains(where: { $0["ip"] == ip }) else {
            home("That network address has changed. Pick a current one.")
            return
        }
        do {
            let room = try HostRoom(ip: ip, name: name.isEmpty ? "Host" : name, demo: demo)
            host = room
            capture.host = room
            room.sendUI = { [weak self] m in self?.deliver(m) }
            room.onOpen = { [weak self] invite in
                guard let self else { return }
                if demo { self.coordinator?.openCompanion(invite) }
            }
            room.onProblem = { [weak self] reason in self?.end(reason) }
            room.onOverlay = { [weak self] m in self?.capture.draw(m) }
            room.onPress = { [weak self] p in
                guard let self else { return "Sharing ended." }
                return self.capture.press(p)
            }
            room.onControlChange = { [weak self] name in self?.coordinator?.control(name) }
            room.start()
        } catch { end("Couldn’t start this room. " + error.localizedDescription) }
    }

    func join(_ invite: Invitation, name: String) {
        guard !busy else { return }
        let client = GuestRoom(invite: invite, name: name.isEmpty ? "Guest" : name)
        guest = client
        client.sendUI = { [weak self] m in self?.deliver(m) }
        client.onEnd = { [weak self] reason in self?.end(reason) }
        client.start()
    }

    private var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func appTray() {
        let list: [Message] = apps.map { app in
            var item: Message = ["name": app.localizedName ?? "App", "pid": Int(app.processIdentifier)]
            if let icon = app.icon {
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)
                if let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = ctx
                    icon.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96))
                    NSGraphicsContext.restoreGraphicsState()
                    item["icon"] = rep.representation(using: .png, properties: [:])?.base64EncodedString()
                }
            }
            return item
        }
        deliver(["t": "apps", "apps": list])
    }

    private func choose(_ pid: pid_t?) {
        guard host != nil, virtual == nil, capture.target == nil else { notice("Stop the current share before switching windows."); return }
        if let pid {
            guard let app = apps.first(where: { $0.processIdentifier == pid }) else {
                notice("That app is no longer open.")
                return
            }
            notice("Choose a window from " + (app.localizedName ?? "that app") + ".")
        }
        capture.pick(only: pid)
    }

    func stopSurface() {
        if let vm=virtual {
            virtual=nil
            host?.onVirtualInput=nil
            vm.stop()
            host?.surface("")
            coordinator?.status(app:nil)
        } else if host != nil { capture.stop() }
    }

    private func startVirtual(_ mode:String,dropped:URL?=nil) {
        guard let host,virtual==nil,!host.board.sharing,!capture.isPicking,
              VirtualDesk.modes.contains(mode),let folder=VirtualDesk.bundled else{
            notice("A virtual desk requires an available Apple silicon host.")
            return
        }
        var program:Data?
        if mode=="python" || mode=="raw" {
            let file:URL
            let message="Only run a trusted single-file Tkinter app (up to 256 KB). A copy runs inside Linux. Everyone in this room can see and interact with it. Never include secrets."
            if let dropped {
                guard confirm("Run \(dropped.lastPathComponent) inside Linux?", message, "Run in VM") else{return}
                file=dropped
            } else {
                let panel=NSOpenPanel()
                panel.title="Open in disposable Linux desktop"
                panel.message=message
                panel.prompt="Run in VM"
                panel.allowedContentTypes=[UTType(filenameExtension:"py") ?? .pythonScript]
                panel.canChooseDirectories=false
                panel.allowsMultipleSelection=false
                guard panel.runModal() == .OK, let selection=panel.url else{return}
                file=selection
            }
            guard file.isFileURL, file.pathExtension.lowercased()=="py",
                  let info=try? file.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
                  info.isRegularFile==true,let size=info.fileSize,size>0,size<=262144,
                  let handle=try? FileHandle(forReadingFrom:file) else{
                notice("Choose a single .py file up to 256 KB.")
                return
            }
            defer{try? handle.close()}
            guard let bytes=try? handle.read(upToCount:262145),bytes.count==size,
                  String(data:bytes,encoding:.utf8) != nil,!bytes.contains(0) else{
                notice("The app must be a UTF-8 Python source file.")
                return
            }
            program=bytes
        }
        guard self.host === host,virtual==nil,!host.board.sharing else{return}
        let app=VirtualDesk(mode:mode,folder:folder,program:program)
        let label=["poster":"Poster studio","desk":"Linux desk","python":"Tkinter app","raw":"Linux app"][mode]!
        virtual=app
        host.onVirtualInput={ [weak app] event in app?.input(event) }
        app.onFrame={ [weak self,weak app] data in
            guard let self,let app,self.virtual === app else{return}
            self.host?.frame(data)
        }
        app.onEnd={ [weak self,weak app] reason in
            guard let self,let app,self.virtual === app else{return}
            self.stopSurface();self.notice(reason)
        }
        host.surface(label,aspect:1.6,virtual:mode)
        coordinator?.status(app:label)
        do {try app.start()}
        catch {stopSurface();notice("Could not start the Linux guest. "+error.localizedDescription)}
    }

    #if UITEST
    var testSnapshot:Data? {virtual?.snapshot()}
    #endif
    private func exportImage() {
        guard let virtual, let image=virtual.snapshot() else{notice("Wait for the Linux display to appear.");return}
        let save=NSSavePanel()
        save.nameFieldStringValue=virtual.mode=="poster" ? "Poster.png":"Virtual desk.png"
        save.allowedContentTypes=[.png]
        save.title="Save a snapshot"
        save.beginSheetModal(for:window) { [weak self] answer in
            guard answer == .OK,let url=save.url else{return}
            do{try image.write(to:url,options:.atomic);self?.notice("Saved the snapshot.")}
            catch{self?.notice("Couldn’t save the snapshot. "+error.localizedDescription)}
        }
    }

    private func confirm(_ title: String, _ text: String, _ action: String) -> Bool {
        guard !showingDialog else { return false }
        showingDialog = true
        defer { showingDialog = false }
        let panel = NSAlert()
        panel.alertStyle = .warning
        panel.messageText = title
        panel.informativeText = text
        panel.addButton(withTitle: "Cancel")
        panel.addButton(withTitle: action)
        return panel.runModal() == .alertSecondButtonReturn
    }

    private func authorize(_ id: Int) {
        guard let room = host, let member = room.members[id], id > 0,
              let target = capture.target, room.board.sharing else { return }
        guard target.supportsPress else { notice("Presses are disabled for this app."); return }
        let epoch = room.board.epoch
        guard confirm("Allow \(member.name) to press controls in \(target.app)?",
          "For 60 seconds, this person can activate supported buttons, checkboxes and radio buttons in the chosen window. These actions can change data or send information. Only allow someone you trust. Keep that window in front. Use the Twinpoint menu bar item to revoke access or stop sharing.\n\nmacOS may ask for Accessibility access. That permission is broad and is optional.",
          "Allow for 60 seconds") else { return }
        guard host === room, room.board.epoch == epoch, room.members[id] != nil else { return }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        guard AXIsProcessTrustedWithOptions([key: true] as CFDictionary) else {
            notice("If you grant Accessibility access, open People and allow presses again.")
            return
        }
        room.setControl(id)
        notice("Bring the shared window to the front. Revoke from the menu bar at any time.")
    }

    private func clearClipboard() {
        if let copyChange, copyChange == NSPasteboard.general.changeCount { NSPasteboard.general.clearContents() }
        copyChange = nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !closing, message.frameInfo.isMainFrame, message.webView === web,
              message.frameInfo.request.url == page, let m = message.body as? Message else { return }
        let t = m.str("t")
        let name = clean(m.str("name"), limit: 24)
        switch t {
        case "ready":
            loaded = true
            if let companionInvite { join(companionInvite, name: "Sam") }
            else { home() }
        case "refresh" where !busy: home()
        case "demo" where !busy && !isCompanion: open("127.0.0.1", name: name.isEmpty ? "Alex" : name, demo: true)
        case "host" where !busy && !isCompanion: open(m.str("ip"), name: name, demo: false)
        case "join" where !busy:
            guard let invite = Invitation(m.str("invite")) else { home("Paste the complete private invite from the host."); return }
            join(invite, name: name)
        case "leave": end()
        default:
            if let guest { guest.event(m); return }
            guard let host else { return }
            let id = m.num("id")
            switch t {
            case "pad" where host.demo:
                // Only the fixed demo navigation controls cross between local
                // views. They are never system events or network key presses.
                let key = m.str("key")
                if ["ArrowUp","ArrowDown","ArrowLeft","ArrowRight","Space","reset"].contains(key) {
                    coordinator?.companion?.deliver(["t": "pad", "key": key, "down": m.flag("down")])
                }
            case "admit": host.admit(id)
            case "remove": host.remove(id)
            case "rotate": clearClipboard(); host.rotate()
            case "copy":
                if let invite = host.invitation, !host.demo {
                    let paste = NSPasteboard.general
                    paste.clearContents()
                    paste.setString(invite.text, forType: .string)
                    copyChange = paste.changeCount
                    deliver(["t": "copied"])
                }
            case "apps": appTray()
            case "choose": choose(id > 0 ? Int32(exactly: id) : nil)
            case "virtual": startVirtual(m.str("mode"))
            case "exportVM": exportImage()
            case "stop": stopSurface()
            case "allow": authorize(id)
            case "revoke": host.setControl(nil)
            default: host.local(m)
            }
        }
    }
}
