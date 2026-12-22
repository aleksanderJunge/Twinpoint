import AppKit
import SwiftUI
import ApplicationServices

// The public prefix makes protocol mismatches apparent before connecting.
// The direct transport and its authenticated ticket format remain unchanged.
enum NativeTicket {
    static func export(_ value:String) -> String {
        if value.hasPrefix("twinpoint3-") { return "twinpoint4-" + value.dropFirst("twinpoint3-".count) }
        if value.hasPrefix("twinpoint3r-") { return "twinpoint4r-" + value.dropFirst("twinpoint3r-".count) }
        if value.hasPrefix("twinpoint://") { return "twinpoint4://" + value.dropFirst("twinpoint://".count) }
        return ""
    }
    static func read(_ raw:String) -> String {
        let value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.utf8.count <= 220 else { return "" }
        if value.hasPrefix("twinpoint4-") { return "twinpoint3-" + value.dropFirst("twinpoint4-".count) }
        if value.hasPrefix("twinpoint4r-") { return "twinpoint3r-" + value.dropFirst("twinpoint4r-".count) }
        if value.hasPrefix("twinpoint4://") { return "twinpoint://" + value.dropFirst("twinpoint4://".count) }
        return ""
    }
}

@MainActor final class NativeApp: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var step: PanelStep = .start
    @Published var name = ""
    @Published var invite = ""
    @Published var reply = ""
    @Published var code = ""
    @Published var route = "internet"
    @Published var joinMode = false
    @Published var request: Request?
    @Published var busy = false
    @Published var busyText = ""
    @Published var canCopy = false
    @Published var hasReply = false
    @Published var message = ""
    @Published var problem = false
    @Published var networks = [String]()
    @Published private(set) var updateVersion: String?
    let updates = UpdateChecker()
    @Published var inspectingInput = false
    @Published var checkingAccess = false {
        didSet {
            if !alertActive { sharing?.paused = checkingAccess }
            if !checkingAccess {
                pendingControl=nil
                requestOnSheet=false
                verification.cancelRequest()
            }
        }
    }
    #if NATIVE_TEST
    var verification = HostVerification(prompt:{ _ in })
    #else
    let verification = HostVerification()
    #endif
    private struct PendingControl {
        let session:UUID
        let member:Int
        let code:String?
        let expires:TimeInterval
        let surfaces:Set<Int>
    }
    private var pendingControl:PendingControl?
    var waitingForControl:Bool { pendingControl != nil }
    private var promptOnLaunch=false
    private var requestOnSheet=false
    private static let reviewedKey = "permissions.reviewed.v3"
    private static let controlKey = "permissions.hadControl"
    private static let checkedBuildKey = "permissions.checkedBuild"
    private static var build:String { Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "" }
    private var addresses = [[String:String]]()
    private(set) var room: HostRoom?
    private(set) var guest: GuestRoom?
    private(set) var hub: WindowHub?
    private(set) var sharing: WindowSharing?
    private(set) var windows: RemoteWindows?
    private(set) var returnRoom: ReturnRoom?
    private(set) var received = [Int:RemoteWindows]()
    var publisher: WindowRoom? {
        if let room { return room }
        return returnRoom
    }
    var hasLocalConnection:Bool {
        if let room { return !room.online && !room.demo && guestCount > 0 }
        return guest?.localConnection == true
    }
    private var internet = InternetRoom()
    private var clipboardStamp: Int?
    private var expiry: Timer?
    private var inviteUsed = false
    private var ending = false
    private var alertActive = false
    private(set) var demo = false
    private(set) var panel: NSWindow?
    private(set) var session = UUID()
    var statusItem: NSStatusItem?
    var online: Bool { room?.online == true }
    var active: Bool { room != nil || guest != nil || internet.joining }
    var guestCount: Int { max(0,(room?.members.count ?? 1) - 1) }
    var sendingCount:Int { hub?.surfaces.count ?? 0 }
    var incomingCount:Int {
        (windows?.entries.count ?? 0) + received.values.reduce(0) { $0 + $1.entries.count }
    }
    var sharedCount: Int { room == nil ? incomingCount : sendingCount }
    var openCount: Int {
        let visible = windows?.entries.filter { !$0.hidden }.count ?? 0
        return visible + received.values.reduce(0) { $0 + $1.entries.filter { !$0.hidden }.count }
    }
    var canAddWindow: Bool {
        publisher?.running == true && sharing?.picking == false &&
            sharing?.examples.isEmpty == true && sendingCount < Surface.limit
    }
    private var displayName: String {
        let value = clean(name,limit:24)
        return value.isEmpty ? (joinMode ? "Guest" : "Host") : value
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        #if !OFFSCREEN_TEST
        installMenus()
        let space = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            space.addObserver(self,selector:#selector(privacyStop),name:event,object:nil)
        }
        refreshNetworks()
        #endif
        #if NATIVE_TEST
        runNativeTests(self)
        #else
        updates.onChange = { [weak self] in
            guard let self else { return }
            self.updateVersion = self.updates.available
            self.updateStatus()
        }
        updates.onManualResult = { [weak self] result in self?.showUpdateResult(result) }
        let defaults=UserDefaults.standard
        let current=HostAccess.current()
        verification.refresh()
        promptOnLaunch=current.shouldPromptOnLaunch(reviewed:defaults.bool(forKey:Self.reviewedKey),
            hadControl:previouslyEnabled,changedBuild:defaults.string(forKey:Self.checkedBuildKey) != Self.build)
        if !promptOnLaunch {
            defaults.set(true,forKey:Self.reviewedKey)
            defaults.set(Self.build,forKey:Self.checkedBuildKey)
        }
        startUpdates()
        showPanel()
        #endif
    }

    private func startUpdates() {
        updateVersion = updates.available
        updates.start()
        updateStatus()
    }

    private func showUpdateResult(_ text:String) {
        let alert = NSAlert()
        alert.messageText = "Twinpoint updates"
        alert.informativeText = text
        let available = updates.available
        if available != nil { alert.addButton(withTitle:"View on GitHub") }
        alert.addButton(withTitle:available == nil ? "OK" : "Later")
        let owner = sharing
        let paused = owner?.paused ?? false
        owner?.paused = true
        let result = alert.runModal()
        owner?.paused = paused
        if result == .alertFirstButtonReturn, available != nil { updates.openRelease() }
    }

    func reviewPermissions() {
        guard !active else { return }
        verification.returnedFromSettings()
        step = .permissions
        report("")
        showPanel()
    }

    func showAccessCheck() {
        if !active { reviewPermissions(); return }
        guard publisher != nil, sharing?.picking != true, !inspectingInput else { return }
        verification.returnedFromSettings()
        showPanel()
        checkingAccess = true
    }

    func finishPermissions() {
        guard step == .permissions else { return }
        verification.cancelRequest()
        startPage(join:joinMode)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Handle the Dock click ourselves. A guest may have deliberately
        // closed or minimized individual remote windows.
        showPanel()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { end() }
    @objc private func privacyStop() { if active { end() } }

    func refreshNetworks() {
        addresses = Invitation.interfaces().filter { $0["ip"] != "127.0.0.1" }
        networks = addresses.compactMap { $0["ip"] }
        if route != "ipv6" && !networks.contains(route) { route = "internet" }
    }
    func networkName(_ ip: String) -> String {
        let device = addresses.first(where: { $0["ip"] == ip })?["device"] ?? "LAN"
        return "Local · \(device) · \(ip)"
    }

    func showPanel() {
        if panel == nil {
            let view = NSHostingView(rootView:Setup(app:self))
            let frame = NSRect(origin:.zero,size:view.fittingSize)
            let w = NSWindow(contentRect:frame, styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false
            w.isRestorable = false
            w.collectionBehavior = [.moveToActiveSpace,.participatesInCycle]
            w.tabbingMode = .disallowed
            w.title = "Twinpoint"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isExcludedFromWindowsMenu = true
            w.contentView = view
            w.center()
            panel = w
        }
        #if !NATIVE_TEST
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps:true)
        #endif
        if panel?.isMiniaturized == true { panel?.deminiaturize(nil) }
        panel?.makeKeyAndOrderFront(nil)
    }
    func startPage(join: Bool) {
        guard !active else { return }
        refreshNetworks()
        joinMode = join
        step = .start
        report("")
        showPanel()
    }
    func report(_ text: String, error: Bool = false) {
        problem = error
        message = text.replacingOccurrences(of:"Twinpoint 0.3.",with:"Twinpoint 0.5.")
    }

    func beginDemo() { openHost(localTest:true) }
    func beginHost() { openHost(localTest:false) }

    private func openHost(localTest: Bool) {
        guard !active, step != .permissions else { return }
        let direct = !localTest && (route == "internet" || route == "ipv6")
        guard localTest || direct || networks.contains(route) else {
            report("Choose an available local network.",error:true)
            return
        }
        let ip = direct || localTest ? "127.0.0.1" : route
        joinMode = false
        report("")
        demo = localTest
        step = localTest ? .joining : .invite
        busy = true
        busyText = "Starting Twinpoint…"
        do {
            let host = try HostRoom(ip:ip,name:displayName,demo:localTest,online:direct,nativeWindows:true)
            room = host
            installPublisher(host)
            host.onShareBack = { [weak self] member in self?.watchWindows(from:member) }
            host.onShareBackEnd = { [weak self] id in
                self?.received.removeValue(forKey:id)?.end()
                self?.updateStatus()
            }
            host.onSharedPacket = { [weak self] id, message in self?.received[id]?.receive(message) }
            host.onSharedImage = { [weak self] id, image in self?.received[id]?.receiveImage(image) }
            host.onProblem = { [weak self] reason in self?.end(reason) }
            host.sendUI = { [weak self] event in self?.hostEvent(event) }
            host.onTicketUsed = { [weak self] _ in
                self?.inviteUsed = true
                self?.canCopy = false
                self?.clearClipboard()
            }
            host.onRotate = { [weak self] in self?.clearClipboard() }
            host.onOpen = { [weak self,weak host] invitation in
                guard let self, let host, self.room === host else { return }
                if localTest { self.joinRoom(invitation, as:"Local copy"); return }
                if direct {
                    self.internet.deliver = { [weak self] packet in self?.pair(packet) }
                    self.internet.clearClipboard = { [weak self] in self?.clearClipboard() }
                    self.internet.host(host,ipv6Only:self.route == "ipv6")
                } else { self.busy = false; self.canCopy = true }
            }
            host.start()
            updateStatus()
        } catch { end("Couldn’t start sharing. " + error.localizedDescription) }
    }

    private func installPublisher(_ channel:WindowRoom) {
        let hub = WindowHub(channel)
        self.hub = hub
        let sharing = WindowSharing(hub:hub,room:channel)
        self.sharing = sharing
        hub.onChange = { [weak self] in
            self?.sharing?.prepareControls()
            self?.updateStatus()
        }
        sharing.finishedPicking = { [weak self] ok in
            guard let self else { return }
            self.updateStatus()
            if !ok && self.sendingCount == 0 { self.report("No window selected. Share when you’re ready.") }
        }
        sharing.notify = { [weak self] text in self?.showProblem(text) }
    }

    private func watchWindows(from member:Member) {
        guard let room, let viewer=room.members[0], received[member.id] == nil else { return }
        let id = member.id
        let pair = ReturnRoom.pair(owner:member,viewer:viewer)
        #if NATIVE_TEST
        let receiver = RemoteWindows(nil)
        #else
        let receiver = RemoteWindows(nil,separate:true)
        #endif
        // A newly arriving window should not interrupt the owner's typing.
        receiver.focusFirst = false
        receiver.send = { [weak room] packet in
            guard let bytes=json(packet) else { return }
            room?.sendWindowData(bytes,to:id)
        }
        receiver.showSession = { [weak self] in self?.showPanel() }
        receiver.otherSlots = { [weak self] in
            guard let self else { return [] }
            return Set(self.received.values.flatMap { $0.copies.values.map(\.slot) })
        }
        receiver.acceptsAdditionalWindow = { [weak self] in (self?.incomingCount ?? Surface.limit) < Surface.limit }
        receiver.changed = { [weak self] in self?.updateStatus() }
        receiver.onError = { [weak self] message in self?.showProblem(message) }
        received[id] = receiver
        receiver.receive(["t":"self","id":ReturnRoom.viewerID])
        receiver.receive(["t":"roster","users":pair.values.map(\.info)])
    }

    private func enableSharingBack(_ connection:GuestRoom) {
        guard connection.shareBack, room == nil, returnRoom == nil, let windows,
              let owner=windows.members[windows.viewerID], let viewer=windows.members[0] else { return }
        let channel = ReturnRoom(guest:connection,owner:owner,viewer:viewer)
        returnRoom = channel
        installPublisher(channel)
        channel.start()
        updateStatus()
    }

    private func hostEvent(_ event: Message) {
        guard event.str("t") == "room", !ending, !demo, let host = room else { return }
        let items = event["requests"] as? [Message] ?? []
        if let first = items.first {
            let item = Request(id:first.num("id"),name:first.str("name"),code:first.str("code"))
            guard item.id != request?.id else { return }
            request = item
            report("")
            step = .approval
            #if !NATIVE_TEST
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            #endif
        } else if request != nil {
            request = nil
            step = guestCount > 0 ? .connected : .invite
            report("")
            if step == .invite && host.running { refreshInvite() }
        }
        updateStatus()
    }

    func decide(_ id: Int, allow: Bool?) {
        guard let room, request?.id == id else { return }
        if let allow {
            if allow && !ensurePermission(for:id,code:request?.code) { return }
            guard self.room === room, request?.id == id else { return }
            room.admit(id)
            if allow { hub?.setAccess(id,allowed:true) }
            if room.members[id] != nil, hub?.surfaces.isEmpty == true { choose() }
        } else { room.remove(id) }
    }

    var previouslyEnabled:Bool { UserDefaults.standard.bool(forKey:Self.controlKey) }

    // A user who already chose Allow Interaction should not have to repeat
    // that choice after the system dialog. Keep the intent local, short-lived
    // and bound to this one request or roster entry and set of windows.
    private func ensurePermission(for id:Int,code:String? = nil) -> Bool {
        guard !checkingAccess, !inspectingInput, !alertActive, sharing?.picking != true else { return false }
        verification.refresh()
        if verification.access?.accessibility == true { return true }
        pendingControl=PendingControl(session:session,member:id,code:code,
            expires:ProcessInfo.processInfo.systemUptime+90,surfaces:Set(hub?.surfaces.keys.map{$0} ?? []))
        requestOnSheet=true
        showAccessCheck()
        return false
    }

    func permissionTick() {
        guard let panel, panel.isVisible, !panel.isMiniaturized,
              step == .start || step == .permissions || checkingAccess else { return }
        verification.refresh()
        guard NSApp.isActive, (panel.attachedSheet ?? panel).isKeyWindow else { return }
        if checkingAccess && panel.attachedSheet == nil { return }
        if (promptOnLaunch && step == .start && !joinMode) || (checkingAccess && requestOnSheet) {
            promptOnLaunch=false
            requestOnSheet=false
            #if !NATIVE_TEST
            UserDefaults.standard.set(true,forKey:Self.reviewedKey)
            UserDefaults.standard.set(Self.build,forKey:Self.checkedBuildKey)
            #endif
            verification.request()
        }
        verification.followGrant()
        verification.verifyWhenReady(in:panel)
        #if !NATIVE_TEST
        if verification.access?.accessibility == true && !previouslyEnabled {
            UserDefaults.standard.set(true,forKey:Self.controlKey)
        }
        #endif
        guard checkingAccess, let pending=pendingControl else { return }
        guard validConsent(pending) else {
            checkingAccess=false
            report("The request changed or expired. Review who can interact before continuing.",error:true)
            return
        }
        guard verification.access?.accessibility == true, verification.result != .checking else { return }
        checkingAccess=false
        // Wait for SwiftUI's sheet to detach before presenting a picker.
        Task { @MainActor [weak self] in
            for _ in 0..<30 where self?.panel?.attachedSheet != nil {
                try? await Task.sleep(for:.milliseconds(40))
            }
            guard let self, !self.checkingAccess, self.panel?.attachedSheet == nil,
                  self.panel?.isVisible == true, self.validConsent(pending) else { return }
            self.verification.refresh()
            guard self.verification.access?.accessibility == true else { return }
            if pending.code != nil { self.decide(pending.member,allow:true) }
            else { self.hub?.setAccess(pending.member,allowed:true) }
        }
    }

    private func validConsent(_ intent:PendingControl) -> Bool {
        guard session == intent.session, publisher?.running == true, !alertActive,
              sharing?.picking == false, ProcessInfo.processInfo.systemUptime <= intent.expires,
              Set(hub?.surfaces.keys.map{$0} ?? []) == intent.surfaces else { return false }
        if let code=intent.code { return request?.id == intent.member && request?.code == code }
        return publisher?.members[intent.member] != nil && hub?.controls(intent.member) == false
    }

    func confirmControl(_ id: Int) {
        guard !alertActive, let host = publisher, let member = host.members[id], id > 0 else { return }
        if hub?.controls(id) == true { hub?.setAccess(id,allowed:false); return }
        guard returnRoom == nil || sendingCount > 0 else { return }
        let alert = NSAlert()
        alert.messageText = "Allow \(member.name) to interact?"
        alert.informativeText = "They can edit and copy text or activate controls in windows you share during this session. This may change data, send information or make purchases. Only allow someone you trust. Revoke access from the Twinpoint menu at any time."
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:"Allow Interaction")
        alertActive = true
        sharing?.paused = true
        let accepted = alert.runModal() == .alertSecondButtonReturn
        alertActive = false
        sharing?.paused = false
        guard accepted, self.publisher === host, host.members[id] != nil,
              returnRoom == nil || sendingCount > 0,
              (demo && sharing?.examples.isEmpty == false) || ensurePermission(for:id) else { return }
        hub?.setAccess(id,allowed:true)
    }

    func choose() {
        guard let sharing, canAddWindow else { return }
        report("")
        sharing.choose()
        updateStatus()
    }
    func examples() {
        guard demo, let sharing, let hub, hub.surfaces.isEmpty else { return }
        report("")
        Task { @MainActor in await sharing.openExamples() }
    }
    func showProblem(_ text: String) {
        report(text,error:true)
    }

    func showInvite() {
        guard let room, !demo else { return }
        if request != nil { showPanel(); return }
        step = .invite
        if !busy && !canCopy && room.members.count < 6 { refreshInvite() }
        showPanel()
    }
    func refreshInvite() {
        guard let room, !demo, !room.hasWaitingRequest, room.running else { return }
        guard room.members.count < 6 else { report("Five people have already joined.",error:true); return }
        reply = ""
        report("")
        clearClipboard()
        if room.online { internet.create() }
        else { room.rotate(); inviteUsed = false; canCopy = true }
    }
    private func pair(_ event: Message) {
        guard event.str("t") == "pair", online else { return }
        let state = event.str("state")
        busy = ["gather","checking","linking"].contains(state)
        canCopy = state == "offer"
        busyText = state == "gather" ? "Finding a direct connection…" : "Connecting to your guest…"
        let reason = event.str("reason")
        report(reason,error:!reason.isEmpty)
        expiry?.invalidate()
        if canCopy {
            let seconds = max(0.1,Double(event.num("expires"))-Date().timeIntervalSince1970)
            expiry = Timer.scheduledTimer(withTimeInterval:seconds,repeats:false) { [weak self] _ in
                // scheduledTimer is installed on this main run loop.
                MainActor.assumeIsolated {
                    self?.canCopy = false
                    self?.clearClipboard()
                    self?.report("This invite expired. Create a new one.",error:true)
                }
            }
        }
    }
    func answer() {
        let value = NativeTicket.read(reply)
        guard value.hasPrefix("twinpoint3r-") else { report("Paste the reply from your guest.",error:true); return }
        reply = ""
        internet.answer(value)
    }
    private func clearClipboard() {
        if let clipboardStamp, clipboardStamp == NSPasteboard.general.changeCount { NSPasteboard.general.clearContents() }
        clipboardStamp = nil
    }
    private func copy(_ value: String?) {
        guard let value, !value.isEmpty else { report("Create a fresh invitation.",error:true); return }
        let text = NativeTicket.export(value)
        guard !text.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text,forType:.string) else { report("Copy failed. Please try again.",error:true); return }
        clipboardStamp = board.changeCount
        report("Copied. Send it through a private chat.")
    }
    func copyInvitation() {
        guard !demo, !inviteUsed, canCopy else { return }
        copy(online ? internet.invitation : room?.invitation?.text)
    }
    func copyReply() { if hasReply { copy(internet.reply) } }

    func join() {
        guard !active else { return }
        let input = NativeTicket.read(invite)
        report("")
        joinMode = true
        if input.hasPrefix("twinpoint3-") {
            invite = ""
            step = .joining
            internet.clearClipboard = { [weak self] in self?.clearClipboard() }
            internet.deliver = { [weak self] packet in
                self?.hasReply = packet.str("t") == "pairReply"
                self?.report("")
            }
            internet.join(input,ready:{ [weak self] value in
                guard let self else { return }
                self.joinRoom(value,as:self.displayName)
            },failed:{ [weak self] error in self?.end(error) })
        } else if let value = Invitation(input) {
            invite = ""
            step = .joining
            joinRoom(value,as:displayName)
        } else { report("Paste a complete Twinpoint window invitation.",error:true) }
        updateStatus()
    }

    private func joinRoom(_ ticket: Invitation, as label: String) {
        let connection = GuestRoom(invite:ticket,name:label,nativeWindows:true)
        #if NATIVE_TEST
        let windows = RemoteWindows(connection)
        #else
        let windows = RemoteWindows(connection,separate:!demo)
        #endif
        windows.showSession = { [weak self] in self?.showPanel() }
        self.windows = windows
        guest = connection
        connection.onEnd = { [weak self] message in self?.end(message) }
        connection.sendUI = { [weak self,weak connection] event in
            guard let self, let connection, self.guest === connection else { return }
            switch event.str("t") {
            case "waiting":
                self.hasReply = false
                self.code = event.str("code")
                self.report("")
            case "self":
                self.code = ""
                self.step = .connected
                self.busy = false
                self.report("")
                if self.demo, HostAccess.current().accessibility { self.hub?.setAccess(event.num("id"),allowed:true) }
            default: break
            }
            self.windows?.receive(event)
            if event.str("t") == "roster", self.guest === connection { self.enableSharingBack(connection) }
        }
        windows.onError = { [weak self] why in self?.end(why) }
        windows.changed = { [weak self] in self?.updateStatus() }
        windows.position = { [weak self] remote in
            guard let self, self.demo, let samples = self.sharing?.examples,
                  samples[remote.info.id] != nil, let screen = NSScreen.main?.visibleFrame else { return }
            let i = samples.keys.sorted().firstIndex(of:remote.info.id) ?? 0
            let shift = CGFloat(i)*42
            let right = screen.maxX-20-shift
            let size = remote.view.viewport
            let width = min(size.width,max(390,screen.width*0.46-36))
            remote.window.setContentSize(CGSize(width:width,height:width*size.height/size.width))
            remote.window.setFrameTopLeftPoint(CGPoint(x:right-remote.window.frame.width,
                                                        y:max(screen.minY+remote.window.frame.height+18,
                                                              screen.maxY-24-shift)))
        }
        connection.start()
    }

    func end(_ reason: String = "") {
        guard !ending else { return }
        ending = true
        checkingAccess = false
        inspectingInput = false
        session = UUID()
        expiry?.invalidate()
        sharing?.stopAll()
        returnRoom?.stop()
        returnRoom = nil
        received.values.forEach { $0.end() }
        received.removeAll()
        windows?.end()
        guest?.stop()
        room?.stop()
        internet.stop()
        internet = InternetRoom()
        guest = nil; windows = nil; room = nil; sharing = nil; hub = nil
        clearClipboard()
        demo = false; request = nil
        invite = ""; reply = ""; code = ""
        busy = false; canCopy = false; inviteUsed = false; hasReply = false
        step = .start
        report(reason,error:!reason.isEmpty)
        ending = false
        updateStatus()
    }
    #if NATIVE_TEST
    func hidePanel() { panel?.orderOut(nil) }
    var testInvite: String? { internet.invitation.map(NativeTicket.export) }
    var testReply: String? { internet.reply.map(NativeTicket.export) }
    #endif
}

#if !NATIVE_TEST
@main
enum Twinpoint {
    static func main() {
        DockWindowApp.runIfEmbedded()
        let app = NSApplication.shared
        let owner = NativeApp()
        app.setActivationPolicy(.regular)
        app.delegate = owner
        withExtendedLifetime(owner) { app.run() }
    }
}
#endif
