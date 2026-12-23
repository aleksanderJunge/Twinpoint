import AppKit

extension WindowTarget {
    // CG and AX points start at the top left of the primary display.
    // AppKit's mouse hit test starts at its bottom left and respects
    // click-through panels, transparent regions and other displays.
    func receivesMouse(at point: CGPoint) -> Bool {
        guard id != 0, bounds.contains(point), let top = NSScreen.screens.first?.frame.maxY else { return false }
        let screen = CGPoint(x:point.x, y:top-point.y)
        return NSWindow.windowNumber(at:screen, belowWindowWithWindowNumber:0) == Int(id)
    }
}

// Draw in a separate, click-through window. ScreenCaptureKit captures only the
// chosen app window, so the marks don't get encoded back into the video.
final class MarkerOverlay {
    private var panel: NSPanel?
    private let view = MarkerView(frame: .zero)
    var number: Int { panel?.windowNumber ?? -1 }
    var visible: Bool { panel?.isVisible ?? false }
    var hasPointers: Bool { !view.cursors.isEmpty }

    func point(_ member: Member, _ p: CGPoint?) {
        if let ping=view.pings[member.id], p != CGPoint(x:ping.1[0],y:ping.1[1]) {
            view.pings[member.id]=nil
        }
        view.point(member, p)
        if !hasPointers { hide() }
    }

    func click(_ member:Member,_ point:CGPoint) {
        guard let current=view.cursors[member.id], current.1 == [point.x,point.y] else { return }
        view.pings[member.id]=(member,current.1,Date.timeIntervalSinceReferenceDate)
        view.needsDisplay=true
    }

    func remove(_ id: Int) {
        view.pings[id] = nil
        view.cursors[id] = nil
        view.occluded.remove(id)
        view.needsDisplay = true
        if !hasPointers { hide() }
    }

    func visibleTips(in target: WindowTarget) -> [CGPoint] {
        view.expire()
        var hidden = Set<Int>()
        var visible = [CGPoint]()
        let frame = target.bounds
        for (id, (_,p,_)) in view.cursors {
            let tip = CGPoint(x:frame.minX+p[0]*frame.width, y:frame.minY+p[1]*frame.height)
            if target.receivesMouse(at:tip) { visible.append(tip) }
            else { hidden.insert(id) }
        }
        if hidden != view.occluded { view.occluded = hidden; view.needsDisplay = true }
        return visible
    }

    func clip(_ covered: [CGRect]) {
        if view.covered != covered {
            view.covered = covered
            view.needsDisplay = true
        }
    }

    func present(_ bounds: CGRect) {
        guard let top = NSScreen.screens.first?.frame.maxY else { return }
        let frame = CGRect(x: bounds.minX, y: top - bounds.maxY, width: bounds.width, height: bounds.height)
        if panel == nil {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.backgroundColor = .clear
            p.isOpaque = false
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.hasShadow = false
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
            p.isExcludedFromWindowsMenu = true
            p.contentView = view
            p.setAccessibilityElement(false)
            panel = p
        }
        if panel?.frame != frame { panel?.setFrame(frame, display: true) }
        if !visible { panel?.orderFrontRegardless() }
        view.expire()
    }

    func update(_ event: Message, host: HostRoom) {
        let id = event.num("user")
        let now = Date.timeIntervalSinceReferenceDate
        switch event.str("t") {
        case "cursor":
            guard id != 0, let p = event.point, let m = host.members[id] else { return }
            view.cursors[id] = (m, p, now)
        case "gone": view.cursors[id] = nil
        case "ping":
            guard let p = event.point, let m = host.members[id] else { return }
            view.pings[id] = (m, p, now)
        case "state":
            view.cursors = [:]
            view.pings = [:]
            view.lines = host.board.ink.lines
        case "ink", "undo", "clearInk": view.lines = host.board.ink.lines
        default: return
        }
        view.needsDisplay = true
    }

    func hide() { if visible { panel?.orderOut(nil) } }
    func clear() {
        hide()
        view.cursors = [:]
        view.occluded.removeAll()
        view.pings = [:]
        view.lines = []
        view.needsDisplay = true
    }
}

final class MarkerView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    var cursors = [Int: (Member, [Double], TimeInterval)]()
    var pings = [Int: (Member, [Double], TimeInterval)]()
    var lines = [Line]()
    var covered = [CGRect]()
    var occluded = Set<Int>()
    func point(_ member: Member, _ p: CGPoint?) {
        if let p {
            cursors[member.id] = (member,[p.x,p.y],Date.timeIntervalSinceReferenceDate)
        } else { cursors[member.id] = nil }
        needsDisplay = true
    }
    private let colors: [NSColor] = [0x087F72,0xD75430,0x7355CD,0x2469CA,0xB73074,0x937016].map { n in
        NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }

    func expire() {
        let now = Date.timeIntervalSinceReferenceDate
        let old = cursors.count
        cursors = cursors.filter { now - $0.value.2 < 6 }
        if old != cursors.count || !pings.isEmpty { needsDisplay = true }
        pings = pings.filter { now - $0.value.2 < 0.85 }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        // Use a separate subtraction for each occluder so two overlapping
        // windows never expose a cursor in the intersection.
        for rect in covered {
            let path = NSBezierPath(rect:bounds)
            path.append(NSBezierPath(rect:rect.intersection(bounds)))
            path.windingRule = .evenOdd
            path.addClip()
        }
        func point(_ p: [Double]) -> CGPoint { CGPoint(x: p[0]*bounds.width, y: p[1]*bounds.height) }
        for line in lines where !line.points.isEmpty {
            let path = NSBezierPath()
            path.move(to: point(line.points[0]))
            for p in line.points { path.line(to: point(p)) }
            path.lineWidth = max(2, bounds.width*0.0035)
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            colors[line.color].setStroke()
            path.stroke()
        }
        for (member, p, time) in pings.values where !occluded.contains(member.id) {
            let c = point(p)
            let r = min(36, 8 + 32 * (Date.timeIntervalSinceReferenceDate - time))
            let path = NSBezierPath(ovalIn: CGRect(x: c.x-r, y: c.y-r, width: r*2, height: r*2))
            colors[member.color].setStroke()
            path.lineWidth = 4
            path.stroke()
        }
        for (member, p, _) in cursors.values where !occluded.contains(member.id) {
            let c = point(p), color = colors[member.color]
            let arrow = NSBezierPath()
            arrow.move(to: c)
            for (x,y) in [(7,23),(12,13),(22,9)] {
                arrow.line(to: CGPoint(x: c.x+CGFloat(x), y: c.y+CGFloat(y)))
            }
            arrow.close()
            arrow.lineJoinStyle = .round
            arrow.lineWidth = 3
            NSColor.white.setStroke()
            arrow.stroke()
            color.setFill()
            arrow.fill()
            let label = NSAttributedString(string: member.name, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
            let size = label.size()
            let box = CGRect(x: max(1,min(c.x+15,bounds.width-size.width-18)), y: max(1,min(c.y+16,bounds.height-25)), width: size.width+16, height: 23)
            NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
            label.draw(at: CGPoint(x: box.minX+8, y: box.midY-size.height/2))
        }
    }
}
