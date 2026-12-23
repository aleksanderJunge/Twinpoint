import AppKit
import CryptoKit

private final class SelectionMark: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// Optional on-device exercise. Only this class's own disposable controls are
// bound directly. Sharing another process always goes through the picker
// and the separately authorized MacWindow adapter.
final class ExampleDocument: WindowLab, WindowSurface {
    let controller = WindowInteraction<ExampleDocument>()
    private let cursor = SelectionMark()
    let label: String
    var bounds: CGRect { CGRect(origin:.zero,size:window.frame.size) }
    private var top: CGFloat { bounds.height-window.contentView!.bounds.height }

    init(_ index: Int) {
        label = index == 0 ? "Field notes" : "North light"
        super.init()
        window.animationBehavior = .none
        window.title = label + "  ·  Original"
        title.stringValue = label
        if index == 1 {
            subtitle.stringValue = "Lisbon"
            scale.doubleValue = 0.65
            toggle.state = .on
            updateSwatch()
        }
        text.string = "  Edit either copy\n\n  Drag the size slider\n\n  Toggle the grid\n\n  Move the shape\n\n  Switch windows with ⌘\u{60}\n\n  Close a copy with ⌘W\n\n  Reopen it from the menu"
        cursor.wantsLayer = true
        cursor.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.5).cgColor
        cursor.isHidden = true
        window.contentView?.addSubview(cursor)
        window.initialFirstResponder = nil
        window.makeFirstResponder(nil)
    }

    private func local(_ point: CGPoint) -> CGPoint { CGPoint(x:point.x,y:point.y-top) }
    func hit(_ point: CGPoint) -> NSView? { widgets.first { $0.frame.contains(local(point)) } }
    func same(_ a: NSView,_ b: NSView) -> Bool { a === b }
    func kind(_ v: NSView) -> WidgetKind {
        if v === title || v === subtitle { return .text }
        if v === scale { return .slider }
        if v === toggle { return .button }
        if v === paper { return .canvas }
        return .unavailable
    }
    func press(_ v: NSView) -> Bool {
        guard v === toggle else { return false }
        toggle.performClick(nil)
        return true
    }
    private func width(_ text: String, _ field: NSTextField) -> CGFloat {
        (text as NSString).size(withAttributes:[.font:field.font!]).width
    }
    private func index(_ x: CGFloat, _ field: NSTextField) -> Int {
        let goal = x-field.frame.minX-7
        var prior: CGFloat = 0
        var location = 0
        let text = field.stringValue
        for index in text.indices {
            let left = text.index(after:index)
            let extent = width(String(text[..<left]),field)
            if goal < (prior+extent)/2 { break }
            prior = extent
            location = left.utf16Offset(in:text)
        }
        return location
    }
    private func digest(_ field:NSTextField) -> Data {
        Data(SHA256.hash(data:Data(field.stringValue.utf8)))
    }
    private func update(_ field:NSTextField, _ range:NSRange, _ caret:TextCaret, fixed:Int?=nil) {
        caret.remember(range,digest:digest(field),fixed:fixed)
        let ns = field.stringValue as NSString
        let origin = field.frame.minX+7
        let limit = field.frame.maxX-9
        let x = min(limit,origin+width(ns.substring(to:range.location),field))
        let end = min(limit,origin+width(ns.substring(to:NSMaxRange(range)),field))
        cursor.frame = CGRect(x:x,y:field.frame.minY+7,width:max(2,end-x),height:22)
        cursor.isHidden = false
    }
    func reset(_ id: Int) { controller.reset(id); cursor.isHidden = true }
    func select(_ v: NSView, from: CGPoint, to: CGPoint, caret:TextCaret) -> Bool {
        guard let field = v as? NSTextField, field.stringValue.utf16.count <= 256 else { return false }
        let a = index(from.x,field), b = index(to.x,field)
        if from==to,caret.selectWord,let word=TextGeometry.word(at:a,in:field.stringValue) {
            update(field,word,caret)
        } else { update(field,NSRange(location:min(a,b),length:abs(a-b)),caret,fixed:a) }
        return true
    }
    func selection(_ id: Int) -> String? {
        guard let field = controller.selectedField(for:id) as? NSTextField,
              let sel=controller.caret(for:id)?.range(for:digest(field)), sel.length>0,
              NSMaxRange(sel) <= field.stringValue.utf16.count else { return nil }
        return (field.stringValue as NSString).substring(with:sel)
    }
    func edit(_ v: NSView, input: WindowInput, caret:TextCaret) -> Bool {
        guard let field = v as? NSTextField, let sel=caret.range(for:digest(field)),
              let plan=TextChange.plan(input,selected:sel,in:field.stringValue,multiline:false,
                                       fixedEnd:caret.fixedEnd) else { return false }
        if let str = plan.insert {
            let edited = (field.stringValue as NSString).replacingCharacters(in:plan.selection,with:str)
            guard edited.utf16.count <= 256 else { return false }
            field.stringValue = edited
            update(field,NSRange(location:plan.selection.location+str.utf16.count,length:0),caret)
        } else {
            let fixed:Int?
            if case .edit(_,extend:true)=input { fixed=caret.fixedEnd } else { fixed=nil }
            update(field,plan.selection,caret,fixed:fixed)
        }
        return true
    }
    func adjust(_ v: NSView, to p: CGPoint) -> Bool {
        guard v === scale else { return false }
        scale.doubleValue = min(1,max(0,(p.x-scale.frame.minX)/scale.frame.width))
        updateSwatch()
        return true
    }
    func scroll(_ v: NSView, at p: CGPoint, amount: Int) -> Bool {
        guard v === scrollView else { return false }
        let clip = scrollView.contentView
        let y = clip.bounds.minY + CGFloat(amount)*42
        clip.scroll(to:CGPoint(x:0,y:min(max(0,text.frame.height-clip.bounds.height),max(0,y))))
        scrollView.reflectScrolledClipView(clip)
        return true
    }
    func gesture(_ v: NSView, points: [CGPoint], clicks: Int) -> Bool {
        guard v === paper, let p = points.last else { return false }
        paper.position = CGPoint(x:p.x-paper.frame.minX,y:local(p).y-paper.frame.minY)
        updateSwatch()
        return true
    }
}
