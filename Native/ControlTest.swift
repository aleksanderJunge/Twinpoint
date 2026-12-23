import AppKit
import ApplicationServices
import SwiftUI

// Explicitly started from this Mac's permissions panel. The target is a
// fresh, bundled sample process identified by its private pipe, bundle path,
// PID and WindowServer ID. The network cannot start or address this test.
@MainActor final class ControlTest: ObservableObject {
    nonisolated static var bundleID:String { (Bundle.main.bundleIdentifier ?? "local.twinpoint.windows")+".sample" }
    struct Result: Identifiable {
        let id:String
        let passed:Bool
        let reason:String?
    }
    @Published private(set) var results=[Result]()
    @Published private(set) var running=false
    @Published private(set) var status=""
    private var process:Process?
    private var channel:DockChannel?
    private var flags=Message()
    private var task:Task<Void,Never>?
    private var generation=0
    private var directory:URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Twinpoint Sample.app") }

    func run() {
        guard !running,AXIsProcessTrusted() else { return }
        generation += 1
        results=[]
        status="Opening a temporary sample window…"
        running=true
        let token=generation
        task=Task { [weak self] in
            guard let self else { return }
            await self.perform(token)
            if self.generation == token { self.stop() }
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task=nil
        channel?.close()
        channel=nil
        if let process {
            DispatchQueue.main.asyncAfter(deadline:.now()+1) {
                if process.isRunning { process.terminate() }
            }
        }
        process=nil
        flags=[:]
        running=false
    }

    private func launch() throws {
        guard let bundle=Bundle(url:directory),bundle.bundleIdentifier == Self.bundleID,
              let url=bundle.executableURL, url.lastPathComponent == "Sample" else { throw CocoaError(.fileNoSuchFile) }
        let child=Process(), input=Pipe(), output=Pipe()
        child.executableURL=url
        child.standardInput=input
        child.standardOutput=output
        try child.run()
        process=child
        let pipe=DockChannel(read:output.fileHandleForReading,write:input.fileHandleForWriting)
        channel=pipe
        pipe.onData = { [weak self,weak pipe] bytes in
            guard let self, self.channel === pipe, bytes.count < 512,
                  let state=try? JSONSerialization.jsonObject(with:bytes) as? Message else { return }
            self.flags=state
        }
        pipe.start()
    }

    private func valid(_ child:Process) -> Bool {
        guard process === child, child.isRunning,
              let app=NSRunningApplication(processIdentifier:child.processIdentifier),
              app.bundleIdentifier == Self.bundleID,
              app.bundleURL?.resolvingSymlinksInPath().path == directory.resolvingSymlinksInPath().path else { return false }
        return true
    }

    private func sample() async -> WindowTarget? {
        do { try launch() } catch { return nil }
        guard let child=process else { return nil }
        for _ in 0..<100 {
            guard !Task.isCancelled,child.isRunning else { return nil }
            if let id=CGWindowID(exactly:flags.num("window")),id>0,valid(child) {
                var target=WindowTarget(pid:child.processIdentifier,id:id,app:"Sample",bundle:Self.bundleID,bounds:.zero)
                if let rect=target.geometry(),rect.width == 332,(444...536).contains(rect.height) {
                    target.bounds=rect
                    return target
                }
            }
            try? await Task.sleep(for:.milliseconds(60))
        }
        return nil
    }

    private func perform(_ token:Int) async {
        guard let target=await sample(), let child=process else {
            if token == generation { status="The sample didn’t open. Reopen this copy of Twinpoint and try again." }
            return
        }
        let controller=WindowInteraction<MacWindow>()
        func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
            CGPoint(x:x/target.bounds.width,y:1-y/target.bounds.height)
        }
        func test(_ name:String,_ key:String,_ actions:[WindowInput]) async {
            guard token == generation else { return }
            status="Checking \(name.lowercased())…"
            var problem:String?
            for input in actions {
                guard token == generation,valid(child),AXIsProcessTrusted(),
                      flags.num("window") == Int(target.id) else { return }
                switch MacWindow.resolve(target:target,overlay:-1,markers:[]) {
                case .failure(let error): problem=error.message
                case .success(let surface):
                    problem=controller.apply(input,by:1,to:surface)
                    if let receipt=surface.takeReceipt() {
                        for _ in 0..<24 {
                            guard token == generation,valid(child),AXIsProcessTrusted() else { return }
                            if receipt.confirmed() { break }
                            try? await Task.sleep(for:.milliseconds(25))
                        }
                        if !receipt.confirmed() { problem=receipt.message }
                    }
                }
                if problem != nil { break }
            }
            if problem == nil {
                for _ in 0..<26 where !flags.flag(key) {
                    guard token == generation,valid(child) else { return }
                    try? await Task.sleep(for:.milliseconds(45))
                }
            }
            guard token == generation else { return }
            let passed=problem == nil && flags.flag(key)
            let fallback=key == "pdf" ? "The page received no selection. Some PDFs need the original window in front." :
                "The sample didn’t receive the change."
            results.append(Result(id:name,passed:passed,reason:passed ? nil:problem ?? fallback))
        }
        let box=point(56,372), a=point(25,330), b=point(270,330)
        await test("Button","button",[.down(box),.up(box)])
        await test("Text selection","range",[.down(a),.drag(point(70,330)),.up(b)])
        await test("Typing","edit",[.edit(.all,extend:false),.text("Hello")])
        await test("Dragging","drag",[.down(point(48,44)),.drag(point(154,44)),.up(point(278,44))])
        for _ in 0..<40 where !flags.flag("ready") && token == generation {
            try? await Task.sleep(for:.milliseconds(50))
        }
        let start=SamplePDF.start,end=SamplePDF.end
        await test("PDF selection","pdf",[.down(point(start.x,start.y)),.drag(point(145,start.y)),.up(point(end.x,end.y))])
        let web=point(130,252)
        await test("Web input","web",[.down(web),.up(web),.text("Hello")])
        let editor=point(130,194)
        await test("Web editor","editor",[.down(editor),.up(editor),.text("Hello"),.text(" "),.text("world")])
        guard token == generation else { return }
        if !AXIsProcessTrusted() { status="Window control is off." }
        else if results.count != 7 { status="The sample closed before the checks finished." }
        else if results.allSatisfy(\.passed) { status="All sample controls worked." }
        else { status="Some controls didn’t respond. See details below." }
    }

