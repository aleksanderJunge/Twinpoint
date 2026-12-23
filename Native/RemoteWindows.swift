import AppKit
import ImageIO
import UniformTypeIdentifiers

// All AppKit state lives on the main thread. Each image is decoded away
// from it, with at most one decode scheduled for a given remote window.
enum Picture {
    static func decode(_ packet: ImagePacket, previous:CGImage?=nil, number:Int=0) -> CGImage? {
        let payload = packet.bytes.dropFirst(ImagePacket.header)
        guard PictureBand.isBand(payload) else { return jpeg(payload) }
        guard let previous, number>0, packet.number==number+1,
              let band=PictureBand(payload),band.height==previous.height,
              let strip=jpeg(band.jpeg),strip.width==previous.width,strip.height*3<=previous.height,
              band.top+strip.height<=previous.height,
              let colors=CGColorSpace(name:CGColorSpace.sRGB),
              let context=CGContext(data:nil,width:previous.width,height:previous.height,
                  bitsPerComponent:8,bytesPerRow:0,space:colors,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
              else { return nil }
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        context.draw(previous,in:CGRect(x:0,y:0,width:previous.width,height:previous.height))
        context.draw(strip,in:CGRect(x:0,y:previous.height-band.top-strip.height,width:strip.width,height:strip.height))
        return context.makeImage()
    }

    private static func jpeg(_ bytes:Data) -> CGImage? {
        guard let image = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(image) as String? == UTType.jpeg.identifier,
              CGImageSourceGetCount(image) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(image,0,nil) as? [CFString:Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int,
              (2...1920).contains(w), (2...1280).contains(h) else { return nil }
        return CGImageSourceCreateImageAtIndex(image,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
    }
}

final class RemoteWindows {
    private(set) var windows = [Int:RemoteWindow]()
    private(set) var copies = [Int:DockCopy]()
    private let separate: Bool
    var entries: [(info:Surface,hidden:Bool)] {
        windows.values.map { ($0.info,$0.hidden) } + copies.values.map { ($0.info,$0.hidden) }
    }
    var showSession: () -> Void = {}
    var initialOffset = 0
    var focusFirst = true
    var otherSlots: () -> Set<Int> = { [] }
    var acceptsAdditionalWindow: () -> Bool = { true }
    var send: (Message) -> Void
    func present(_ id:Int) {
        if let copy = copies[id] { copy.present(); return }
        if let remote = windows[id] {
            NSApp.activate(ignoringOtherApps:true)
            remote.present()
        }
    }
    private(set) var members = [Int:Member]()
    private var me = -1
    var viewerID:Int { me }
    private var grant = 0
    private var allowed = false
    var canInteract:Bool { allowed && entries.contains(where:{ $0.info.interactive }) }
    private(set) var totals=InteractionTotals()
    private func transmit(_ packet:Message) {
        var event=packet
        if event.str("t") == "action" { totals.observe(event.str("op")) }
        if event.str("t") == "seen" { event["results"]=true }
        send(event)
    }
    private var highest = 0
    private var timer: Timer?
    private weak var guest: GuestRoom?
    var changed: () -> Void = {}
    var position: (RemoteWindow) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    init(_ guest: GuestRoom?, separate:Bool = false) {
        self.separate = separate
        self.guest = guest
        self.send = { [weak guest] data in guest?.event(data) }
        guest?.onImage = { [weak self] data in self?.receiveImage(data) }
        let timer = Timer(timeInterval:0.65,repeats:true) { [weak self] _ in
            self?.windows.values.forEach { $0.view.expire() }
        }
        RunLoop.main.add(timer,forMode:.common)
        self.timer = timer
    }

    private func fail() { onError("Received an invalid window update. Reconnect with a new invitation.") }

    func receive(_ m: Message) {
        let id = m.num("s")
        switch m.str("t") {
        case "self":
            me = m.num("id")
        case "roster":
            guard let users = m["users"] as? [Message], users.count <= 6 else { fail(); return }
            var next = [Int:Member]()
            for item in users {
                let number = item.num("id"), color = item.num("color")
                let name = clean(item.str("name"),limit:24)
                guard number >= 0, (0...5).contains(color), !name.isEmpty, next[number] == nil else { fail(); return }
                next[number] = Member(id:number,name:name,color:color)
            }
            guard next[me] != nil, next[0] != nil else { fail(); return }
            members = next
            for copy in copies.values { copy.people(next) }
            for remote in windows.values { remote.view.retainCursors(Set(next.keys)) }
            changed()
        case "access":
            guard m.num("grant") > grant else { return }
            allowed = m.flag("active")
            grant = m.num("grant")
            for copy in copies.values { copy.access(allowed,grant:grant) }
            for remote in windows.values { remote.access(allowed,grant:grant) }
            changed()
        case "surface":
            guard let s = Surface.parse(m), let host = members[0] else { fail(); return }
            if let copy = copies[id] {
                guard s.version > copy.info.version else { return }
                copy.change(s)
            } else if let existing = windows[id] {
                guard s.version > existing.info.version else { return }
                existing.change(s)
                existing.access(allowed,grant:grant)
            } else {
                guard entries.count < Surface.limit, id > highest else { fail(); return }
                highest = id
                guard acceptsAdditionalWindow() else {
                    send(["t":"hidden","s":s.id,"v":s.version])
                    onError("All six shared window slots are in use. Ask a participant to stop sharing a window.")
                    return
                }
                let busy = otherSlots().union(copies.values.map(\.slot))
                if separate, let slot = (1...Surface.limit).first(where:{ !busy.contains($0) }) {
                    let copy = DockCopy(s,slot:slot,me:me,members:members,allowed:allowed,grant:grant)
                    copy.send = { [weak self] data in self?.transmit(data) }
                    copy.changed = { [weak self] in self?.changed() }
                    copy.showSession = { [weak self] in self?.showSession() }
                    if copy.start(focus:focusFirst && entries.isEmpty) {
                        copies[id] = copy
                        changed()
                        return
                    }
                }
                let remote = RemoteWindow(s, host:host.name, offset:initialOffset+entries.count)
                remote.send = { [weak self] data in self?.transmit(data) }
                remote.changed = { [weak self] in self?.changed() }
                windows[id] = remote
                remote.access(allowed,grant:grant)
                position(remote)
                remote.present(focus:focusFirst && entries.count == 1)
            }
            changed()
        case "retire":
            copies.removeValue(forKey:id)?.finish()
            windows.removeValue(forKey:id)?.finish()
            changed()
        case "marker", "feedback", "selection":
            if m.str("t") == "feedback" {
                guard let entry=entries.first(where:{ $0.info.id == id }),
                      !entry.hidden, entry.info.version == m.num("v") else { return }
                if m["effect"] != nil {
                    if allowed, grant == m.num("grant"),let result=InputEffect(rawValue:m.str("effect")) {
                        totals.record(result)
                    }
                    return
                }
                if m["grant"] != nil && (!allowed || m.num("grant") != grant) { return }
                if !m.str("message").isEmpty { totals.warning(m.str("issue")) }
            }
            if let copy = copies[id] {
                guard m.num("v") == copy.info.version, !copy.hidden else { return }
                if m.str("t") == "marker", (m.num("who") == me || members[m.num("who")] == nil) { return }
                copy.forward(m)
                return
            }
            guard let remote = windows[id], m.num("v") == remote.info.version, !remote.hidden else { return }
            switch m.str("t") {
            case "marker":
                let who = m.num("who")
                guard who != me, let member = members[who] else { return }
                remote.view.marker(member,m.point.map { CGPoint(x:$0[0],y:$0[1]) })
            case "feedback":
                if remote.interactive,m.num("grant")==grant,m.num("click")>0 {
                    remote.view.confirmClick(m.num("click"))
                } else { remote.view.notice(clean(m.str("message"),limit:140)) }
            default: remote.receiveSelection(m)
            }
        default: break
        }
    }

    func receiveImage(_ data: Data) {
        guard let frame = ImagePacket(data) else { fail(); return }
        if let copy = copies[frame.surface] {
            if !copy.hidden && frame.version == copy.info.version { copy.picture(data) }
            return
        }
        guard let remote = windows[frame.surface], frame.version == remote.info.version, !remote.hidden else { return }
        remote.decode(frame) { [weak self] in self?.fail() }
    }

    func end() {
        timer?.invalidate()
        timer = nil
        guest?.onImage = { _ in }
        copies.values.forEach { $0.finish() }
        copies.removeAll()
        windows.values.forEach { $0.finish() }
        windows.removeAll()
        members.removeAll()
    }
    deinit { timer?.invalidate() }
}

final class RemoteWindow: NSObject, NSWindowDelegate {
    private(set) var info: Surface
    private let host: String
    let window: NSWindow
    let view = RemoteView(frame:.zero)
    private(set) var hidden = false
    private(set) var frameID = 0
    private(set) var grant = 0
    private(set) var interactive = false
    private var copyRequest: (nonce:String, stamp:Int, time:TimeInterval)?
    private var generation = 0
    private var decoding:Int?
    private var nextFrame:ImagePacket?
    private var displayedImage:CGImage?
    private var ended = false
    private var originalHeader = true
    var send: (Message) -> Void = { _ in }
    var changed: () -> Void = {}
    var onClose: () -> Void = {}

    init(_ info: Surface, host: String, offset: Int) {
        self.info = info
        self.host = host
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:640,height:400),
                          styleMask:[.titled,.closable,.resizable,.miniaturizable],
                          backing:.buffered,defer:false)
        super.init()
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.acceptsMouseMovedEvents = true
        window.backgroundColor = .windowBackgroundColor
        window.collectionBehavior = [.fullScreenPrimary, .managed, .participatesInCycle]
        window.contentView = view
        window.delegate = self
        view.remote = self
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Shared window from \(host)")
        let available = (NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1200,height:800)).insetBy(dx:20,dy:22)
        layoutImage()
        let ideal = view.viewport
        let scale = min(1, available.width/ideal.width, max(1,available.height-36)/ideal.height)
        let size = CGSize(width:max(240,ideal.width*scale), height:max(120,ideal.height*scale))
        window.setContentSize(size)
        let shift = CGFloat(offset)*28
        let origin = CGPoint(x:max(available.minX,min(available.maxX-window.frame.width,available.midX-window.frame.width/2 + shift)),
                             y:max(available.minY,min(available.maxY-window.frame.height,available.midY-window.frame.height/2 - shift)))
        window.setFrameOrigin(origin)
        window.makeFirstResponder(view)
    }

