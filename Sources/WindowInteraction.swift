import Foundation

// A surface is resolved by the host, never by the remote client. The platform
// adapter supplies window-bound element handles, not screen coordinates, to
// the gesture state machine. A saved handle is rechecked before every edit.
enum WidgetKind { case button, text, slider, canvas, unavailable }

// A field editor can disappear when its window loses key status. Keep a
// short-lived caret for value-only controls. The adapter must revalidate the
// exact value before using it. No text is retained or sent to the guest.
final class TextCaret {
    let selectWord:Bool
    init(selectWord:Bool = false) { self.selectWord=selectWord }
    // Selection direction is lost in an NSRange. Retain its fixed end
    // only while it is still a boundary of the verified range.
    private var anchor: (Data, NSRange)?
    private(set) var fixedEnd:Int?
    private(set) var isPrivate=false
    var webSpaces=WebSpaces()
    func clear() { anchor = nil; fixedEnd=nil; isPrivate=false; webSpaces=WebSpaces() }
    func remember(_ range:NSRange, digest:Data, fixed:Int?=nil, privateOnly:Bool=false) {
        if anchor?.0 != digest { webSpaces=WebSpaces() }
        anchor = (digest,range)
        fixedEnd = fixed == NSMaxRange(range) ? NSMaxRange(range) : range.location
        isPrivate=privateOnly
    }
    func range(for digest:Data) -> NSRange? { anchor?.0 == digest ? anchor?.1 : nil }
    var active:Bool { anchor != nil }
}

protocol WindowSurface {
    associatedtype Element
    var bounds: CGRect { get }
    func hit(_ point: CGPoint) -> Element?
    func same(_ a: Element, _ b: Element) -> Bool
    func kind(_ element: Element) -> WidgetKind
    func press(_ element: Element) -> Bool
    func press(_ element: Element, at point: CGPoint) -> Bool
    func select(_ element: Element, from: CGPoint, to: CGPoint, caret: TextCaret) -> Bool
    func edit(_ element: Element, input: WindowInput, caret: TextCaret) -> Bool
    func permitsHeaderField(_ element:Element, at point:CGPoint) -> Bool
    func adjust(_ element: Element, to point: CGPoint) -> Bool
    func scroll(_ element: Element, at: CGPoint, amount: Int) -> Bool
    func gesture(_ element: Element, points: [CGPoint], clicks: Int) -> Bool
    var gestureFailure: String? { get }
    var documentCopy:(() -> String?)? { get }
}

extension WindowSurface {
    var gestureFailure: String? { nil }
    var documentCopy:(() -> String?)? { nil }
    func permitsHeaderField(_ element:Element, at point:CGPoint) -> Bool { false }
    func press(_ element: Element, at point: CGPoint) -> Bool { press(element) }
}

final class WindowInteraction<Surface: WindowSurface> {
    private struct Drag {
        let element: Surface.Element
        let kind: WidgetKind
        let start: CGPoint
        var path: [CGPoint]
        let when: TimeInterval
        let double:Bool
    }
    private var drag = [Int:Drag]()
    private var fields = [Int:(element:Surface.Element,caret:TextCaret)]()
    private var documents=[Int:() -> String?]()
    private var taps = [Int:(when:TimeInterval,point:CGPoint,element:Surface.Element)]()
    private let clock:()->TimeInterval
    init(clock:@escaping ()->TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.clock=clock }
    private let blocked = "Click inside the selected window. Title bars, dialogs and protected controls are unavailable."
    private let unsupported = "This control doesn’t support editing through macOS Accessibility."
    private let front = "Bring the shared app to the front on the host Mac for this gesture."

    func reset(_ id: Int) {
        drag[id] = nil
        fields[id] = nil
        documents[id] = nil
        taps[id] = nil
    }
    func clear() {
        drag.removeAll()
        fields.removeAll()
        documents.removeAll()
        taps.removeAll()
    }

    func selectedDocumentText(for id:Int) -> String? { documents[id]?() }
    func selectedField(for id: Int) -> Surface.Element? { fields[id]?.element }
    func caret(for id:Int) -> TextCaret? { fields[id]?.caret }

