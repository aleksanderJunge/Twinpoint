// Standalone, disposable AppKit example. This program has no networking,
// capture, Accessibility client, filesystem actions or connection to Twinpoint.
// Share it through the ordinary macOS picker like any other app.
import AppKit

final class WindowSwatch: NSView {
    var guides=false
    var size:CGFloat=0.2
    var position=CGPoint(x:95,y:65)
    override var isFlipped:Bool{true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    override func mouseDown(with event:NSEvent){mouseDragged(with:event)}
    override func mouseDragged(with event:NSEvent){
        position=convert(event.locationInWindow,from:nil)
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect){
        let background=NSBezierPath(roundedRect:bounds,xRadius:14,yRadius:14)
        NSColor(srgbRed:0.87,green:0.94,blue:0.90,alpha:1).setFill()
        background.fill();background.addClip()
        if guides{
            NSColor(srgbRed:0.60,green:0.76,blue:0.72,alpha:1).setStroke()
            let path=NSBezierPath()
            for x in stride(from:0,through:bounds.width,by:22){
                path.move(to:CGPoint(x:x,y:0));path.line(to:CGPoint(x:x,y:bounds.height))
            }
            for y in stride(from:0,through:bounds.height,by:22){
                path.move(to:CGPoint(x:0,y:y));path.line(to:CGPoint(x:bounds.width,y:y))
            }
            path.lineWidth=0.6;path.stroke()
        }
        let r=22+size*31
        let x=min(bounds.width-r,max(r,position.x))
        let y=min(bounds.height-r,max(r,position.y))
        NSColor(srgbRed:0.04,green:0.48,blue:0.42,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
        NSColor(srgbRed:1,green:0.78,blue:0.35,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:x-r*0.28,y:y-r*0.28,width:r*0.56,height:r*0.56)).fill()
    }
}

private final class TopView: NSView { override var isFlipped:Bool {true} }

class WindowLab: NSObject {
    let window=NSWindow(contentRect:NSRect(x:138,y:156,width:760,height:415),
                        styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
    let title=NSTextField(frame:CGRect(x:44,y:112,width:316,height:36))
    let subtitle=NSTextField(frame:CGRect(x:400,y:112,width:316,height:36))
    let scale=NSSlider(value:0.2,minValue:0,maxValue:1,target:nil,action:nil)
    let toggle=NSButton(checkboxWithTitle:"Show guides",target:nil,action:nil)
    let paper=WindowSwatch(frame:CGRect(x:44,y:244,width:316,height:131))
    let text=NSTextView(frame:CGRect(x:0,y:0,width:310,height:640))
    let scrollView=NSScrollView(frame:CGRect(x:400,y:245,width:316,height:129))
    var widgets:[NSView] {[title,subtitle,scale,toggle,scrollView,paper]}
    override init(){
        super.init()
        window.isReleasedWhenClosed=false
        window.title="Window Lab"
        window.appearance=NSAppearance(named:.aqua)
        let root=TopView(frame:NSRect(x:0,y:0,width:760,height:415))
        window.contentView=root
        window.backgroundColor = .white
        func label(_ string:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat){
            let f=NSTextField(labelWithString:string)
            f.font=NSFont.systemFont(ofSize:size,weight:.semibold)
            f.textColor=NSColor(srgbRed:0.10,green:0.23,blue:0.21,alpha:1)
            f.sizeToFit();f.setFrameOrigin(NSPoint(x:x,y:y));root.addSubview(f)
        }
        label("Window Lab",42,24,26)
        label("Try two text fields, a slider and a shared canvas.",223,32,14)
        label("Project",42,84,14);label("Location",398,84,14)
        label("Size",42,176,14)
        title.stringValue="Field notes"
        subtitle.stringValue="Aarhus"
        for f in [title,subtitle]{f.font=NSFont.systemFont(ofSize:18);f.isBezeled=true;f.bezelStyle = .roundedBezel}
        scale.frame=CGRect(x:94,y:170,width:266,height:30)
        toggle.frame=CGRect(x:402,y:168,width:250,height:36)
        toggle.font=NSFont.systemFont(ofSize:15)
        paper.setAccessibilityElement(true)
        paper.setAccessibilityRole(.group)
        paper.setAccessibilityLabel("Move the shape")
        title.setAccessibilityLabel("Project")
        subtitle.setAccessibilityLabel("Location")
        scale.setAccessibilityLabel("Shape size")
        scale.target=self
        scale.action=#selector(updateSwatch)
        toggle.target=self
        toggle.action=#selector(updateSwatch)
        updateSwatch()
        scrollView.documentView=text
        text.string = ["Select the project name", "Edit the location", "Move the size slider", "Show the guides", "Drag the shape", "Try the scroll area", "Open a second window with ⌘N", "Share both windows", "Move one local copy", "Close one local copy"].map{"  "+$0}.joined(separator:"\n\n")
        text.font=NSFont.systemFont(ofSize:17)
        text.textColor = .darkGray
        text.backgroundColor=NSColor(srgbRed:0.94,green:0.97,blue:0.95,alpha:1)
        text.isEditable=false
        scrollView.hasVerticalScroller=true
        for v in widgets.reversed(){root.addSubview(v)}
    }
    @objc func updateSwatch() {
        paper.size = CGFloat(scale.doubleValue)
        paper.guides = toggle.state == .on
        paper.needsDisplay=true
    }

}

#if WINDOW_LAB
@main
final class WindowLabDelegate: NSObject, NSApplicationDelegate {
    private var scenes = [WindowLab]()
    private var number = 0
    @objc func newWindow(_ sender: Any?) {
        scenes.removeAll { !$0.window.isVisible && !$0.window.isMiniaturized }
        let lab = WindowLab()
        number += 1
        if number > 1 {
            lab.window.title = "Window Lab \(number)"
            lab.title.stringValue = "Project \(number)"
            lab.subtitle.stringValue = "Lisbon"
            lab.scale.doubleValue = 0.7
            lab.updateSwatch()
        }
        lab.window.center()
        if let last = scenes.last {
            lab.window.setFrameTopLeftPoint(NSPoint(x:last.window.frame.minX+34,y:last.window.frame.maxY-38))
        }
        scenes.append(lab)
        lab.window.makeKeyAndOrderFront(nil)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        let menu=NSMenu()
        let appMenu=NSMenu()
        menu.addItem(withTitle:"Window Lab",action:nil,keyEquivalent:"").submenu=appMenu
        appMenu.addItem(withTitle:"Quit Window Lab",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = NSMenu()
        menu.addItem(withTitle:"File",action:nil,keyEquivalent:"").submenu = file
        file.addItem(withTitle:"New Window",action:#selector(newWindow(_:)),keyEquivalent:"n").target = self
        file.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=NSMenu()
        menu.addItem(withTitle:"Edit",action:nil,keyEquivalent:"").submenu=edit
        edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        NSApp.mainMenu=menu
        newWindow(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    static func main(){
        let app=NSApplication.shared
        let delegate=WindowLabDelegate()
        app.setActivationPolicy(.regular)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
#endif
