import AppKit

// Exercise the conversion in the process that actually owns the NSWindow.
// Only serialised events travel through the pipe. Nothing is posted to macOS.
private let panelFrame = CGRect(x:213,y:132,width:307,height:170)
private let samples: [(NSEvent.EventType,CGPoint)] = [
    (.leftMouseDown,CGPoint(x:64,y:57)),
    (.leftMouseDragged,CGPoint(x:102,y:81)),
    (.leftMouseUp,CGPoint(x:112,y:77)),
    (.scrollWheel,CGPoint(x:183,y:66)),
    (.leftMouseDown,CGPoint(x:93.375,y:72.125)),
    (.leftMouseUp,CGPoint(x:93.375,y:72.125)),
    (.leftMouseDown,CGPoint(x:201.1234567,y:81.2345678)),
    (.leftMouseUp,CGPoint(x:201.1234567,y:81.2345678))
]

@MainActor func startAddressReceiverIfNeeded() {
    guard CommandLine.arguments.contains("--window-fixture") else { return }
    alarm(12)
    guard let top = NSScreen.screens.first?.frame.maxY else { exit(1) }
    let panel = NSPanel(contentRect:panelFrame,styleMask:[.borderless,.nonactivatingPanel],
                        backing:.buffered,defer:false)
    panel.alphaValue = 0
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    #if !OFFSCREEN_TEST
    panel.orderBack(nil)
    #endif
    print(panel.windowNumber)
    fflush(stdout)
    for (type,local) in samples {
        guard let line = readLine(), let bytes = Data(base64Encoded:line),
              let raw = CGEvent(withDataAllocator:nil,data:bytes as CFData),
              let event = NSEvent(cgEvent:raw) else { exit(2) }
        let screen = panel.convertPoint(toScreen:local)
        let quartz = CGPoint(x:screen.x,y:top-screen.y)
        let valid = type == .scrollWheel ? event.scrollingDeltaY < 0 && event.scrollingDeltaX == 0 :
                  event.clickCount == 1 && event.eventNumber == 45
        guard valid, event.type == type, event.windowNumber == panel.windowNumber,
              hypot(event.locationInWindow.x-local.x,event.locationInWindow.y-local.y)<0.001,
              hypot(raw.location.x-quartz.x,raw.location.y-quartz.y)<0.001 else {
            fputs("Window fixture \(type) got window \(event.windowNumber), local \(event.locationInWindow), global \(raw.location)\n",stderr)
            exit(3)
        }
    }
    panel.orderOut(nil)
    exit(0)
}

@MainActor func addressingChecks() {
    require(MacWindow.mayUsePointer(after:.actionUnsupported) &&
            !MacWindow.mayUsePointer(after:.success) && !MacWindow.mayUsePointer(after:.cannotComplete) &&
            !MacWindow.mayUsePointer(after:.apiDisabled) && !MacWindow.mayUsePointer(after:.failure),
            "Never replay successful, uncertain or denied button presses")
    let child = Process(), input = Pipe(), output = Pipe()
    child.executableURL = Bundle.main.executableURL
    child.arguments = ["--window-fixture"]
    child.standardInput = input
    child.standardOutput = output
    do {
        try child.run()
        DispatchQueue.global().asyncAfter(deadline:.now()+15) {
            if child.isRunning { child.terminate() }
        }
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            if child.isRunning { child.terminate() }
        }
        let header = String(decoding:output.fileHandleForReading.availableData,as:UTF8.self)
        guard let id = CGWindowID(header.trimmingCharacters(in:.whitespacesAndNewlines)), id > 0,
              let top = NSScreen.screens.first?.frame.maxY else { throw CocoaError(.fileReadCorruptFile) }
        let bounds = CGRect(x:panelFrame.minX,y:top-panelFrame.maxY,width:panelFrame.width,height:panelFrame.height)
        let target = WindowTarget(pid:child.processIdentifier,id:id,app:"Fixture",
                                  bundle:Bundle.main.bundleIdentifier ?? "",bounds:bounds)
        var payload = Data()
        for (type,local) in samples {
            let point = CGPoint(x:bounds.minX+local.x,y:bounds.maxY-local.y)
            let event = type == .scrollWheel
                ? WindowPointer.wheel(at:point,target:target,amount:1)
                : WindowPointer.mouse(type,at:point,target:target,number:45,clicks:1)
            guard let bytes = event?.data else { throw CocoaError(.coderInvalidValue) }
            payload.append((bytes as Data).base64EncodedData())
            payload.append(10)
        }
        try input.fileHandleForWriting.write(contentsOf:payload)
        try input.fileHandleForWriting.close()
        child.waitUntilExit()
        require(child.terminationStatus == 0,"A second process decodes the selected window and local and global coordinates for clicks, drags and scrolling")
    } catch {
        require(false,"Window addressing fixture failed (\(error))")
    }
}