    // Show the entire image by default. Many apps have a search field
    // inside their header. The context menu can still hide that strip.
    private func layoutImage() {
        view.sourceSize = info.size
        view.crop = originalHeader || info.size.height < 180 ? 0 : 28
        let ratio = view.viewport.width / view.viewport.height
        window.contentMinSize = CGSize(width:220,height:110)
        if (0.4...4.5).contains(ratio) {
            window.contentAspectRatio = view.viewport
        } else { window.resizeIncrements = CGSize(width:1,height:1) }
        view.needsLayout = true
        view.needsDisplay = true
    }

    func toggleHeader() {
        originalHeader.toggle()
        layoutImage()
        resizeToRatio()
    }

    private func resizeToRatio() {
        guard !window.styleMask.contains(.fullScreen), let screen = window.screen else { return }
        let visible = screen.visibleFrame
        let size = view.viewport
        let factor = min(max(1,visible.height-64)/size.height, view.bounds.width/size.width)
        let top = window.frame.maxY
        window.setContentSize(NSSize(width:max(220,size.width*factor), height:max(110,size.height*factor)))
        window.setFrameTopLeftPoint(NSPoint(x:window.frame.minX,y:min(visible.maxY,max(top,visible.minY+window.frame.height))))
    }

    func access(_ yes: Bool, grant: Int) {
        self.grant = grant
        interactive = yes && info.interactive
        window.title = "\(info.title)  ·  \(host)" + (interactive ? "" : "  ·  View only")
        copyRequest = nil
        view.cancelGesture()
    }