    func apply(_ input: WindowInput, by id: Int, to surface: Surface) -> String? {
        let bounds=surface.bounds
        let now=clock()
        for actor in Array(drag.keys) {
            if let gesture=drag[actor],now-gesture.when>=12{reset(actor)}
        }
        func local(_ p: CGPoint, allowField:Bool = false) -> CGPoint? {
            let q=CGPoint(x:bounds.minX+p.x*bounds.width,y:bounds.minY+p.y*bounds.height)
            guard bounds.insetBy(dx:5,dy:5).contains(q), allowField || q.y >= bounds.minY+36 else {return nil}
            return q
        }
        switch input {
        case .reset: reset(id);return nil
        case .down(let p,let word):
            let prior=taps.removeValue(forKey:id)
            drag[id]=nil
            fields[id]=nil
            documents[id]=nil
            guard let q=local(p,allowField:true) else {return blocked}
            guard let element=surface.hit(q) else {return "The app didn’t expose a safe control at this point."}
            let kind=surface.kind(element)
            guard q.y >= bounds.minY+36 || (kind == .text && surface.permitsHeaderField(element,at:q)) else { return blocked }
            guard kind != .unavailable else {return "This control is protected or doesn’t support interaction."}
            if drag.values.contains(where:{surface.same($0.element,element)}) {
                return "Someone else is dragging this control."
            }
            // Only the most recent click may type in the same field. A second
            // person can keep a separate handle to a different editable field.
            for other in Array(fields.keys) {
                if let field=fields[other], surface.same(element,field.element) {fields[other]=nil}
            }
            if kind == .text {
                let caret = TextCaret(selectWord:word)
                guard surface.select(element,from:q,to:q,caret:caret) else {return surface.gestureFailure ?? unsupported}
                fields[id]=(element,caret)
            }
            if kind == .slider && !surface.adjust(element,to:q) {return unsupported}
            // Network jitter can separate two presses which AppKit already
            // classified as a double click. Still require a successful first
            // click on this same element, close in space and time.
            let double=kind == .canvas && prior.map {
                (0..<(word ? 1.5 : 0.43)).contains(now-$0.when) &&
                hypot(q.x-$0.point.x,q.y-$0.point.y)<4 && surface.same(element,$0.element)
            } == true
            drag[id]=Drag(element:element,kind:kind,start:q,path:[q],when:now,double:double)
            return nil
        case .drag(let p), .up(let p):
            guard var d=drag[id] else{return nil}
            let end: Bool
            if case .up = input {end=true} else {end=false}
            if end {drag[id]=nil}
            guard let q=local(p,allowField:d.kind == .text), now-d.when<12 else{reset(id);return blocked}
            let moved=hypot(d.start.x-q.x,d.start.y-q.y)>2
            switch d.kind {
            case .slider:
                guard surface.adjust(d.element,to:q) else{reset(id);return unsupported}
            case .text:
                guard let field=fields[id], surface.same(field.element,d.element),
                      q.y >= bounds.minY+36 || surface.permitsHeaderField(d.element,at:q) else { reset(id);return blocked }
                // Returning to the anchor must collapse the selection.
                // Releasing at the last sample needs no second AX write.
                let last=d.path.last ?? d.start
                let endpoint=moved ? q : d.start
                if endpoint != last {
                    guard surface.select(d.element,from:d.start,to:endpoint,caret:field.caret) else {
                        reset(id)
                        return surface.gestureFailure ?? "This app couldn’t select that text. Keep the drag inside the same text field."
                    }
                    if !end { d.path=[endpoint]; drag[id]=d }
                }
            case .button:
                if !end {return nil}
                guard let hit=surface.hit(q),surface.same(d.element,hit),
                      surface.kind(hit) == .button else {return blocked}
                if !surface.press(hit,at:q) {
                    return surface.gestureFailure ?? "The app didn’t confirm the button press."
                }
            case .canvas:
                // Don't hold a synthetic mouse button while waiting on a
                // network. Commit one bounded gesture on release, or discard
                // the whole gesture on blur, expiry, a resize or a disconnect.
                if let last=d.path.last, hypot(last.x-q.x,last.y-q.y)>2 || (end && d.path.count>1 && q != last) {
                    d.path.append(q)
                }
                if !end {
                    if d.path.count>40 { d.path = d.path.enumerated().compactMap { $0.offset%2==0 ? $0.element:nil } }
                    drag[id]=d
                    return nil
                }
                let double=d.double && d.path.count==1
                guard surface.gesture(d.element,points:d.path,clicks:double ? 2:1) else {
                    return surface.gestureFailure ?? front
                }
                documents[id]=surface.documentCopy
                if d.path.count==1 && !double { taps[id]=(now,q,d.element) }
            case .unavailable: return blocked
            }
            return nil
        case .wheel(let p,let amount):
            guard let q=local(p), let element=surface.hit(q) else{return blocked}
            guard surface.scroll(element,at:q,amount:amount) else {
                return surface.gestureFailure ?? "Scroll inside a supported area of the shared app."
            }
            return nil
        case .edit, .text:
            guard let field=fields[id], surface.kind(field.element) == .text else{
                fields[id]=nil
                return "Click an editable text field first."
            }
            guard surface.edit(field.element,input:input,caret:field.caret) else{
                fields[id]=nil
                return surface.gestureFailure ?? unsupported
            }
            return nil
        }
    }
}
