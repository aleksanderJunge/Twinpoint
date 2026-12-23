// This fixture is built only for tests. The observer reads the controls
// (including the WebKit DOM) independently of Twinpoint and Accessibility.
import AppKit
import WebKit

// A custom AppKit control whose semantic role is a group, like some
// toolbar-free SwiftUI and hybrid controls. Activation is explicit.
final class LabelAction:NSView {
    var presses=0
    override func accessibilityPerformPress() -> Bool {
        presses += 1
        return true
    }
}

#if OFFSCREEN_TEST
final class HiddenLabWindow:NSWindow {
    override func order(_ place:NSWindow.OrderingMode, relativeTo otherWin:Int) {
        if place == .out { super.order(place,relativeTo:otherWin) }
    }
    override func makeKeyAndOrderFront(_ sender:Any?) {}
    override func orderFrontRegardless() {}
}
#else
typealias HiddenLabWindow = NSWindow
#endif
#if !NATIVE_TEST
@main
#endif
@MainActor final class TypingLab: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    let window = HiddenLabWindow(contentRect:NSRect(x:80,y:120,width:500,height:440),
                          styleMask:[.titled,.fullSizeContentView], backing:.buffered,defer:false)
    let field = NSTextField(frame:NSRect(x:18,y:340,width:460,height:30))
    let editor = NSTextView(frame:NSRect(x:18,y:224,width:460,height:96))
    let search = NSSearchField(frame:NSRect(x:148,y:406,width:322,height:26))
    let secure = NSSecureTextField(frame:NSRect(x:18,y:14,width:220,height:28))
    let labelAction=LabelAction(frame:NSRect(x:18,y:373,width:185,height:24))
    let toggle = NSButton(checkboxWithTitle:"Mark",target:nil,action:nil)
    #if NATIVE_TEST
    // Legacy WebKit is used only in this offline, same-process test. Its
    // accessibility objects live in the test process, unlike WKWebView's
    // web-content helper which requires a cross-process macOS grant.
    let web = WebView(frame:NSRect(x:18,y:56,width:460,height:154))
    #else
    let web = WKWebView(frame:NSRect(x:18,y:56,width:460,height:154))
    #endif
    var result:URL?
    var state = [String:Any]()
    var coverRequested = false
    private var timer:Timer?
    let parent = getppid()
    var checking = false
    var cover: NSWindow?

    static func main() {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let app = NSApplication.shared
        let lab = TypingLab()
        lab.result = URL(fileURLWithPath:CommandLine.arguments[1])
        app.setActivationPolicy(.accessory)
        app.delegate = lab
        withExtendedLifetime(lab) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        begin()
        Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in
            if self?.parent != getppid() { exit(0) }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+180) { exit(0) }
    }

    func begin() {
        window.identifier = NSUserInterfaceItemIdentifier("Twinpoint.TypingLab")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let screen=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:800,height:600)
        window.setFrame(NSRect(x:screen.minX+50,y:screen.maxY-490,width:500,height:440),display:false)
        window.tabbingMode = .disallowed
        window.title = "Twinpoint typing fixture"
        editor.isRichText = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        field.placeholderString = "Local test document"
        secure.placeholderString = "Protected test control"
        toggle.frame = NSRect(x:280,y:14,width:130,height:28)
        labelAction.setAccessibilityElement(true)
        labelAction.setAccessibilityRole(.group)
        labelAction.setAccessibilityLabel("Sample action")
        for v in [field, editor, search, secure, toggle, labelAction, web] as [NSView] { window.contentView!.addSubview(v) }
        window.initialFirstResponder = nil
        #if OFFSCREEN_TEST
        window.alphaValue=0
        window.ignoresMouseEvents=true
        window.setAccessibilitySubrole(.standardWindow)
        window.contentView?.layoutSubtreeIfNeeded()
        #else
        window.orderFrontRegardless()
        #endif
        window.makeFirstResponder(nil)
        let html = """
            <!doctype html><meta charset="utf-8">
            <style>body{margin:0}input,textarea,#compose{position:absolute;left:8px;width:210px;
            font:18px -apple-system;height:40px;box-sizing:border-box}input{top:10px}textarea{top:78px}
            #compose{top:78px;left:232px;border:1px solid #aaa}
            button{position:absolute;top:10px;left:232px;width:210px;height:40px}</style>
            <input type="search" id="q" aria-label="Test search" autocomplete="off">
            <textarea id="notes" aria-label="Test web editor"></textarea>
            <div id="compose" contenteditable="true" role="textbox" aria-label="Compose"></div>
            <button onclick="presses++"><span>Press</span></button>
            <script>var presses=0;var edits = 0; document.addEventListener('input', () => edits++)</script>
            """
        #if NATIVE_TEST
        web.mainFrame.loadHTMLString(html,baseURL:nil)
        observeChanges()
        #else
        web.navigationDelegate = self
        web.loadHTMLString(html,baseURL:nil)
        #endif
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        observeChanges()
    }

    private func observeChanges() {
        timer = Timer.scheduledTimer(withTimeInterval:0.08,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.observe() }
        }
    }

    func close() {
        timer?.invalidate()
        #if !NATIVE_TEST
        web.navigationDelegate = nil
        #endif
        cover?.close()
        window.close()
    }

    private func observe() {
        guard !checking else { return }
        if cover == nil && (coverRequested || result.map { FileManager.default.fileExists(atPath:$0.path+".cover") } == true) {
            let other = NSWindow(contentRect:window.frame.offsetBy(dx:12,dy:-14),styleMask:[.titled],
                                 backing:.buffered,defer:false)
            other.title = "Unshared sibling"
            other.isReleasedWhenClosed = false
            other.contentView!.addSubview(NSTextField(frame:field.frame))
            other.order(.above,relativeTo:window.windowNumber)
            cover = other
        }
        checking = true
        let script="[document.querySelector('#q').value,document.querySelector('#notes').value,edits,document.querySelector('#q').selectionEnd-document.querySelector('#q').selectionStart,document.getElementById('compose').textContent,presses,document.querySelector('#q').selectionStart]"
        func report(_ data:Any?) {
            self.checking = false
            guard let values=data as? [Any], values.count == 7 else { return }
            let sibling = self.cover?.contentView?.subviews.first as? NSTextField
            let selection = self.field.currentEditor()?.selectedRange
            let record:[String:Any] = ["id":self.window.windowNumber, "field":self.field.stringValue,
                "editor":self.editor.string, "search":self.search.stringValue, "protected":self.secure.stringValue.isEmpty,
                "selection":selection?.length ?? -1, "start":selection?.location ?? -1,
                "longSelection":self.editor.selectedRange.length, "longStart":self.editor.selectedRange.location,
                "nativePresses":self.labelAction.presses,"htmlText":values[4],"pagePresses":values[5],"webStart":values[6],
                "webSelected":values[3], "web":values[0],"notes":values[1],"edits":values[2],"marked":self.toggle.state == .on,
                "covered":self.cover != nil,"sibling":sibling?.stringValue ?? ""]
            self.state = record
            if let result=self.result { try? JSONSerialization.data(withJSONObject:record).write(to:result,options:.atomic) }
        }
        #if NATIVE_TEST
        let raw=web.stringByEvaluatingJavaScript(from:"JSON.stringify(\(script))") ?? ""
        report(try? JSONSerialization.jsonObject(with:Data(raw.utf8)))
        #else
        web.evaluateJavaScript(script) { data, _ in report(data) }
        #endif
    }
}