    #if NATIVE_TEST
    func checkSampleLaunch() async -> Bool {
        defer { stop() }
        #if OFFSCREEN_TEST
        guard Bundle(url:directory)?.object(forInfoDictionaryKey:"TwinpointSampleOffscreen") as? Bool == true else { return false }
        do { try launch() } catch { return false }
        for _ in 0..<120 where !flags.flag("ready") { try? await Task.sleep(for:.milliseconds(50)) }
        guard let child=process,valid(child),child.processIdentifier != getpid(), flags.num("window")>0 else { return false }
        #else
        guard let target=await sample(),target.pid != getpid() else { return false }
        #endif
        for _ in 0..<80 where !flags.flag("ready") { try? await Task.sleep(for:.milliseconds(50)) }
        return flags.flag("ready") && ["button","range","edit","drag","pdf","web","editor"].allSatisfy{!flags.flag($0)}
    }
    #endif
}

struct ControlTestRow: View {
    @StateObject private var test=ControlTest()
    @ObservedObject var check:HostVerification

    var body:some View {
        if check.access?.accessibility == true {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Button(test.results.isEmpty ? "Test in a Sample Window" : "Test Again") { test.run() }
                        .disabled(test.running).controlSize(.regular)
                    if test.running { ProgressView().controlSize(.small) }
                }
                Text(test.status.isEmpty ? "Optional. Checks this copy of Twinpoint in a separate, temporary app." : test.status)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if !test.running {
                    if !test.results.isEmpty {
                        ScrollView {
                            VStack(alignment:.leading,spacing:6) {
                                ForEach(test.results) { result in
                                    HStack(alignment:.firstTextBaseline) {
                                        Image(systemName:result.passed ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
                                            .foregroundStyle(result.passed ? Color.green:Color.orange)
                                        Text(result.id).fontWeight(.medium)
                                        if let why=result.reason { Text(why).foregroundStyle(.secondary) }
                                    }.font(.callout).fixedSize(horizontal:false,vertical:true)
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.frame(height:174)
                    }
                }
            }.onDisappear { test.stop() }
        }
    }
}
