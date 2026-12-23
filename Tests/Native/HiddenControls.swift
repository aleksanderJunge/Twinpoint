#if OFFSCREEN_TEST
import AppKit

// AppKit omits unordered windows from AXWindows. Expose exactly one
// test-owned window, without bringing it on screen or posting OS events.
// Hit testing, field roles, AX attributes, actions and DOM are real.
final class FixtureApplication: NSApplication {
    weak var fixture:NSWindow?
    override func accessibilityWindows() -> [Any]? { fixture.map { [$0] } ?? [] }
    override func accessibilityHitTest(_ point:NSPoint) -> Any? { fixture?.accessibilityHitTest(point) }
}

@MainActor func hiddenControlChecks() async {
    let app=NSApp as! FixtureApplication
    let lab=TypingLab()
    lab.begin()
    app.fixture=lab.window
    defer { app.fixture=nil; lab.close() }
    await waitFor("Hidden document loaded") { lab.state.num("id") > 0 }
    let w=lab.window
    let bounds=CGRect(x:w.frame.minX,y:NSScreen.screens[0].frame.maxY-w.frame.maxY,
                      width:w.frame.width,height:w.frame.height)
    let target=WindowTarget(pid:getpid(),id:CGWindowID(w.windowNumber),app:"Test",
                            bundle:Bundle.main.bundleIdentifier!,bounds:bounds)
    let controller=WindowInteraction<MacWindow>()
    func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:x/bounds.width,y:1-y/bounds.height) }
    func drive(_ inputs:[WindowInput]) async -> String? {
        for input in inputs {
            switch MacWindow.resolve(target:target,overlay:-1,markers:[]) {
            case .failure(let failure): return failure.message
            case .success(let window):
                if let failure=controller.apply(input,by:1,to:window) { return failure }
                if let receipt=window.takeReceipt() {
                    for _ in 0..<35 where !receipt.confirmed() { try? await Task.sleep(for:.milliseconds(16)) }
                    if !receipt.confirmed() { return receipt.message }
                }
            }
        }
        return nil
    }
    func click(_ x:CGFloat,_ y:CGFloat,word:Bool=false)->[WindowInput] {
        let p=point(x,y)
        return [.down(p,word:word),.up(p)]
    }
    func drag(_ x:CGFloat,_ end:CGFloat,_ y:CGFloat)->[WindowInput] {
        [.down(point(x,y)),.drag(point((x+end)/2,y)),.up(point(end,y))]
    }
    var errors=[String]()
    func expect(_ inputs:[WindowInput],_ label:String,_ matches:()->Bool) async {
        let problem=await drive(inputs)
        for _ in 0..<18 where problem == nil && !matches() { try? await Task.sleep(for:.milliseconds(25)) }
        if problem != nil || !matches() {
            errors.append(label)
            print("MISMATCH",label,problem ?? "unexpected result")
        } else { require(true,label) }
    }
    func selection()->String? {
        guard let field=controller.selectedField(for:1),
              case .success(let surface)=MacWindow.resolve(target:target,overlay:-1,markers:[]) else { return nil }
        return surface.selection(field,caret:controller.caret(for:1))
    }
    lab.field.stringValue="One two"
    await expect(click(367,355)+[.text("z")],"AX click after the last glyph appends at the end") {
        lab.field.stringValue == "One twoz"
    }
    await expect(drag(25,370,355),"AX selects the entire inactive field") { selection()=="One twoz" }
    await expect([.text("Café 🌊"),.edit(.back,extend:false)],"AX replacement and emoji deletion") {
        lab.field.stringValue=="Café "
    }
    lab.field.stringValue="One two"
    await expect(click(43,355,word:true),"AX double click selects a word") { selection()=="One" }
    await expect([.edit(.right,extend:false),.edit(.left,extend:true),.edit(.left,extend:true),
                  .edit(.right,extend:true)],"Shift-arrow reversal shrinks an existing selection") { selection()=="e" }
    await expect([.down(point(25,355)),.drag(point(360,355)),.up(point(25,355)),.text("X")],
                 "A drag returning to its anchor leaves a caret") { lab.field.stringValue=="XOne two" }
    await expect(drag(25,489,355),"A small overshoot stays bound to the original field") { selection()=="XOne two" }
    lab.field.stringValue="Owner change"
    require(selection()==nil,"A changed field cannot be copied through the previous selection")
    let rejected=await drive([.text("!")])
    require(rejected != nil && lab.field.stringValue=="Owner change","An owner edit invalidates a guest caret")
    await expect(click(120,292)+[.text("first"),.edit(.newline,extend:false),.text("second")],
                 "AX multiline typing") { lab.editor.string=="first\nsecond" }
    await expect(drag(23.25,345,312),"AX selects just the first line") {
        lab.editor.selectedRange==NSRange(location:0,length:5)
    }
    lab.editor.isEditable=false
    lab.editor.isSelectable=true
    let protected=await drive([.text("blocked")])
    require(protected != nil && lab.editor.string=="first\nsecond","Read-only text cannot be changed")
    await expect(click(270,419)+[.text("top")],"AX search in a window header") { lab.search.stringValue=="top" }
    await expect(click(90,180)+[.text("a"),.text("b"),.text("c"),.edit(.left,extend:false),.text("d")],
                 "AX typed into WebKit, preserved a middle caret and triggered DOM input") {
        lab.state.str("web")=="abdc" && lab.state.num("webStart")==3 && lab.state.num("edits")>0
    }
    await expect([.edit(.all,extend:false),.text("Blue sky")]+drag(49,216,180),
                 "AX selection reaches the HTML input") { lab.state.num("webSelected")==8 }
    await expect(click(94,112)+[.text("clear"),.edit(.newline,extend:false),.text("sky")],
                 "AX HTML textarea supports newlines") { lab.state.str("notes")=="clear\nsky" }
    await expect(click(302,109)+[.text("a"),.text("b"),.text("c")],"AX HTML contenteditable receives typing") {
        lab.state.str("htmlText")=="abc"
    }
    await expect([.text(" "),.text("d")],"Typing continues after a trailing web space") {
        lab.state.str("htmlText")=="abc d"
    }
    await expect([.text(" "),.text(" "),.text("e")],"Repeated spaces in a web editor preserve typing") {
        lab.state.str("htmlText").replacingOccurrences(of:"\u{a0}",with:" ")=="abc d  e"
    }
    await expect([.text("🌊"),.text(" "),.text("y"),.edit(.back,extend:false),.text("Z")],
                 "Web spacing stays aligned after Unicode edits") {
        lab.state.str("htmlText").replacingOccurrences(of:"\u{a0}",with:" ")=="abc d  e🌊 Z"
    }
    await expect([.edit(.all,extend:false),.text("Fresh start")],
                 "Select All and replace clear obsolete spacing state") { lab.state.str("htmlText")=="Fresh start" }
    let denied=await drive(click(63,29))
    let leaked=await drive([.text("blocked")])
    require(denied != nil && leaked != nil && lab.secure.stringValue.isEmpty,"A secure hit clears the previous target")
    await expect(click(83,380),"AX press on a custom AppKit label") { lab.labelAction.presses==1 }
    await expect(click(352,181),"AX press inside an HTML button fires once") { lab.state.num("pagePresses")==1 }
    await expect(click(316,28),"AX checkbox readback") { lab.toggle.state == .on }
    require(!w.isVisible && !NSApp.isActive,"Real AX controls tested without showing a window")
    require(errors.isEmpty,"Native and HTML fixture results match the AX actions")
}