    func present(focus: Bool = true) {
        #if OFFSCREEN_TEST
        // This build tests decoded frames and input without ordering a
        // window on the user's desktop or activating an application.
        precondition(!window.isVisible && !window.isKeyWindow)
        #else
        guard !ended else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        unhide()
        if focus { window.makeKeyAndOrderFront(nil) }
        else if let current = NSApp.keyWindow, current.contentView is RemoteView,
                current !== window, current.isVisible {
            // A newly shared document must not cover a key window that
            // is still receiving the guest's typing.
            window.order(.below,relativeTo:current.windowNumber)
        } else { window.orderFront(nil) }
        window.makeFirstResponder(view)
        #endif
    }

    func change(_ value: Surface) {
        generation += 1
        decoding = nil
        nextFrame = nil
        displayedImage = nil
        frameID = 0
        view.clear()
        copyRequest = nil
        info = value
        layoutImage()
        resizeToRatio()
    }

    func decode(_ packet: ImagePacket, invalid: @escaping () -> Void) {
        guard packet.number > frameID, !ended, !hidden, packet.version == info.version,
              packet.surface == info.id else { return }
        if let decoding {
            guard packet.number > decoding else { return }
            // A negotiated pipeline has exactly two slots, including the
            // active decode. Keep both acknowledgements in display order.
            guard nextFrame == nil else { invalid(); return }
            nextFrame=packet
            return
        }
        // A late patch can cross a hide/show. The publisher always
        // restarts with a complete picture, which alone can seed this copy.
        let isBand=PictureBand.isBand(packet.bytes.dropFirst(ImagePacket.header))
        if isBand && frameID==0 { return }
        let base=isBand ? displayedImage : nil
        let number=frameID
        decoding = packet.number
        let current = generation
        DispatchQueue.global(qos:.userInteractive).async { [weak self] in
            let cg = Picture.decode(packet,previous:base,number:number)
            DispatchQueue.main.async {
                guard let self, !self.ended, !self.hidden, self.generation == current else { return }
                self.decoding = nil
                guard let cg else { invalid(); return }
                self.frameID = packet.number
                self.displayedImage=cg
                self.view.show(cg)
                self.transmit(["t":"seen","n":packet.number,"pipeline":true,"bands":true])
                if let next=self.nextFrame {
                    self.nextFrame=nil
                    self.decode(next,invalid:invalid)
                }
            }
        }
    }

