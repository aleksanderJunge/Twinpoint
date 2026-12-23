import AppKit
import ApplicationServices
import CoreImage
import CoreMedia
import ScreenCaptureKit

enum CaptureSize {
    // WindowServer may settle a title bar a few pixels after the picker
    // (898 vs 894 on a 2x example). The content is scaled into the same
    // normalized window coordinates. Never accept a different-sized scene.
    static func fits(_ frame: CGSize, requested: CGSize) -> Bool {
        (2...1920).contains(frame.width) && (2...1280).contains(frame.height) &&
        abs(frame.width-requested.width) <= min(6,requested.width*0.01) &&
        abs(frame.height-requested.height) <= min(6,requested.height*0.01)
    }
}

// A picker selection always corresponds to one independent capture. The
// picker is process-wide, so only this owner observes and deactivates it.
final class WindowSharing: NSObject, SCContentSharingPickerObserver {
    private let picker = SCContentSharingPicker.shared
    private let hub: WindowHub
    private weak var room: WindowRoom?
    private var sources = [Int:CapturedWindow]()
    private(set) var examples = [Int:ExampleDocument]()
    private var buildingExamples = false
    private var timer: Timer?
    private var observing = false
    private(set) var picking = false
    private var recent = [Occluder]()
    private var lastCheck = 0.0
    private var lastCursor = 0.0
    private var lastPoint: CGPoint?
    private var lastID: Int?
    var notify: (String) -> Void = { _ in }
    var finishedPicking: (Bool) -> Void = { _ in }
    var paused = false {
        didSet { if paused { hub.cancelInputs() } }
    }

    init(hub: WindowHub, room: WindowRoom) {
        self.hub = hub
        self.room = room
        super.init()
        hub.onBandInterest = { [weak self] id,enabled in self?.sources[id]?.setBands(enabled) }
        hub.onPoint = { [weak self] s, member, p in self?.sources[s]?.marker.point(member,p) }
        hub.onClick = { [weak self] s, member, p in self?.sources[s]?.marker.click(member,p) }
        hub.onClearPointer = { [weak self] s, who in self?.sources[s]?.marker.remove(who) }
        hub.onReset = { [weak self] s, who in
            self?.sources[s]?.interaction.reset(who)
            self?.examples[s]?.reset(who)
        }
        hub.onInput = { [weak self] s, who, input in
            guard let self, let source = self.sources[s] else { return InputResult("Sharing has ended.") }
            guard !self.paused, !self.picking else {
                source.interaction.reset(who)
                return InputResult(self.picking ? "Wait for the owner to finish choosing a window." : "Input is paused while the owner reviews access.")
            }
            if let sample = self.examples[s] {
                return InputResult(sample.controller.apply(input,by:who,to:sample))
            }
            switch self.resolve(source) {
            case .failure(let reason):
                source.interaction.reset(who)
                return InputResult(reason.message,issue:reason == .accessibility ? .permission:.window)
            case .success(let window):
                let problem=source.interaction.apply(input,by:who,to:window)
                return InputResult(problem,receipt:window.takeReceipt(),effect:window.effect)
            }
        }
        hub.onCopy = { [weak self] s, who in
            if let sample = self?.examples[s] { return sample.selection(who) }
            guard let self, !self.paused, !self.picking, let source = self.sources[s],
                  case .success(let surface) = self.resolve(source) else { return nil }
            guard let field=source.interaction.selectedField(for:who) else {
                return source.interaction.selectedDocumentText(for:who)
            }
            return surface.selection(field,caret:source.interaction.caret(for:who))
        }
    }

    private var markers: Set<Int> { Set(sources.values.map { $0.marker.number }.filter { $0 > 0 }) }

    private func resolve(_ source: CapturedWindow) -> Result<MacWindow,WindowControlFailure> {
        guard !source.resizing else { return .failure(.moved) }
        return MacWindow.resolve(target:source.target,overlay:source.marker.number,markers:markers)
    }

    func prepareControls() {
        guard !paused, let room, room.running,
              room.members.keys.contains(where: { hub.controls($0) }) else { return }
        for source in sources.values where !source.target.setup.attempted {
            MacWindow.prepare(source.target)
        }
    }

