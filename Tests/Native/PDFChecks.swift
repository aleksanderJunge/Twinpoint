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
