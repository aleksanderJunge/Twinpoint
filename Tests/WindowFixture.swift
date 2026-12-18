// A real AppKit window belonging to the UI test. ScreenCaptureKit captures
// its live pixels. A test-only adapter operates its own AppKit elements, so
// tests need no Accessibility privileges and never send events to another app.
import AppKit

final class WindowFixture: WindowLab, WindowSurface {
    let controller=WindowInteraction<WindowFixture>()
    private var ranges = [ObjectIdentifier:NSRange]()
    var gestureCount=0
    var edits=0
    var scrollCount=0
    var bounds:CGRect {CGRect(origin:.zero,size:window.frame.size)}
    private var top:CGFloat {bounds.height-window.contentView!.bounds.height}
    override init(){
        super.init()
        window.orderBack(nil)
        window.displayIfNeeded()
    }
    func relative(_ point:CGPoint)->CGPoint{CGPoint(x:point.x,y:point.y-top)}
    func hit(_ point:CGPoint)->NSView?{widgets.first{$0.frame.contains(relative(point))}}
    func same(_ a:NSView,_ b:NSView)->Bool{a===b}
    func kind(_ v:NSView)->WidgetKind{
        if v===title || v===subtitle {return .text}
        if v===scale{return .slider}
        if v===toggle{return .button}
        if v===paper{return .canvas}
        return .unavailable
    }
    func press(_ e:NSView)->Bool{
        guard e===toggle else{return false}
        toggle.performClick(nil);return true
    }
    func select(_ e:NSView,from:CGPoint,to:CGPoint,caret:TextCaret)->Bool{
        guard let f=e as? NSTextField else{return false}
        ranges[ObjectIdentifier(f)]=NSRange(location:f.stringValue.utf16.count,length:0)
        return true
    }
    func edit(_ e:NSView,input:WindowInput,caret:TextCaret)->Bool{
        guard let f=e as? NSTextField,let sel=ranges[ObjectIdentifier(f)],
              let change=TextChange.plan(input,selected:sel,in:f.stringValue,multiline:false) else{return false}
        if let value=change.insert{
            f.stringValue=(f.stringValue as NSString).replacingCharacters(in:change.selection,with:value)
            ranges[ObjectIdentifier(f)]=NSRange(location:change.selection.location+value.utf16.count,length:0)
            edits+=1
        }else{ranges[ObjectIdentifier(f)]=change.selection}
        return true
    }
    func adjust(_ e:NSView,to p:CGPoint)->Bool{
        scale.doubleValue=max(0,min(1,(p.x-scale.frame.minX)/scale.frame.width))
        updateSwatch()
        return true
    }
    func scroll(_ e:NSView,at p:CGPoint,amount:Int)->Bool{
        guard e===scrollView else{return false}
        scrollView.contentView.scroll(to:CGPoint(x:0,y:amount>0 ? 80:0));scrollCount+=1
        return true
    }
    func gesture(_ e:NSView,points:[CGPoint],clicks:Int)->Bool {
        guard e===paper,let p=points.last else{return false}
        paper.position=CGPoint(x:p.x-paper.frame.minX,y:relative(p).y-paper.frame.minY)
        updateSwatch()
        gestureCount+=1
        return true
    }
}
