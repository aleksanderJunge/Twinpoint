import AppKit

// The only guest content is the live picture plus the other people's
// pointers. All coordinates are normalized against the original image,
// including the strip replaced by local window chrome.
final class RemoteView: NSView, NSTextInputClient {
    weak var remote: RemoteWindow?
    var sourceSize = CGSize(width:640,height:400)
    var crop: CGFloat = 0
    var viewport: CGSize { CGSize(width:sourceSize.width, height:sourceSize.height-crop) }
    private let markers = MarkerView(frame:.zero)
    private let note = NSTextField(wrappingLabelWithString:"")
    private let label = NSVisualEffectView()
    private var noticeID = 0
    private var tracking: NSTrackingArea?
    private var picture: NSImage?
    private var dragging = false
    private var lastMotion = 0.0
    private var lastScroll = 0.0
    private var scroll: CGFloat = 0
    private var marked = ""
    private var caret = CGPoint.zero
    private var pendingClick:(token:Int,point:CGPoint,when:TimeInterval)?
    private var ring:NSView?
    #if NATIVE_TEST
    var showingClick:Bool { ring != nil }
    #endif

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    // A deliberate first click on a visible, interactive copy can be
    // forwarded as that click. Never replay a click after focus changes.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard let event, event.type == .leftMouseDown, event.buttonNumber == 0,
              event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
              let remote, remote.interactive, remote.frameID > 0, !remote.hidden,
              let window, window.isVisible, !window.isMiniaturized,
              window.attachedSheet == nil, point(event) != nil else { return false }
        let location = window.convertPoint(toScreen:event.locationInWindow)
        return NSWindow.windowNumber(at:location,belowWindowWithWindowNumber:0) == window.windowNumber
    }
    override var mouseDownCanMoveWindow: Bool { false }
    var imageFrame: CGRect {
        let scale = min(bounds.width/viewport.width,bounds.height/viewport.height)
        return CGRect(x:bounds.midX-sourceSize.width*scale/2,
                      y:bounds.midY-viewport.height*scale/2-crop*scale,
                      width:sourceSize.width*scale, height:sourceSize.height*scale)
    }
    private var visibleImage: CGRect {
        let frame = imageFrame
        let trim = crop*frame.height/sourceSize.height
        return CGRect(x:frame.minX,y:frame.minY+trim,width:frame.width,height:frame.height-trim)
    }
    func normalized(_ location: CGPoint) -> CGPoint? {
        let frame = imageFrame
        guard visibleImage.contains(location), frame.width > 0, frame.height > 0 else { return nil }
        return CGPoint(x:(location.x-frame.minX)/frame.width,y:(location.y-frame.minY)/frame.height)
    }
    func location(_ p: CGPoint) -> CGPoint {
        let frame = imageFrame
        return CGPoint(x:frame.minX+frame.width*p.x,y:frame.minY+frame.height*p.y)
    }

    override init(frame: NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        layer?.masksToBounds = true
        markers.wantsLayer = true
        markers.setAccessibilityElement(false)
        addSubview(markers)
        label.material = .hudWindow
        label.blendingMode = .withinWindow
        label.state = .active
        label.wantsLayer = true
        label.layer?.cornerRadius = 10
        label.isHidden = true
        note.font = .systemFont(ofSize:13,weight:.medium)
        note.alignment = .center
        note.textColor = .labelColor
        note.maximumNumberOfLines = 4
        label.addSubview(note)
        addSubview(label)
    }
    required init?(coder:NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let parent = superview, bounds.contains(convert(point,from:parent)) else { return nil }
        return self
    }

    override func layout() {
        super.layout()
        markers.frame = imageFrame
        let img = visibleImage
        let trim = max(0,img.minY-imageFrame.minY)
        markers.covered = trim > 0 ? [CGRect(x:0,y:0,width:markers.bounds.width,height:trim)] : []
        markers.needsDisplay = true
        let natural = ceil((note.stringValue as NSString).size(withAttributes:[.font:note.font!]).width)+6
        let width = min(max(120,bounds.width-52),max(80,min(380,natural)))
        note.preferredMaxLayoutWidth = width
        let h = min(82,max(17,note.cell?.cellSize(forBounds:CGRect(x:0,y:0,width:width,height:160)).height ?? 17))
        label.frame = NSRect(x:floor(bounds.midX-width/2-12),y:max(0,bounds.maxY-h-33),width:width+24,height:h+16)
        note.frame = NSRect(x:12,y:8,width:width,height:h)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
        guard let picture else {
            let hint = NSAttributedString(string:"Waiting for window…",
                 attributes:[.font:NSFont.systemFont(ofSize:14),.foregroundColor:NSColor.secondaryLabelColor])
            let size = hint.size()
            hint.draw(at:CGPoint(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2))
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:visibleImage).addClip()
        NSGraphicsContext.current?.imageInterpolation = .high
        picture.draw(in:imageFrame,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    func show(_ image: CGImage) {
        picture = NSImage(cgImage:image,size:sourceSize)
        needsDisplay = true
    }
    func clear() {
        cancelGesture()
        markers.cursors.removeAll()
        markers.needsDisplay = true
        picture = nil
        label.isHidden = true
        needsDisplay = true
    }
    func cancelGesture() {
        clearClick()
        dragging = false
        scroll = 0
        if !marked.isEmpty { marked = ""; inputContext?.discardMarkedText(); label.isHidden = true }
    }
    func marker(_ member: Member, _ p: CGPoint?) { markers.point(member,p) }
    func hasCursor(_ id: Int) -> Bool { markers.cursors[id] != nil }
    func retainCursors(_ ids: Set<Int>) {
        markers.cursors = markers.cursors.filter { ids.contains($0.key) }
        markers.needsDisplay = true
    }
    func expire() {
        markers.expire()
        let now = ProcessInfo.processInfo.systemUptime
        // Keep a stationary pointer visible. Only refresh it while the
        // guest is in this copy, and never through another app's window.
        guard !dragging, now-lastMotion >= 2, let window,
              window.isVisible, !window.isMiniaturized, picture != nil else { return }
        let screen = NSEvent.mouseLocation
        guard NSWindow.windowNumber(at:screen,belowWindowWithWindowNumber:0) == window.windowNumber,
              let p = normalized(convert(window.convertPoint(fromScreen:screen),from:nil)) else { return }
        lastMotion = now
        remote?.pointer(p)
    }

    func notice(_ text: String) {
        guard !text.isEmpty else { return }
        note.stringValue = text
        label.isHidden = false
        needsLayout = true
        noticeID += 1
        let current = noticeID
        DispatchQueue.main.asyncAfter(deadline:.now()+(text.count > 50 ? 5 : 2.6)) { [weak self] in
            if self?.noticeID == current && self?.marked.isEmpty == true { self?.label.isHidden = true }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeAlways,.mouseMoved,.mouseEnteredAndExited],
                                  owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
    }

    private func point(_ event: NSEvent) -> CGPoint? {
        normalized(convert(event.locationInWindow,from:nil))
    }
    private func exposed(_ event:NSEvent) -> CGPoint? {
        guard let window, event.window === window, window.isVisible, !window.isMiniaturized,
              NSWindow.windowNumber(at:window.convertPoint(toScreen:event.locationInWindow),
                                    belowWindowWithWindowNumber:0) == window.windowNumber else { return nil }
        return point(event)
    }
    private func motion() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMotion > 1.0/45 else { return false }
        lastMotion = now
        return true
    }
    override func mouseMoved(with event: NSEvent) {
        if !dragging && motion() { remote?.pointer(exposed(event)) }
    }
    override func mouseEntered(with event: NSEvent) { remote?.pointer(exposed(event)) }
    override func mouseExited(with event: NSEvent) { if !dragging { remote?.pointer(nil) } }

    // A small ring in the copy means the release passed the owner's
    // checks. A late, unrelated or unsolicited response cannot draw it.
    private func clearClick() {
        pendingClick=nil
        ring?.removeFromSuperview()
        ring=nil
    }
    func confirmClick(_ token:Int) {
        guard let pending=pendingClick,pending.token==token else { return }
        pendingClick=nil
        let center=location(pending.point)
        guard remote?.interactive==true,remote?.hidden==false,visibleImage.contains(center),
              ProcessInfo.processInfo.systemUptime-pending.when<1.5 else { return }
        let mark=NSView(frame:CGRect(x:center.x-9,y:center.y-9,width:18,height:18))
        mark.setAccessibilityElement(false)
        mark.wantsLayer=true
        mark.layer?.cornerRadius=9
        mark.layer?.borderWidth=2
        mark.layer?.borderColor=NSColor(srgbRed:0.02,green:0.55,blue:0.47,alpha:1).cgColor
        mark.layer?.backgroundColor=NSColor.white.withAlphaComponent(0.32).cgColor
        addSubview(mark)
        ring=mark
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=1
            fade.toValue=0
            fade.duration=0.32
            fade.isRemovedOnCompletion=false
            fade.fillMode = .forwards
            mark.layer?.add(fade,forKey:"ack")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.32) { [weak self,weak mark] in
            guard let self, let mark, self.ring===mark else { return }
            mark.removeFromSuperview()
            self.ring=nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        clearClick()
        guard let p = point(event) else { return }
        if event.modifierFlags.contains(.control) { rightMouseDown(with:event); return }
        window?.makeFirstResponder(self)
        caret = convert(event.locationInWindow,from:nil)
        dragging = true
        if remote?.interactive != true { remote?.pointer(p) }
        remote?.action("down",["x":p.x,"y":p.y,"word":event.clickCount == 2])
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging, motion(), let p = point(event) else { return }
        if remote?.interactive == true { remote?.action("drag",["x":p.x,"y":p.y]) }
        else { remote?.pointer(p) }
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        guard let p = point(event) else { remote?.action("reset"); remote?.pointer(nil); return }
        var release:Message=["x":p.x,"y":p.y]
        let local=location(p)
        if remote?.interactive==true,hypot(local.x-caret.x,local.y-caret.y)<=4 {
            let token=Int.random(in:1...Int(Int32.max))
            pendingClick=(token,p,ProcessInfo.processInfo.systemUptime)
            release["click"]=token
        }
        remote?.action("up",release)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let p = exposed(event), event.scrollingDeltaY != 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now-lastScroll > 0.25 { scroll = 0 }
        scroll += event.scrollingDeltaY
        guard now-lastScroll >= 1.0/30, abs(scroll) >= (event.hasPreciseScrollingDeltas ? 5 : 0.1) else { return }
        remote?.action("wheel",["x":p.x,"y":p.y,"dir":scroll > 0 ? -1 : 1])
        scroll = 0
        lastScroll = now
    }

    // Native menus, Dock, window controls and system shortcuts stay local.
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        if remote?.interactive == true {
            for (title,action) in [("Copy",#selector(copy(_:))),("Paste",#selector(paste(_:))),
                                   ("Select All",#selector(selectAll(_:)))] {
                menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle:"Toggle Original Title Bar",action:#selector(toggleHeader(_:)),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Close This Copy",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"").target = window
        NSMenu.popUpContextMenu(menu, with:event, for:self)
    }
    @objc func toggleHeader(_ sender: Any?) { remote?.toggleHeader() }
    @objc func copy(_ sender: Any?) { remote?.requestCopy() }
    @objc func paste(_ sender: Any?) {
        guard canType else { return }
        guard let raw = NSPasteboard.general.string(forType:.string), let text = PlainText.valid(raw) else {
            notice("Paste plain text up to 4 KB."); return
        }
        remote?.action("paste",["text":text])
    }
    override func selectAll(_ sender: Any?) { key(.all) }

    #if OFFSCREEN_TEST
    // The offscreen target can model a key window for its own local
    // responder only. No ordering, system input or activation is involved.
    var fixtureFocus=false
    #endif
    private var hasKeyboardFocus:Bool {
        guard let window, window.firstResponder === self, !window.isMiniaturized else { return false }
        #if OFFSCREEN_TEST
        if fixtureFocus { return !window.isVisible && !window.isKeyWindow && !NSApp.isActive }
        #endif
        return window.isKeyWindow && window.isVisible
    }
    private var canType:Bool {
        guard let remote else { return false }
        return hasKeyboardFocus && remote.interactive && !remote.hidden
    }

    private func key(_ edit: WindowEdit, shift: Bool = false) {
        guard canType else { return }
        remote?.action("key",["k":edit.rawValue,"shift":shift])
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard hasKeyboardFocus, event.window == nil || event.window === window,
              event.modifierFlags.intersection([.command,.control,.option]) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": selectAll(nil)
        case "c": copy(nil)
        case "v": paste(nil)
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard remote?.interactive == true else { notice("This window is view only."); return }
        guard canType, event.window === window else { return }
        let shift = event.modifierFlags.contains(.shift)
        if !hasMarkedText() {
            if event.keyCode == 53 { cancelGesture(); remote?.action("reset"); return }
            if event.modifierFlags.contains(.command) && [123,124].contains(event.keyCode) {
                key(event.keyCode == 123 ? .home : .end,shift:shift)
                return
            }
            guard event.modifierFlags.intersection([.command,.control]).isEmpty else { return }
            let special: [UInt16:WindowEdit] = [51:.back,117:.delete,36:.newline,76:.newline,123:.left,124:.right,115:.home,119:.end]
            if let edit = special[event.keyCode] { key(edit,shift:shift); return }
        }
        interpretKeyEvents([event])
    }

    // Accept composed text from the guest's input method. No raw key codes
    // or global shortcut sequences are put on the wire.
    private func plain(_ value: Any) -> String {
        (value as? NSAttributedString)?.string ?? value as? String ?? ""
    }
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = plain(string)
        unmarkText()
        guard canType, let accepted = PlainText.valid(text) else { return }
        // One composed glyph can contain several scalars, including joiners
        // and variation selectors. Use the bounded text path when needed.
        let single = WindowInput.parse(["op":"key","text":accepted]) != nil
        remote?.action(single ? "key" : "paste", ["text":accepted])
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = plain(string)
        if !marked.isEmpty { notice(marked) }
    }
    func unmarkText() { if !marked.isEmpty { label.isHidden = true }; marked = "" }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func markedRange() -> NSRange { NSRange(location:marked.isEmpty ? NSNotFound : 0,length:marked.utf16.count) }
    func selectedRange() -> NSRange { NSRange(location:marked.utf16.count,length:0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let rect = convert(CGRect(origin:caret,size:CGSize(width:1,height:18)),to:nil)
        return window?.convertToScreen(rect) ?? rect
    }
    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(deleteBackward(_:)): key(.back)
        case #selector(deleteForward(_:)): key(.delete)
        case #selector(insertNewline(_:)): key(.newline)
        case #selector(moveLeft(_:)): key(.left)
        case #selector(moveRight(_:)): key(.right)
        case #selector(cancelOperation(_:)): cancelGesture(); remote?.action("reset")
        default: break
        }
    }
}
