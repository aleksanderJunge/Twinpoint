import AppKit
import ScreenCaptureKit
import CoreImage
import CoreMedia
import ApplicationServices

struct WindowTarget {
    let pid: pid_t
    let id: CGWindowID
    let app: String
    let bundle: String
    var bounds: CGRect

    static func rect(_ info: [String: Any]) -> CGRect? {
        guard let dict = info[kCGWindowBounds as String] as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: dict as CFDictionary)
    }

    func geometry() -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let first = list.first, first[kCGWindowOwnerPID as String] as? Int32 == pid,
              first[kCGWindowNumber as String] as? UInt32 == id else { return nil }
        return Self.rect(first)
    }

    // Refuse to draw on top of an unrelated window or to send it an action.
    func unobstructed(overlay: Int) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in list {
            guard let wid = info[kCGWindowNumber as String] as? Int else { continue }
            if wid == overlay { continue }
            if wid == Int(id) { return info[kCGWindowOwnerPID as String] as? Int32 == pid && Self.rect(info) == bounds }
            guard let rect = Self.rect(info), rect.intersects(bounds.insetBy(dx: 2, dy: 2)),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            // Ignore the OS cursor, which is above the normal window hierarchy.
            if (info[kCGWindowLayer as String] as? Int ?? 0) >= CGWindowLevelForKey(.cursorWindow) { continue }
            return false
        }
        return false
    }

    var supportsPress: Bool {
        !["com.apple.systempreferences", "com.apple.loginwindow", "com.apple.Passwords",
          "com.apple.keychainaccess", "com.apple.SecurityAgent", "com.apple.CoreServicesUIAgent"]
            .contains(bundle)
    }

    // No CGEvent injection. Hit-test again on each press and check the actual
    // AX window, process, role, geometry, and current z-order before acting.
    func press(_ p: [Double], overlay: Int) -> String? {
        let blocked = "The host must bring the shared window to the front and leave it unobstructed."
        let unsupported = "Only standard buttons, checkboxes and radio buttons can be pressed here."
        guard supportsPress, AXIsProcessTrusted(), unobstructed(overlay: overlay) else { return blocked }
        let point = CGPoint(x: bounds.minX + p[0]*bounds.width, y: bounds.minY + p[1]*bounds.height)
        guard bounds.insetBy(dx: 4, dy: 4).contains(point), point.y >= bounds.minY + 35 else { return unsupported }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let element = hit else { return unsupported }
        func get(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
            var result: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, key as CFString, &result) == .success else { return nil }
            return result
        }
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
              let role = get(element, kAXRoleAttribute) as? String,
              [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole].contains(role),
              (get(element, kAXEnabledAttribute) as? Bool) == true,
              let w = get(element, kAXWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { return unsupported }
        let window = w as! AXUIElement
        guard AXUIElementGetPid(window, &owner) == .success, owner == pid,
              get(window, kAXRoleAttribute) as? String == kAXWindowRole,
              get(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              let pos = get(window, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
              let size = get(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return unsupported }
        var origin = CGPoint.zero, dimensions = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              abs(origin.x - bounds.origin.x) <= 1, abs(origin.y - bounds.origin.y) <= 1,
              abs(dimensions.width - bounds.width) <= 1, abs(dimensions.height - bounds.height) <= 1,
              unobstructed(overlay: overlay) else { return blocked }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success ? nil : unsupported
    }
}

final class Capture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput {
    private let picker = SCContentSharingPicker.shared
    private var picking = false
    var isPicking:Bool { picking }
    private var requested: pid_t?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "twinpoint.jpeg", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var timer: Timer?
    private var ticks = 0
    private var resizing = false
    private var desiredSize = CGSize.zero
    private let overlay = MarkerOverlay()
    private var outside = true
    private var prev = CGPoint(x: -1, y: -1)
    private(set) var target: WindowTarget?
    weak var host: HostRoom?
    var notify: (String) -> Void = { _ in }
    var setStatus: (String?) -> Void = { _ in }

    func pick(only pid: pid_t? = nil) {
        guard host != nil, !picking, stream == nil else { return }
        picking = true
        requested = pid
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "local.twinpoint.mac"]
        if let pid, let selected = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
            let others = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                .compactMap(\.bundleIdentifier).filter { $0 != selected }
            config.excludedBundleIDs = Array(Set(config.excludedBundleIDs + others))
        }
        config.allowsChangingSelectedContent = false
        picker.defaultConfiguration = config
        picker.maximumStreamCount = 1
        picker.add(self)
        picker.isActive = true
        picker.present(using: .window)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in if self?.picking == true { self?.stop() } }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.stop()
            self?.notify("Couldn’t open the window picker. " + error.localizedDescription)
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picking, self.host != nil, stream == nil else { return }
            self.picking = false
            let windows = filter.includedWindows
            guard filter.style == .window, windows.count == 1, let window = windows.first,
                  let app = window.owningApplication, app.processID != getpid(),
                  self.requested == nil || app.processID == self.requested,
                  window.frame.width > 20, window.frame.height > 20 else {
                self.stop()
                self.notify("Choose one window from the app you selected. No window was shared.")
                return
            }
            self.start(filter, target: WindowTarget(pid: app.processID, id: window.windowID,
                    app: app.applicationName.isEmpty ? "Shared window" : app.applicationName,
                    bundle: app.bundleIdentifier, bounds: window.frame))
        }
    }

    static func config(_ size: CGSize) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let scale = min(2, 1600 / max(1, size.width), 1100 / max(1, size.height))
        config.width = max(2, Int((size.width*scale/2).rounded())*2)
        config.height = max(2, Int((size.height*scale/2).rounded())*2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 12)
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

    private func start(_ filter: SCContentFilter, target: WindowTarget) {
        let config = Self.config(target.bounds.size)
        desiredSize = CGSize(width: config.width, height: config.height)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream
        self.target = target
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            host?.surface(target.app, aspect: target.bounds.width/target.bounds.height)
            setStatus(target.app)
            stream.startCapture { [weak self, weak stream] error in
                DispatchQueue.main.async {
                    guard let self, let stream, self.stream === stream else { return }
                    if let error { self.failure(error); return }
                    let timer = Timer(timeInterval: 1.0/24.0, repeats: true) { [weak self] _ in self?.track() }
                    RunLoop.main.add(timer, forMode: .common)
                    self.timer = timer
                }
            }
        } catch { failure(error) }
    }

    private func track() {
        guard let host, let stream, var w = target else { return }
        ticks += 1
        if ticks % 5 == 1, let rect = w.geometry(), rect.width > 20, rect.height > 20, !resizing {
            let resize = w.bounds.size != rect.size
            w.bounds = rect
            target = w
            if resize {
                resizing = true
                overlay.hide()
                let config = Self.config(rect.size)
                desiredSize = CGSize(width: config.width, height: config.height)
                host.surface(w.app, aspect: rect.width / rect.height)
                stream.updateConfiguration(config) { [weak self, weak stream] error in
                    DispatchQueue.main.async {
                        guard let self, let stream, self.stream === stream else { return }
                        self.resizing = false
                        if let error { self.failure(error) }
                    }
                }
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == w.pid
        if !front || resizing || host.members.count == 1 {
            overlay.hide()
        } else if ticks % 3 == 1 || !overlay.visible {
            if w.unobstructed(overlay: overlay.number) { overlay.present(w.bounds) }
            else { overlay.hide() }
        }
        if overlay.visible, let screen = NSScreen.screens.first {
            let m = NSEvent.mouseLocation
            let point = CGPoint(x: m.x, y: screen.frame.maxY - m.y)
            if w.bounds.contains(point) {
                if point != prev || outside {
                    prev = point
                    outside = false
                    host.local(["t": "cursor", "epoch": host.board.epoch,
                                "x": (point.x - w.bounds.minX)/w.bounds.width,
                                "y": (point.y - w.bounds.minY)/w.bounds.height])
                }
                return
            }
        }
        if !outside {
            host.local(["t": "gone", "epoch": host.board.epoch])
            outside = true
        }
    }

    func draw(_ m: Message) {
        if let host { overlay.update(m, host: host) }
    }

    func press(_ p: [Double]) -> String? {
        guard let target, !resizing, overlay.visible else { return "Bring the shared window to the front on the host Mac." }
        return target.press(p, overlay: overlay.number)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = info[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let jpeg = context.jpegRepresentation(of: image, colorSpace: colorSpace,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.73]) else { return }
        let size = image.extent.size
        DispatchQueue.main.async { [weak self, weak stream] in
            guard let self, let stream, self.stream === stream, self.desiredSize == size else { return }
            self.host?.frame(jpeg)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in if self?.stream === stream { self?.failure(error) } }
    }

    func streamDidBecomeInactive(_ stream: SCStream) {
        DispatchQueue.main.async { [weak self] in if self?.stream === stream { self?.stop() } }
    }

    private func failure(_ error: Error) {
        stop()
        notify("Window sharing ended. " + error.localizedDescription)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        let old = stream
        stream = nil
        picking = false
        resizing = false
        target = nil
        requested = nil
        outside = true
        picker.remove(self)
        picker.isActive = false
        overlay.clear()
        setStatus(nil)
        if host?.board.sharing == true { host?.surface("") }
        old?.stopCapture(completionHandler: { _ in })
    }
}

#if CAPTURE_TEST
// Test-only entry point for a window created by the fixture process itself.
// The distributed application has no entry point that can skip the picker.
extension Capture {
    func testOwnWindow(_ window: SCWindow) -> Bool {
        guard window.owningApplication?.processID == getpid(), host?.ip == "127.0.0.1" else {return false}
        let filter = SCContentFilter(desktopIndependentWindow:window)
        guard filter.style == .window, filter.includedWindows.count == 1,
              filter.includedWindows.first?.windowID == window.windowID else {return false}
        start(filter, target:WindowTarget(pid:getpid(), id:window.windowID,
            app:"Color test",bundle:"local.twinpoint.colortest",bounds:window.frame))
        return true
    }
}
#endif
