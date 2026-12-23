import AppKit
import PDFKit

// Verify the same PDF, page layout and control-test endpoints without
// presenting a window. PDFKit performs the selection. A live AX/CG event
// test still requires the owner's separate, explicitly requested sample.
@MainActor func pdfChecks() async {
    guard let pdf=SamplePDF.pageView(),let doc=pdf.document, let page=doc.page(at:0) else {
        require(false,"Create disposable PDF")
        return
    }
    let host=NSView(frame:CGRect(x:0,y:0,width:332,height:394))
    host.addSubview(pdf)
    pdf.layoutSubtreeIfNeeded()
    try? await Task.sleep(for:.milliseconds(140))
    require(pdf.window == nil && doc.selectionForEntireDocument?.string == SamplePDF.text &&
            pdf.currentSelection?.string == nil,"Offscreen PDF contains selectable text and starts with no selection")
    func pagePoint(_ p:CGPoint)->CGPoint {
        pdf.convert(pdf.convert(p,from:host),to:page)
    }
    let first=pagePoint(SamplePDF.start),last=pagePoint(SamplePDF.end)
    let bounds=page.bounds(for:.mediaBox)
    require(bounds.contains(first) && bounds.contains(last),"PDF drag stays on the generated page")
    let selection=page.selection(from:first,to:last)
    pdf.setCurrentSelection(selection,animate:false)
    require(pdf.currentSelection?.string == SamplePDF.text,
            "The sample drag endpoints span exactly the expected PDFKit text")
}

#if OFFSCREEN_TEST
// Exercise the adapter and real PDFKit AX readback. A hidden document
// cannot receive desktop pointer events. Feed the decoded window points
// into PDFKit's page selection API instead of posting or stealing focus.
@MainActor func hiddenPDFChecks() async {
    let app=NSApp as! FixtureApplication
    let w=HiddenLabWindow(contentRect:CGRect(x:20,y:50,width:332,height:444),
                          styleMask:[.titled],backing:.buffered,defer:false)
    w.alphaValue=0
    w.ignoresMouseEvents=true
    w.isReleasedWhenClosed=false
    w.identifier=NSUserInterfaceItemIdentifier("Twinpoint.TypingLab")
    w.setAccessibilitySubrole(.standardWindow)
    app.fixture=w
    defer { app.fixture=nil; w.close() }
    let pdf=SamplePDF.pageView()!
    w.contentView!.addSubview(pdf)
    w.contentView!.layoutSubtreeIfNeeded()
    try? await Task.sleep(for:.milliseconds(140))
    let bounds=CGRect(x:w.frame.minX,y:NSScreen.screens[0].frame.maxY-w.frame.maxY,
                      width:w.frame.width,height:w.frame.height)
    let target=WindowTarget(pid:getpid(),id:CGWindowID(w.windowNumber),app:"PDF",
                            bundle:Bundle.main.bundleIdentifier!,bounds:bounds)
    func normalized(_ p:CGPoint)->CGPoint { CGPoint(x:p.x/bounds.width,y:1-p.y/bounds.height) }
    let controller=WindowInteraction<MacWindow>()
    func drive(_ input:WindowInput)->MacWindow? {
        guard case .success(let adapter)=MacWindow.resolve(target:target,overlay:-1,markers:[]) else { return nil }
        if let problem=controller.apply(input,by:1,to:adapter) { print(problem); return nil }
        return adapter
    }
    guard drive(.down(normalized(SamplePDF.start))) != nil,
          drive(.drag(normalized(CGPoint(x:145,y:112)))) != nil,
          let adapter=drive(.up(normalized(SamplePDF.end))),
          let events=adapter.fixtureEvents?.compactMap({NSEvent(cgEvent:$0)}),
          let receipt=adapter.takeReceipt() else { require(false,"PDF drag matched a document container"); return }
    require(events.map(\.type)==[.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseUp] &&
            events.allSatisfy { $0.windowNumber==w.windowNumber },"PDF gesture addresses only the hidden document")
    require(!receipt.confirmed() && controller.selectedDocumentText(for:1)==nil,"Unconfirmed PDF drag cannot supply clipboard text")
    let page=pdf.document!.page(at:0)!
    func point(_ event:NSEvent) -> CGPoint { pdf.convert(pdf.convert(event.locationInWindow,from:nil),to:page) }
    let selected=page.selection(from:point(events.first!),to:point(events.last!))
    pdf.setCurrentSelection(selected,animate:false)
    require(receipt.confirmed() && controller.selectedDocumentText(for:1)==SamplePDF.text,
            "PDFKit confirms the expected text via AXSelectedText without a field editor")
    require(controller.selectedField(for:1)==nil && controller.selectedDocumentText(for:2)==nil,
            "A PDF selection cannot authorize typing or another viewer’s copy")
    pdf.clearSelection()
    require(controller.selectedDocumentText(for:1)==nil,"Changing the PDF selection invalidates copy")
    controller.reset(1)
    pdf.setCurrentSelection(selected,animate:false)
    require(controller.selectedDocumentText(for:1)==nil && !w.isVisible && !app.isActive,
            "Reset forgets the PDF selection and the test never orders a window")
}
#endif