    private func transmit(_ values: Message) {
        guard !ended else { return }
        var m = values
        m["s"] = info.id
        m["v"] = info.version
        send(m)
    }

    func pointer(_ p: CGPoint?) {
        if let p { transmit(["t":"pointer","x":p.x,"y":p.y]) }
        else { transmit(["t":"gone"]) }
    }

    func action(_ op: String, _ data: Message = [:]) {
        guard interactive, frameID > 0, !hidden else {
            if !hidden && (op == "down" || op == "wheel") {
                if !info.interactive { view.notice("View only. Twinpoint restricts interaction with this app.") }
                else if !interactive { view.notice("View only. \(host) can allow interaction in Twinpoint.") }
                else { view.notice("Wait for the first picture before trying again.") }
            }
            return
        }
        var packet = data
        packet["t"] = "action"
        packet["op"] = op
        packet["n"] = frameID
        packet["grant"] = grant
        transmit(packet)
    }

    func requestCopy() {
        guard window.isKeyWindow, interactive else { return }
        let nonce = randomBytes(18).token
        copyRequest = (nonce,NSPasteboard.general.changeCount,ProcessInfo.processInfo.systemUptime)
        action("copy",["nonce":nonce])
    }

    func receiveSelection(_ m: Message) {
        guard let copy = copyRequest, m.str("nonce") == copy.nonce, m.num("grant") == grant,
              window.isKeyWindow, interactive, NSApp.isActive, !hidden,
              ProcessInfo.processInfo.systemUptime-copy.time < 3,
              copy.stamp == NSPasteboard.general.changeCount, let text = PlainText.valid(m.str("text")) else { return }
        copyRequest = nil
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
        view.notice("Copied text")
    }

    func windowDidResignKey(_ notification: Notification) {
        copyRequest = nil
        view.cancelGesture()
        action("reset")
        pointer(nil)
    }

    func windowWillClose(_ notification: Notification) { hide(); onClose() }
    func windowDidMiniaturize(_ notification: Notification) { hide() }
    func windowDidDeminiaturize(_ notification: Notification) { unhide() }
    func windowDidBecomeKey(_ notification: Notification) {
        unhide()
        window.makeFirstResponder(view)
    }

    private func hide() {
        guard !ended, !hidden else { return }
        hidden = true
        generation += 1
        decoding = nil
        nextFrame = nil
        displayedImage = nil
        copyRequest = nil
        frameID = 0
        view.clear()
        transmit(["t":"hidden"])
        changed()
    }

    private func unhide() {
        guard hidden, !ended else { return }
        hidden = false
        transmit(["t":"show"])
        changed()
    }

    func finish() {
        ended = true
        window.delegate = nil
        view.remote = nil
        view.clear()
        window.close()
    }
}