    func choose() {
        guard room?.running == true, !picking, !buildingExamples, examples.isEmpty else { return }
        guard sources.count < Surface.limit else { notify("Stop sharing a window before adding another."); return }
        var options = SCContentSharingPickerConfiguration()
        options.allowedPickerModes = [.singleWindow]
        options.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "local.twinpoint.windows"] + DockCopy.bundleIDs + [ControlTest.bundleID]
        options.excludedWindowIDs = sources.values.map { Int($0.target.id) }
        options.allowsChangingSelectedContent = false
        picker.defaultConfiguration = options
        picker.maximumStreamCount = Surface.limit
        if !observing { picker.add(self); observing = true }
        picking = true
        hub.cancelInputs()
        picker.isActive = true
        picker.present(using:.window)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picking, stream == nil else { return }
            self.finish(false)
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picking else { return }
            self.finish(false)
            self.notify("The macOS picker could not open. " + error.localizedDescription)
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let stream {
                // Never silently retarget an existing guest window.
                if let id = self.sources.first(where: { $0.value.owns(stream) })?.key { self.stop(id) }
                return
            }
            guard self.picking, self.room?.running == true else { return }
            guard filter.style == .window, filter.includedWindows.count == 1,
                  let window = filter.includedWindows.first,
                  let app = window.owningApplication, app.processID != getpid(), window.windowLayer == 0,
                  !DockCopy.bundleIDs.contains(app.bundleIdentifier), app.bundleIdentifier != ControlTest.bundleID,
                  !self.sources.values.contains(where: { $0.target.id == window.windowID }) else {
                self.finish(false)
                self.notify("Choose a different, ordinary application window.")
                return
            }
            let launched = self.open(filter,window,app)
            self.finish(launched)
        }
    }

    private func finish(_ ok: Bool) {
        picking = false
        deactivateIfIdle()
        finishedPicking(ok)
    }

    private func deactivateIfIdle() {
        guard !picking, sources.isEmpty else { return }
        if observing {
            picker.remove(self)
            picker.isActive = false
            observing = false
        }
        timer?.invalidate()
        timer = nil
        recent = []
        lastID = nil
        lastPoint = nil
    }

    // Only the private one-Mac session may open the two built-in examples.
    // Capture and compare the exact two windows this call just created.
    @MainActor func openExamples() async {
        guard room?.demo == true, room?.running == true, sources.isEmpty, !picking,
              !buildingExamples, let screen = NSScreen.main?.visibleFrame else { return }
        buildingExamples = true
        defer { buildingExamples = false }
        let documents = [ExampleDocument(0),ExampleDocument(1)]
        for (i,doc) in documents.enumerated() {
            let shift = CGFloat(i)*42
            doc.window.setFrameTopLeftPoint(CGPoint(x:screen.minX+16+shift,y:screen.maxY-24-shift))
            doc.window.orderFront(nil)
            doc.window.displayIfNeeded()
        }
        do {
            // The first enumeration on a cold launch can predate the
            // WindowServer commit. Do not start either stream until both
            // exact, still-visible windows have appeared in one snapshot.
            let ids = documents.compactMap { CGWindowID(exactly:$0.window.windowNumber) }
            guard ids.count == documents.count else { throw CocoaError(.featureUnsupported) }
            var matches = [SCWindow]()
            for _ in 0..<24 {
                guard room?.running == true, room?.demo == true,
                      documents.allSatisfy({ $0.window.isVisible }) else { break }
                if let own = try? await SCShareableContent.currentProcess {
                    matches = ids.compactMap { id in
                        own.windows.first { $0.windowID == id && $0.owningApplication?.processID == getpid() &&
                            $0.frame.width > 32 && $0.frame.height > 32 }
                    }
                    if matches.count == documents.count { break }
                }
                try await Task.sleep(nanoseconds:80_000_000)
            }
            guard matches.count == documents.count else { throw CocoaError(.featureUnsupported) }
            for (doc,window) in zip(documents,matches) {
                guard let room, room.running, room.demo, doc.window.isVisible,
                      Int(window.windowID) == doc.window.windowNumber,
                      let app = window.owningApplication, app.processID == getpid(),
                      open(SCContentFilter(desktopIndependentWindow:window),window,app,sample:doc)
                    else { throw CocoaError(.featureUnsupported) }
            }
            if let id = room?.members.keys.first(where: { $0 > 0 }) { hub.setAccess(id,allowed:true) }
        } catch {
            for doc in documents { doc.window.close() }
            stopAll()
            if room?.running == true { notify("The example windows could not start. Try again or choose another window.") }
        }
    }

    private func open(_ filter: SCContentFilter, _ window: SCWindow, _ app: SCRunningApplication,
                      sample: ExampleDocument? = nil) -> Bool {
        let name = clean(app.applicationName,limit:40)
        var target = WindowTarget(pid:app.processID, id:window.windowID, app:name,
                                  bundle:app.bundleIdentifier,bounds:window.frame)
        if let bounds = target.geometry() { target.bounds = bounds }
        let label = clean(window.title ?? "",limit:54)
        let base = name.isEmpty ? "Shared window" : name
        var title = sample?.label ?? (label.isEmpty || label == base ? base : "\(label) — \(base)")
        let existing = Set(hub.surfaces.values.map(\.title))
        let original = title
        var number = 2
        while existing.contains(title) { title = "\(original) (\(number))"; number += 1 }
        var supported = target.supportsInteraction || sample != nil
        #if NATIVE_TEST
        if target.pid == getpid() { supported = true }
        #endif
        let icon = NSRunningApplication(processIdentifier:app.processID).flatMap { DockArtwork.encode($0.icon) }
        let hint = ControlHint.classify(target.bundle,interactive:supported,electron:target.electron)
        guard let id = hub.register(title:title,size:target.bounds.size,interactive:supported,icon:icon,hint:hint) else {
            notify("The selected window is too small or unavailable.")
            return false
        }
        let source = CapturedWindow(target)
        sources[id] = source
        examples[id] = sample
        source.onImage = { [weak self] data,band in self?.hub.picture(id,jpeg:data,band:band) }
        source.onResize = { [weak self] size in self?.hub.resize(id,to:size) }
        source.onEnd = { [weak self] error in
            guard let self, self.sources[id] != nil else { return }
            self.stop(id)
            if let error { self.notify("Stopped sharing \(title). " + error.localizedDescription) }
        }
        source.start(filter)
        guard sources[id] != nil else { return false }
        prepareControls()
        if timer == nil {
            let timer = Timer(timeInterval:1.0/30, repeats:true) { [weak self] _ in self?.track() }
            RunLoop.main.add(timer,forMode:.common)
            self.timer = timer
        }
        return true
    }

    func stop(_ id: Int) {
        guard let source = sources.removeValue(forKey:id) else { return }
        source.stop()
        if let example = examples.removeValue(forKey:id) {
            if example.window.isVisible || example.window.isMiniaturized { example.window.close() }
            if examples.isEmpty { hub.revokeAll() }
        }
        hub.retire(id)
        if sources.isEmpty && room is ReturnRoom { hub.revokeAll() }
        if lastID == id { lastID = nil; lastPoint = nil }
        deactivateIfIdle()
    }

    func stopAll() {
        picking = false
        for id in Array(sources.keys) { stop(id) }
        deactivateIfIdle()
    }

    private struct Occluder {
        let id: Int
        let pid: Int32
        let rect: CGRect
    }

    // The WindowServer list supplies clipping rectangles only. No other
    // window's name, identifier, position or image is sent to a guest.
    private func occlusion() -> [Occluder] {
        let ignore = markers
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID)
        return (windows as? [[String:Any]] ?? []).compactMap { row in
            guard let id = row[kCGWindowNumber as String] as? Int,
                  let pid = row[kCGWindowOwnerPID as String] as? Int32,
                  let rect = WindowTarget.rect(row), !rect.isEmpty,
                  !(pid == getpid() && ignore.contains(id)),
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  (row[kCGWindowLayer as String] as? Int ?? 0) < CGWindowLevelForKey(.cursorWindow)
            else { return nil }
            return Occluder(id:id,pid:pid,rect:rect)
        }
    }

    private func track() {
        let now = ProcessInfo.processInfo.systemUptime
        let connected = (room?.members.count ?? 0) > 1
        if now-lastCheck >= 0.08 {
            recent = connected ? occlusion() : []
            lastCheck = now
            for (id,source) in sources {
                guard source.track() else { stop(id); continue }
                let target = source.target
                let area = target.bounds
                let marker = source.marker
                guard marker.hasPointers, !source.resizing, connected,
                      let index = recent.firstIndex(where: {
                          $0.id == Int(target.id) && $0.pid == target.pid && $0.rect == area
                      }) else { marker.hide(); continue }
                let tips = marker.visibleTips(in:target)
                guard !tips.isEmpty else { marker.hide(); continue }
                let blockers = recent[..<index].compactMap { row -> CGRect? in
                    // An outline can cover the whole frame in the rectangle
                    // list even where AppKit routes clicks to the original.
                    guard row.rect.intersects(area), !tips.contains(where: { row.rect.contains($0) }) else { return nil }
                    return row.rect.intersection(area).offsetBy(dx:-area.minX,dy:-area.minY)
                }
                marker.clip(blockers)
                marker.present(area)
            }
        }
        guard connected, let main = NSScreen.screens.first else { return }
        let mouse = NSEvent.mouseLocation
        let p = CGPoint(x:mouse.x,y:main.frame.maxY-mouse.y)
        let hit = NSWindow.windowNumber(at:mouse, belowWindowWithWindowNumber:0)
        if let row = recent.first(where: { $0.id == hit && $0.rect.contains(p) }),
           let (id,source) = sources.first(where: {
               $0.value.target.pid == row.pid && Int($0.value.target.id) == row.id
           }), !source.resizing, row.rect == source.target.bounds, !picking, !paused,
           row.rect == source.target.geometry() {
            let local = CGPoint(x:(p.x-row.rect.minX)/row.rect.width,y:(p.y-row.rect.minY)/row.rect.height)
            if id != lastID || local != lastPoint || now-lastCursor >= 2 {
                hub.hostCursor(in:id,at:local)
                lastPoint = local; lastID = id; lastCursor = now
            }
        } else if lastID != nil {
            lastID = nil; lastPoint = nil
            hub.hostCursor(in:nil,at:nil)
        }
    }

    #if NATIVE_TEST
    // Own-process fixture only. Missing from the release application.
    func captureForTest(_ w: SCWindow) -> Int? {
        guard let owner = w.owningApplication, owner.processID == getpid(), room?.ip == "127.0.0.1",
              !sources.values.contains(where: { $0.target.id == w.windowID }),
              open(SCContentFilter(desktopIndependentWindow:w),w,owner) else { return nil }
        return sources.first(where: { $0.value.target.id == w.windowID })?.key
    }
    func hasMarker(_ s: Int) -> Bool { sources[s]?.marker.hasPointers == true }
    var captureStatus: [Int:String] { sources.mapValues { $0.testStatus } }
    #endif
}

