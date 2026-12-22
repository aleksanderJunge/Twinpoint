import AppKit
import CoreText
import PDFKit

// A page of real, selectable PDF text. The sample is generated in memory
// and never opens a PDF from the user's Mac or a remote source.
@MainActor enum SamplePDF {
    static let text="Twinpoint document"
    static let frame=CGRect(x:22,y:78,width:288,height:72)
    static let start=CGPoint(x:50,y:112)
    static let end=CGPoint(x:277,y:112)

    static func pageView() -> PDFView? {
        let data=NSMutableData()
        var box=CGRect(x:0,y:0,width:272,height:62)
        guard let consumer=CGDataConsumer(data:data),
              let context=CGContext(consumer:consumer,mediaBox:&box,nil) else { return nil }
        context.beginPDFPage(nil)
        context.textPosition=CGPoint(x:27,y:24)
        let label=NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:19)])
        CTLineDraw(CTLineCreateWithAttributedString(label),context)
        context.endPDFPage()
        context.closePDF()
        guard let document=PDFDocument(data:data as Data),document.pageCount==1 else { return nil }
        let view=PDFView(frame:frame)
        view.displayMode = .singlePage
        view.displaysPageBreaks=false
        view.document=document
        view.scaleFactor=1
        return view
    }
}