// Send actions from the real signed viewer through the admitted guest to
// the same MacWindow adapter used by WindowSharing. The pixels below are a
// rendered fixture, never screen-captured content.
@MainActor func hiddenControlsOverNetwork(_ hub:WindowHub,_ peer:InputPeer,_ actor:Int) async throws {
    let app=NSApp as! FixtureApplication
    let lab=TypingLab()
    lab.begin()
    app.fixture=lab.window
    defer { app.fixture=nil; lab.close() }
    await waitFor("Network AX fixture ready") { lab.state.num("id") > 0 }
    let w=lab.window
    let bounds=CGRect(x:w.frame.minX,y:NSScreen.screens[0].frame.maxY-w.frame.maxY,
                      width:w.frame.width,height:w.frame.height)
    let target=WindowTarget(pid:getpid(),id:CGWindowID(w.windowNumber),app:"Test",
                            bundle:Bundle.main.bundleIdentifier!,bounds:bounds)
    let controller=WindowInteraction<MacWindow>()
    lab.field.stringValue="Remote field"
    let view=w.contentView!
    view.layoutSubtreeIfNeeded()
    let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:bitmap)
    guard let picture=bitmap.representation(using:.jpeg,properties:[.compressionFactor:0.78]),
          let surface=hub.register(title:"Hidden controls",size:bounds.size,interactive:true) else {
        require(false,"Create offscreen AX network fixture")
        return
    }
    defer { hub.retire(surface) }
    hub.onReset={ _,who in controller.reset(who) }
    hub.onInput={ id,who,input in
        guard id==surface,case .success(let adapter)=MacWindow.resolve(target:target,overlay:-1,markers:[]) else {
            return InputResult("Fixture changed")
        }
        let problem=controller.apply(input,by:who,to:adapter)
        return InputResult(problem,receipt:adapter.takeReceipt(),effect:adapter.effect)
    }
    let frames=peer.visibleFrames
    hub.setAccess(actor,allowed:true)
    hub.picture(surface,jpeg:picture)
    await waitFor("Second viewer received the AX fixture") { peer.visibleFrames>frames && peer.controlled }
    peer.run("axSelect")
    await waitFor("A network drag changes the actual native selection") {
        lab.field.currentEditor()?.selectedRange == NSRange(location:0,length:12)
    }
    peer.run("axReplace")
    await waitFor("Unicode replaces that native selection over the link") { lab.field.stringValue=="Café 🌊" }
    peer.run("axWeb")
    await waitFor("A network click reaches a nested web button exactly once") { lab.state.num("pagePresses")==1 }
    peer.run("axDraft")
    await waitFor("A burst of network input reaches contenteditable in order") {
        lab.state.str("htmlText")=="Shared draft" && lab.state.num("edits")>0 &&
        (peer.received[.text] ?? 0)>=13
    }
    let current=hub.status(actor)?.actions ?? 0
    peer.run("axSecure")
    await waitFor("A protected hit is refused across the link") {
        hub.status(actor)?.lastRejection != nil && hub.status(actor)?.actions == current+3
    }
    try await Task.sleep(for:.milliseconds(150))
    require(lab.secure.stringValue.isEmpty && lab.state.str("htmlText")=="Shared draft" &&
            lab.field.stringValue=="Café 🌊" && !w.isVisible && !NSApp.isActive,
            "Rejected network typing changes neither the password nor the previous editor")
    hub.setAccess(actor,allowed:false)
}
#endif
