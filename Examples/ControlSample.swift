// A small offline window for the local control test. No other apps are
// accessed. Only its window number and fixed pass/fail flags can leave it.
import AppKit
import WebKit
import PDFKit

private final class DragSample:NSView {
    var began=false, moved=false, ended=false
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        began=convert(event.locationInWindow,from:nil).x<70
    }
    override func mouseDragged(with event:NSEvent) {
        moved=began && convert(event.locationInWindow,from:nil).x>190
    }
    override func mouseUp(with event:NSEvent) {
        ended=moved && convert(event.locationInWindow,from:nil).x>190
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        let track=NSBezierPath(roundedRect:bounds,xRadius:12,yRadius:12)
        NSColor.quaternaryLabelColor.setFill()
        track.fill()
        NSColor.systemTeal.setFill()
        NSBezierPath(ovalIn:NSRect(x:ended ? bounds.width-38:10,y:8,width:28,height:28)).fill()
    }
}

@main @MainActor final class ControlSample:NSObject,NSApplicationDelegate,WKNavigationDelegate {
    private let window=NSWindow(contentRect:NSRect(x:0,y:0,width:332,height:444),
        styleMask:[.titled],backing:.buffered,defer:false)
    private let field=NSTextField(frame:NSRect(x:22,y:315,width:288,height:30))
    private let button=NSButton(checkboxWithTitle:"Sample button",target:nil,action:nil)
    private let drag=DragSample(frame:NSRect(x:22,y:22,width:288,height:44))
    private var pdf:PDFView?
    private var page:WKWebView!
    private var pageReady=false, reading=false, webPassed=false, editorPassed=false
    private let channel=DockChannel(read:.standardInput,write:.standardOutput)
    private var previous:Data?

    static func main() {
        guard CommandLine.arguments.count==1,
              let owner=NSRunningApplication(processIdentifier:getppid())?.bundleURL,
              owner.resolvingSymlinksInPath() == Bundle.main.bundleURL.deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        else { exit(0) }
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate=ControlSample()
        app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        channel.onEnd = { NSApp.terminate(nil) }
        channel.start()
        DispatchQueue.main.asyncAfter(deadline:.now()+22) { NSApp.terminate(nil) }
        window.title="Twinpoint · Control test"
        window.isRestorable=false
        window.tabbingMode = .disallowed
        let area=NSScreen.main?.visibleFrame ?? .zero
        window.setFrameTopLeftPoint(CGPoint(x:area.minX+20,y:area.maxY-40))
        let hint=NSTextField(labelWithString:"Testing in this temporary window…")
        hint.font = .systemFont(ofSize:14,weight:.medium)
        hint.frame=NSRect(x:22,y:398,width:290,height:22)
        button.frame=NSRect(x:22,y:359,width:288,height:26)
        field.stringValue="Select me"
        field.font = .systemFont(ofSize:16)
        field.bezelStyle = .roundedBezel
        drag.setAccessibilityElement(true)
        drag.setAccessibilityRole(.group)
        drag.setAccessibilityLabel("Sample drag")
        pdf=SamplePDF.pageView()
        if let pdf { window.contentView?.addSubview(pdf) }
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        page=WKWebView(frame:NSRect(x:22,y:170,width:288,height:104),configuration:config)
        page.navigationDelegate=self
        for v in [hint,button,field,drag,page!] as [NSView] { window.contentView?.addSubview(v) }
        window.initialFirstResponder=nil
        #if OFFSCREEN_TEST
        window.alphaValue=0
        window.ignoresMouseEvents=true
        #else
        window.orderFrontRegardless()
        window.makeMain()
        #endif
        window.makeFirstResponder(nil)
        let html="""
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
        <style>:root{color-scheme:light dark}body{margin:0}input,div{box-sizing:border-box;width:100%;
        height:44px;font:16px -apple-system}div{margin-top:14px;border:1px solid #aaa;
        border-radius:7px;padding:10px}div:empty:before{content:"Sample editor";color:GrayText}</style>
        <input id="sample" type="search" placeholder="Sample web field" autocomplete="off">
        <div id="compose" role="textbox" aria-label="Sample editor" contenteditable="true"></div>
        <script>
        const field=document.getElementById('sample'),editor=document.getElementById('compose');
        let changed=false,edited=false;
        field.addEventListener('input',()=>changed=true);
        editor.addEventListener('input',()=>edited=true);
        </script>
        """
        page.loadHTMLString(html,baseURL:nil)
        Timer.scheduledTimer(withTimeInterval:0.07,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.publish() }
        }
    }

    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { pageReady=true }

    private func publish() {
        if pageReady && !reading && (!webPassed || !editorPassed) {
            reading=true
            page.evaluateJavaScript("[changed && field.value==='Hello', edited && editor.textContent==='Hello world']") { [weak self] value,_ in
                self?.reading=false
                guard let flags=value as? [Bool],flags.count==2 else { return }
                self?.webPassed=flags[0]
                self?.editorPassed=flags[1]
            }
        }
        #if OFFSCREEN_TEST
        precondition(!NSApp.isActive && !window.isVisible)
        #endif
        let flags:[String:Any]=["window":window.windowNumber,"button":button.state == .on,
            "range":field.currentEditor()?.selectedRange == NSRange(location:0,length:9),
            "edit":field.stringValue == "Hello","drag":drag.ended,
            "pdf":pdf?.currentSelection?.string == SamplePDF.text,
            "ready":pageReady,"web":webPassed,"editor":editorPassed]
        if let bytes=try? JSONSerialization.data(withJSONObject:flags,options:.sortedKeys), bytes != previous {
            channel.send(bytes)
            previous=bytes
        }
    }
}