private final class CapturedWindow: NSObject, SCStreamOutput, SCStreamDelegate {
    private(set) var target: WindowTarget
    private(set) var resizing = false
    private var stream: SCStream?
    private var started = false
    private var size = CGSize.zero
    private var missing = 0
    private let queue = DispatchQueue(label:"twinpoint.window.encode", qos:.userInitiated)
    // The capture queue may outrun AppKit. Keep the last image even when
    // the application goes completely still after a single edit.
    private let lock = NSLock()
    private struct Encoded {
        let size:CGSize
        let jpeg:Data
        let serial:UInt64
        let band:PictureBand?
    }
    private var ready:Encoded?
    private let rows=ChangedRows()
    private var bandsEnabled=false
    func setBands(_ enabled:Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.bandsEnabled=enabled
            if !enabled { self.rows.reset() }
        }
    }
    private var serial:UInt64=0       // encoder queue only
    private var deliveredSerial:UInt64? // main queue only
    #if NATIVE_TEST
    var delivered = 0
    var received = 0
    var lastSize = CGSize.zero
    var testStatus: String {
        "\(received) received, \(delivered) delivered, last \(lastSize), expecting \(size), resizing \(resizing)"
    }
    #endif
    private static let context = CIContext(options:[.cacheIntermediates:false])
    private static let colors = CGColorSpace(name:CGColorSpace.sRGB)!
    let interaction = WindowInteraction<MacWindow>()
    let marker = MarkerOverlay()
    var onImage: (Data,PictureBand?) -> Void = { _,_ in }
    var onResize: (CGSize) -> Void = { _ in }
    var onEnd: (Error?) -> Void = { _ in }

    init(_ target: WindowTarget) { self.target = target }
    func owns(_ other: SCStream) -> Bool { stream === other }

    private func configuration() -> SCStreamConfiguration {
        let source = target.bounds.size
        let scale = min(2,1920/source.width,1280/source.height)
        let config = SCStreamConfiguration()
        config.width = max(2,Int((source.width*scale/2).rounded())*2)
        config.height = max(2,Int((source.height*scale/2).rounded())*2)
        size = CGSize(width:config.width,height:config.height)
        config.minimumFrameInterval = CMTime(value:1,timescale:24)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        config.captureMicrophone = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.includeChildWindows = false
        config.scalesToFit = true
        config.preservesAspectRatio = false
        config.shouldBeOpaque = true
        return config
    }

    func start(_ filter: SCContentFilter) {
        let output = SCStream(filter:filter, configuration:configuration(), delegate:self)
        stream = output
        do {
            try output.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
            output.startCapture { [weak self,weak output] error in
                DispatchQueue.main.async {
                    guard let self, let output, self.stream === output else { return }
                    if let error { self.onEnd(error) }
                    else { self.started = true }
                }
            }
        } catch { onEnd(error) }
    }

    func track() -> Bool {
        guard let stream else { return false }
        // updateConfiguration before startCapture completes can silently
        // leave the stream on its first configuration.
        guard started else { return true }
        guard let bounds = target.geometry(), (32...32768).contains(bounds.width),
              (32...32768).contains(bounds.height) else {
            missing += 1
            marker.hide()
            return missing < 6
        }
        missing = 0
        guard !resizing, bounds != target.bounds else { return true }
        let changed = target.bounds.size != bounds.size
        target.bounds = bounds
        interaction.clear()
        if changed {
            marker.clear()
            deliveredSerial=nil
            resizing = true
            onResize(bounds.size)
            stream.updateConfiguration(configuration()) { [weak self,weak stream] error in
                DispatchQueue.main.async {
                    guard let self, let stream, self.stream === stream else { return }
                    self.resizing = false
                    if let error { self.onEnd(error) }
                }
            }
        }
        return true
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer else { return }
        serial &+= 1
        let changed=bandsEnabled ? rows.compare(buffer) : nil
        let image = CIImage(cvPixelBuffer:buffer)
        let size = image.extent.size
        let key = CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        var jpeg = Self.context.jpegRepresentation(of:image,colorSpace:Self.colors,options:[key:0.8])
        if (jpeg?.count ?? 0) > ImagePacket.maxBytes {
            jpeg = Self.context.jpegRepresentation(of:image,colorSpace:Self.colors,options:[key:0.5])
        }
        guard let jpeg, (4...ImagePacket.maxBytes).contains(jpeg.count) else { return }
        let patch = jpeg.count>8192 ? changed.flatMap {
            ChangedRows.encode($0,in:image,context:Self.context,colors:Self.colors)
        } : nil
        lock.lock()
        let scheduled = ready != nil
        ready = Encoded(size:size,jpeg:jpeg,serial:serial,band:patch)
        lock.unlock()
        if scheduled { return }
        DispatchQueue.main.async { [weak self,weak stream] in
            guard let self, let stream, self.stream === stream else { return }
            self.lock.lock()
            let packet = self.ready
            self.ready = nil
            self.lock.unlock()
            #if NATIVE_TEST
            self.received += 1
            self.lastSize = packet?.size ?? .zero
            if let packet, CaptureSize.fits(packet.size,requested:self.size) { self.delivered += 1 }
            #endif
            guard let packet, CaptureSize.fits(packet.size,requested:self.size) else { return }
            // If AppKit skipped a frame, the previous raw image isn't the
            // last published one. Fall back to the complete new picture.
            let adjacent=self.deliveredSerial == (packet.serial &- 1)
            self.deliveredSerial=packet.serial
            self.onImage(packet.jpeg,adjacent ? packet.band : nil)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in if self?.stream === stream { self?.onEnd(error) } }
    }

    func streamDidBecomeInactive(_ stream: SCStream) {
        DispatchQueue.main.async { [weak self] in if self?.stream === stream { self?.onEnd(nil) } }
    }

    func stop() {
        let old = stream
        stream = nil
        marker.clear()
        interaction.clear()
        old?.stopCapture(completionHandler:{ _ in })
    }
}
