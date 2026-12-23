import AppKit
import ApplicationServices
import CryptoKit

enum ControlPermission {
    // The control pane was renamed on macOS 27.0–27.2.
    static var pane: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion == 27 && version.minorVersion < 3 { return "Device Control and Data Access" }
        return "Accessibility"
    }

    static func pointerAllowed(trusted:Bool, preflight:() -> Bool = CGPreflightPostEventAccess) -> Bool {
        // A negative PostEvent answer can persist for the lifetime of a
        // process. Do not seed that check while AX access is still pending.
        trusted && preflight()
    }
}

// These strings can be shown to the guest. Never include window titles,
// other running apps, process IDs or the contents of an Accessibility node.
enum WindowControlFailure: Error, Equatable {
    case accessibility, restricted, hidden, moved, ambiguous, sheet, unsupported, unavailable, locked

    var message: String {
        switch self {
        case .accessibility: return "Ask the window owner to enable Twinpoint in Privacy & Security → \(ControlPermission.pane)."
        case .restricted: return "This app is view only. Try sharing a Window Lab document instead."
        case .hidden: return "Ask the owner to unminimise the shared window and bring it into view."
        case .locked: return "Window control is paused while the owner’s Mac is locked."
        case .moved: return "The window moved or resized. Wait for the picture to settle and click again."
        case .ambiguous: return "Two windows may overlap exactly. Ask the owner to move one of them, then try again."
        case .sheet: return "Ask the owner to dismiss the open sheet or dialog before trying again."
        case .unsupported: return "This window does not expose standard Mac controls. Try a Window Lab document."
        case .unavailable: return "Twinpoint couldn’t verify this window. Ask the owner to bring it forward or share it again."
        }
    }
}

// A process-directed CG mouse event with only the 'window under mouse'
// fields has NSEvent.windowNumber == 0. AppKit must supply the destination
// window number, and both Quartz screen and window coordinates must survive
// transport. This adapter does not post anything or grant input access.
enum WindowPointer {
    // This coordinate setter is exported by CoreGraphics but isn't public
    // SDK API. Resolve it optionally. If unavailable, fail closed rather
    // than send a click to an unspecified window or the desktop.
    private typealias SetLocal = @convention(c) (CGEvent, CGPoint) -> Void
    private static let setLocal: SetLocal? = {
        guard let library = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",RTLD_LAZY | RTLD_LOCAL),
              let setter = dlsym(library,"CGEventSetWindowLocation") else { return nil }
        return unsafeBitCast(setter,to:SetLocal.self)
    }()
    static var supported: Bool { setLocal != nil }

    static func mouse(_ type:NSEvent.EventType, at point:CGPoint, target:WindowTarget,
                      number:Int, clicks:Int) -> CGEvent? {
        guard type == .leftMouseDown || type == .leftMouseUp || type == .leftMouseDragged ||
                type == .mouseMoved, (1...2).contains(clicks),
              (1...32767).contains(number), target.id > 0, target.bounds.contains(point),
              let setLocal else { return nil }
        let local = CGPoint(x:point.x-target.bounds.minX,y:point.y-target.bounds.minY)
        let base = CGPoint(x:local.x,y:target.bounds.height-local.y)
        guard let native = NSEvent.mouseEvent(with:type,location:base,modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:Int(target.id),
            context:nil,eventNumber:number,clickCount:type == .mouseMoved ? 0 : clicks,
            pressure:type == .leftMouseUp || type == .mouseMoved ? 0 : 1),
              let event = native.cgEvent else { return nil }
        event.flags = []
        event.location = point
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer,value:Int64(target.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,value:Int64(target.id))
        // Setting the screen location clears the window location. Do this last.
        setLocal(event,local)
        guard event.location == point, NSEvent(cgEvent:event)?.windowNumber == Int(target.id) else { return nil }
        return event
    }

    static func wheel(at point:CGPoint, target:WindowTarget, amount:Int) -> CGEvent? {
        guard amount == -1 || amount == 1, let setLocal,
              let event = mouse(.mouseMoved,at:point,target:target,number:1,clicks:1),
              let scroll = CGEvent(scrollWheelEvent2Source:CGEventSource(stateID:.privateState),
                  units:.pixel,wheelCount:1,wheel1:Int32(-amount*55),wheel2:0,wheel3:0) else { return nil }
        event.type = .scrollWheel
        // Preserve the AppKit address while copying the scroll-specific
        // payload, including zeroes for the axes that are not requested.
        for field: CGEventField in [.scrollWheelEventIsContinuous, .scrollWheelEventScrollPhase,
                .scrollWheelEventMomentumPhase, .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                .scrollWheelEventDeltaAxis3, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
                .scrollWheelEventPointDeltaAxis3] {
            event.setIntegerValueField(field,value:scroll.getIntegerValueField(field))
        }
        for field: CGEventField in [.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
                                    .scrollWheelEventFixedPtDeltaAxis3] {
            event.setDoubleValueField(field,value:scroll.getDoubleValueField(field))
        }
        setLocal(event,CGPoint(x:point.x-target.bounds.minX,y:point.y-target.bounds.minY))
        guard event.location == point, let decoded = NSEvent(cgEvent:event),
              decoded.type == .scrollWheel, decoded.windowNumber == Int(target.id) else { return nil }
        return event
    }
}

struct WindowTarget {
    let pid: pid_t
    let id: CGWindowID
    let app: String
    let bundle: String
    var bounds: CGRect
    // Electron can be busy constructing a renderer during the first
    // opt-in. A later action can re-check that same app once, only after
    // a transient error. Never retry guest clicks or text mutations.
    final class AccessibilitySetup {
        private(set) var attempted = false
        private var retryAt:TimeInterval?
        var electron:Bool?
        func enable(now:TimeInterval=ProcessInfo.processInfo.systemUptime, _ optIn:()->AXError) {
            if attempted {
                guard let retryAt,now>=retryAt else { return }
                self.retryAt=nil
                _=optIn()
                return
            }
            attempted=true
            if optIn() == .cannotComplete && electron==true { retryAt=now+0.75 }
        }
    }
    let setup = AccessibilitySetup()

    #if NATIVE_TEST
    // macOS permits an app to access its own controls. Only the bundled
    // fixture window can take this path. Cross-process tests and all
    // production builds still require the ordinary macOS permission.
    var ownTypingFixture:Bool {
        pid == getpid() && bundle == Bundle.main.bundleIdentifier &&
        NSApp.window(withWindowNumber:Int(id))?.identifier?.rawValue == "Twinpoint.TypingLab"
    }
    #endif

    static func rect(_ info: [String: Any]) -> CGRect? {
        guard let dict = info[kCGWindowBounds as String] as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: dict as CFDictionary)
    }

    func geometry() -> CGRect? {
        #if OFFSCREEN_TEST
        // Unordered NSWindows have no WindowServer record.
        if ownTypingFixture, let w=NSApp.window(withWindowNumber:Int(id)), !w.isVisible,
           let top=NSScreen.screens.first?.frame.maxY {
            return CGRect(x:w.frame.minX,y:top-w.frame.maxY,width:w.frame.width,height:w.frame.height)
        }
        #endif
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let first = list.first, first[kCGWindowOwnerPID as String] as? Int32 == pid,
              first[kCGWindowNumber as String] as? UInt32 == id else { return nil }
        return Self.rect(first)
    }

    var electron:Bool {
        if let known=setup.electron { return known }
        let found=NSRunningApplication(processIdentifier:pid)?.bundleURL.map {
            FileManager.default.fileExists(atPath:$0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
        } ?? false
        setup.electron=found
        return found
    }
    // Refuse to draw on top of an unrelated window or to send it an action.
    func unobstructed(overlay: Int, ignoring markers: Set<Int> = []) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in list {
            guard let wid = info[kCGWindowNumber as String] as? Int else { continue }
            if wid == overlay || (markers.contains(wid) && info[kCGWindowOwnerPID as String] as? Int32 == getpid()) { continue }
            if wid == Int(id) { return info[kCGWindowOwnerPID as String] as? Int32 == pid && Self.rect(info) == bounds }
            guard let rect = Self.rect(info), rect.intersects(bounds.insetBy(dx: 2, dy: 2)),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            // Ignore the OS cursor, which is above the normal window hierarchy.
            if (info[kCGWindowLayer as String] as? Int ?? 0) >= CGWindowLevelForKey(.cursorWindow) { continue }
            return false
        }
        return false
    }


}

private enum AX {
    static func get(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e,key as CFString,&result) == .success else{return nil}
        return result
    }
    static func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        guard let result=get(e,key), CFGetTypeID(result)==AXUIElementGetTypeID() else{return nil}
        return (result as! AXUIElement)
    }
    // Batch attributes belonging to one node in one IPC call. Results
    // live only during this traversal, never across actions or permission
    // checks. Optional attributes may be absent. Transport errors fail shut.
    private static func read(_ e:AXUIElement,_ keys:[String]) -> [AnyObject]? {
        var array:CFArray?
        let status=AXUIElementCopyMultipleAttributeValues(e,keys as CFArray,[],&array)
        if status == .notImplemented || status == .attributeUnsupported {
            var values=[AnyObject]()
            for key in keys {
                var item:CFTypeRef?
                let error=AXUIElementCopyAttributeValue(e,key as CFString,&item)
                guard error == .success || error == .attributeUnsupported || error == .noValue || error == .notImplemented else { return nil }
                values.append(item ?? NSNull())
            }
            return values
        }
        guard status == .success, let values=array as? [AnyObject], values.count==keys.count else { return nil }
        for item in values where CFGetTypeID(item)==AXValueGetTypeID() {
            let value=item as! AXValue
            if AXValueGetType(value) == .axError {
                var error=AXError.failure
                guard AXValueGetValue(value,.axError,&error),
                      error == .attributeUnsupported || error == .noValue || error == .notImplemented else { return nil }
            }
        }
        return values
    }

    struct Node {
        let role:String
        let subrole:String
        let parent:AXUIElement?
        let window:AXUIElement?
        let enabled:Bool
        let hidden:Bool
        let protected:Bool
        func safe(allowToolbar:Bool=false) -> Bool {
            !protected && !hidden && (allowToolbar || role != kAXToolbarRole)
                && ![kAXSecureTextFieldSubrole,kAXCloseButtonSubrole,kAXMinimizeButtonSubrole,
                     kAXZoomButtonSubrole,kAXFullScreenButtonSubrole].contains(subrole)
                && ![kAXSheetRole,kAXMenuRole,kAXMenuBarRole,kAXMenuItemRole,
                     kAXPopoverRole,"AXDialog"].contains(role)
        }
    }
    private static let nodeKeys = [kAXRoleAttribute,kAXSubroleAttribute,kAXParentAttribute,
                                    kAXWindowAttribute,kAXEnabledAttribute,kAXHiddenAttribute,"AXProtectedContent"]
    static func inspect(_ e:AXUIElement) -> Node? {
        guard let v=read(e,nodeKeys), let role=v[0] as? String, !role.isEmpty else { return nil }
        func element(_ value:AnyObject) -> AXUIElement? {
            guard CFGetTypeID(value)==AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        return Node(role:role,subrole:v[1] as? String ?? "",parent:element(v[2]),window:element(v[3]),
                    enabled:v[4] as? Bool != false,hidden:v[5] as? Bool == true,protected:v[6] as? Bool == true)
    }

    private static func rectangle(_ v:[AnyObject]) -> CGRect? {
        var p=CGPoint.zero, s=CGSize.zero
        guard v.count>=2, CFGetTypeID(v[0])==AXValueGetTypeID(),CFGetTypeID(v[1])==AXValueGetTypeID(),
              AXValueGetValue(v[0] as! AXValue,.cgPoint,&p),AXValueGetValue(v[1] as! AXValue,.cgSize,&s),
              p.x.isFinite,p.y.isFinite,s.width>0,s.height>0,s.width.isFinite,s.height.isFinite else{return nil}
        return CGRect(origin:p,size:s)
    }
    static func frame(_ e:AXUIElement) -> CGRect? {
        read(e,[kAXPositionAttribute,kAXSizeAttribute]).flatMap(rectangle)
    }
    static func windowGeometry(_ e:AXUIElement) -> (rect:CGRect,modal:Bool)? {
        guard let values=read(e,[kAXPositionAttribute,kAXSizeAttribute,kAXModalAttribute]) else { return nil }
        return (rectangle(values) ?? .null,values[2] as? Bool == true)
    }
    static func windowAttributes(_ e:AXUIElement) -> (minimized:Bool,role:String,subrole:String,children:[AXUIElement]?)? {
        guard let values=read(e,[kAXMinimizedAttribute,kAXRoleAttribute,kAXSubroleAttribute,kAXChildrenAttribute]) else { return nil }
        return (values[0] as? Bool == true,values[1] as? String ?? "",values[2] as? String ?? "",values[3] as? [AXUIElement])
    }
    static func role(_ e:AXUIElement) -> String {get(e,kAXRoleAttribute) as? String ?? ""}
    static func actions(_ e: AXUIElement) -> [String]? {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return nil }
        return names as? [String]
    }
    static func owned(_ e:AXUIElement,by pid:pid_t) -> Bool {
        var owner:pid_t=0
        return AXUIElementGetPid(e,&owner) == .success && owner==pid
    }
    static func writable(_ e:AXUIElement,_ key:String) -> Bool {
        var answer:DarwinBoolean=false
        return AXUIElementIsAttributeSettable(e,key as CFString,&answer) == .success && answer.boolValue
    }
    @discardableResult static func put(_ e:AXUIElement,_ key:String,_ value:CFTypeRef)->Bool {
        AXUIElementSetAttributeValue(e,key as CFString,value) == .success
    }
    static func range(_ value:CFTypeRef?) -> NSRange? {
        guard let value, CFGetTypeID(value)==AXValueGetTypeID() else{return nil}
        var r=CFRange(location:0,length:0)
        guard AXValueGetValue(value as! AXValue,.cfRange,&r), r.location>=0,r.length>=0,
            r.location<=1_000_000,r.length<=1_000_000-r.location else{return nil}
        return NSRange(location:r.location,length:r.length)
    }
    static func rangeAt(_ e:AXUIElement,_ p:CGPoint)->NSRange? {
        var point=p
        var result:CFTypeRef?
        guard let value=AXValueCreate(.cgPoint,&point),
              AXUIElementCopyParameterizedAttributeValue(e,kAXRangeForPositionParameterizedAttribute as CFString,
                                                           value,&result) == .success else {return nil}
        return range(result)
    }
    static func bounds(_ e:AXUIElement, for range:NSRange) -> CGRect? {
        var raw=CFRange(location:range.location,length:range.length)
        var result:CFTypeRef?
        var rect=CGRect.zero
        guard let param=AXValueCreate(.cfRange,&raw),
              AXUIElementCopyParameterizedAttributeValue(e,kAXBoundsForRangeParameterizedAttribute as CFString,
                                                          param,&result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID(),
              AXValueGetValue(result as! AXValue,.cgRect,&rect),
              rect.height>0, rect.width>=0, rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.height.isFinite, rect.width.isFinite else { return nil }
        return rect
    }
    static func setSelection(_ e:AXUIElement,_ r:NSRange)->Bool {
        var range=CFRange(location:r.location,length:r.length)
        guard let value=AXValueCreate(.cfRange,&range) else{return false}
        return put(e,kAXSelectedTextRangeAttribute,value)
    }
}

extension WindowTarget {
    var supportsInteraction: Bool {
        let id=bundle.lowercased()
        let restricted=[
            "com.apple.systempreferences","com.apple.loginwindow","com.apple.passwords","com.apple.keychainaccess",
            "com.apple.securityagent","com.apple.coreservicesuiagent","com.apple.systemuiserver",
            "com.apple.terminal","com.googlecode.iterm2","com.mitchellh.ghostty","dev.warp.warp-stable",
            "com.apple.scripteditor2","com.apple.automator","com.apple.shortcuts","com.apple.finder",
            "com.apple.screensharing","com.apple.remotedesktop","com.apple.wallet"
        ]
        return pid>1 && pid != getpid() && !id.isEmpty && !restricted.contains(id)
            && !id.hasPrefix("com.1password.") && !id.contains("bitwarden") && !id.contains("1password")
    }

    // Accessibility hits are scoped to the chosen process. Twinpoint's own
    // preview may cover it, but another application, same-process window,
    // system sheet or prompt must never become a substitute input target.
    func validForInput(overlay:Int,preview:Int) -> Bool {
        guard supportsInteraction, let front=NSWorkspace.shared.frontmostApplication?.processIdentifier,
            (front==pid || front==getpid()), let running=NSRunningApplication(processIdentifier:pid),
            !running.isTerminated, !running.isHidden, running.bundleIdentifier==bundle,
            let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID)
                as? [[String:Any]] else{return false}
        for info in list {
            guard let wid=info[kCGWindowNumber as String] as? Int else{continue}
            let owner=info[kCGWindowOwnerPID as String] as? Int32
            if owner==getpid() && (wid==overlay || wid==preview){continue}
            if wid==Int(id){
                return owner==pid && Self.rect(info)==bounds && (info[kCGWindowLayer as String] as? Int)==0
            }
            guard let rect=Self.rect(info),rect.intersects(bounds.insetBy(dx:2,dy:2)),
                (info[kCGWindowAlpha as String] as? Double ?? 1)>0 else{continue}
            if (info[kCGWindowLayer as String] as? Int ?? 0)>=CGWindowLevelForKey(.cursorWindow){continue}
            return false
        }
        return false
    }

    // An AX match alone is insufficient. Verify the exact WindowServer ID
    // in the picked process, including visibility and current geometry.
    fileprivate func controlFailure() -> WindowControlFailure? {
        guard supportsInteraction else { return .restricted }
        guard let running = NSRunningApplication(processIdentifier:pid),
              running.bundleIdentifier == bundle, !running.isTerminated else { return .unavailable }
        guard !running.isHidden else { return .hidden }
        if (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
            return .locked
        }
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String:Any]] else { return .unavailable }
        return validateVisibleWindows(rows)
    }

    func validateVisibleWindows(_ rows: [[String:Any]]) -> WindowControlFailure? {
        var found = false
        for row in rows where row[kCGWindowOwnerPID as String] as? Int32 == pid {
            guard let number = row[kCGWindowNumber as String] as? UInt32,
                  let frame = Self.rect(row) else { return .unavailable }
            if number == id {
                guard row[kCGWindowIsOnscreen as String] as? Bool == true else { return .hidden }
                guard row[kCGWindowLayer as String] as? Int == 0 else { return .unsupported }
                guard frame == bounds else { return .moved }
                found = true
            } else if row[kCGWindowLayer as String] as? Int == 0,
                      MacWindow.borderMatches(frame, bounds) {
                // A sibling window may be missing from the AX list.
                return .ambiguous
            }
        }
        return found ? nil : .hidden
    }
}

// An accepted network event is not proof that a view changed. These are
// the only outcomes that can be included in a session diagnostic report.
enum InputEffect:String, CaseIterable {
    case text, selection, documentSelection, toggle, press, pointer, localCaret, unverifiedEdit, adjust

    var label:String {
        switch self {
        case .text: return "Edits verified by reading back the value"
        case .selection: return "Text ranges verified"
        case .documentSelection: return "Document selections verified"
        case .toggle: return "Checkbox changes verified"
        case .press: return "Button actions sent"
        case .pointer: return "Pointer gestures sent"
        case .localCaret: return "Private text positions"
        case .unverifiedEdit: return "Edits sent without readback"
        case .adjust: return "Sliders or scroll actions sent"
        }
    }
}

// A renderer can acknowledge AX before applying a DOM edit. Check a
// postcondition on later run-loop turns. This object never retries a write.
final class EditReceipt {
    let confirmed: () -> Bool
    let message:String
    init(_ message:String,confirmed:@escaping () -> Bool) {
        self.message = message
        self.confirmed = confirmed
    }

    static func afterFocus(ready:@escaping () -> Bool, place:@escaping () -> (Bool,EditReceipt?)) -> EditReceipt {
        var result:(Bool,EditReceipt?)?
        return EditReceipt("The page didn’t confirm the field or selection. Click the field again.") {
            if result == nil {
                guard ready() else { return false }
                result=place()
            }
            guard let (issued,readback)=result, issued else { return false }
            return readback?.confirmed() ?? true
        }
    }
}

struct MacWindow: WindowSurface {
    typealias Element = AXUIElement
    let target: WindowTarget
    let overlay,preview:Int
    var bounds: CGRect {target.bounds}
    private let app,window:AXUIElement
    private let independent: Bool
    private let markers: Set<Int>
    // The state machine only reads this on the same surface immediately
    // after a failed gesture. Each resolve creates a fresh surface.
    private final class Feedback {
        var message: String?
        var receipt:EditReceipt?
        var effect:InputEffect?
        var documentCopy:(() -> String?)?
        #if OFFSCREEN_TEST
        var fixtureEvents:[CGEvent]?
        #endif
    }
    private let feedback = Feedback()
    var gestureFailure: String? { feedback.message }
    var effect:InputEffect? { feedback.effect }
    var documentCopy:(() -> String?)? { feedback.documentCopy }
    #if OFFSCREEN_TEST
    var fixtureEvents:[CGEvent]? { feedback.fixtureEvents }
    #endif
    func takeReceipt() -> EditReceipt? {
        defer { feedback.receipt = nil }
        return feedback.receipt
    }
    private func reject(_ message: String) -> Bool {
        feedback.message = message
        return false
    }

    init?(_ target:WindowTarget,overlay:Int,preview:Int, independent: Bool = false, markers: Set<Int> = []) {
        if independent {
            guard case .success(let resolved) = Self.resolve(target:target,overlay:overlay,markers:markers) else { return nil }
            self = resolved
            return
        }
        guard AXIsProcessTrusted(), target.validForInput(overlay:overlay,preview:preview) else{return nil}
        let app=AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.16)
        guard let window = Self.targetWindow(app),
            AX.owned(window,by:target.pid),
            AX.role(window)==kAXWindowRole, AX.get(window,kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
            AX.get(window,kAXMinimizedAttribute) as? Bool != true, AX.get(window,kAXModalAttribute) as? Bool != true,
            let frame=AX.frame(window),abs(frame.minX-target.bounds.minX)<=1,abs(frame.minY-target.bounds.minY)<=1,
            abs(frame.width-target.bounds.width)<=1, abs(frame.height-target.bounds.height)<=1 else{return nil}
        self.init(target:target,app:app,window:window,overlay:overlay,preview:preview,
                  independent:false,markers:markers)
    }

    private init(target:WindowTarget, app:AXUIElement, window:AXUIElement,
                 overlay:Int, preview:Int, independent:Bool, markers:Set<Int>) {
        self.target = target
        self.app = app
        self.window = window
        self.overlay = overlay
        self.preview = preview
        self.independent = independent
        self.markers = markers
    }

    static func resolve(target: WindowTarget, overlay: Int, markers: Set<Int>) -> Result<MacWindow, WindowControlFailure> {
        #if NATIVE_TEST
        if target.ownTypingFixture {
            guard target.geometry() == target.bounds else { return .failure(.moved) }
            let app=AXUIElementCreateApplication(getpid())
            return exactWindow(app,target).map { window in
                MacWindow(target:target,app:app,window:window,overlay:overlay,preview:-1,independent:true,markers:markers)
            }
        }
        #endif
        guard target.supportsInteraction else { return .failure(.restricted) }
        guard AXIsProcessTrusted() else { return .failure(.accessibility) }
        if let failure = target.controlFailure() { return .failure(failure) }
        let app = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.16)
        enableAccessibilityIfNeeded(app,for:target)
        return exactWindow(app,target).map { window in
            MacWindow(target:target,app:app,window:window,overlay:overlay,preview:-1,independent:true,markers:markers)
        }
    }

    // Electron builds the tree asynchronously. Prepare it while the first
    // frame is in flight, after the owner both picks the window and allows
    // a viewer. An unselected app or a view-only share is never contacted.
    static func prepare(_ target:WindowTarget) {
        guard !target.setup.attempted, target.supportsInteraction, target.electron,
              AXIsProcessTrusted(), target.controlFailure() == nil else { return }
        let application=AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(application,0.16)
        enableAccessibilityIfNeeded(application,for:target)
    }

    private static func enableAccessibilityIfNeeded(_ app:AXUIElement,for target:WindowTarget) {
        target.setup.enable {
            let key="AXManualAccessibility"
            if AX.get(app,key) as? Bool == true { return .success }
            guard target.electron || AX.writable(app,key) else { return .attributeUnsupported }
            return AXUIElementSetAttributeValue(app,key as CFString,kCFBooleanTrue)
        }
    }

    // WindowServer and AX can disagree by a few border pixels. Check
    // every edge, never a centre point, title, nearest frame or z-order.
    fileprivate static func borderMatches(_ a: CGRect, _ b: CGRect) -> Bool {
        guard !a.isEmpty, !b.isEmpty, !a.isInfinite, !b.isInfinite else { return false }
        return abs(a.minX-b.minX) <= 2 && abs(a.minY-b.minY) <= 2 &&
               abs(a.maxX-b.maxX) <= 2 && abs(a.maxY-b.maxY) <= 2
    }

    static func uniqueFrame(_ frames: [CGRect], matching bounds: CGRect) -> Result<Int, WindowControlFailure> {
        var match: Int?
        for (index,frame) in frames.enumerated() where borderMatches(frame,bounds) {
            guard match == nil else { return .failure(.ambiguous) }
            match = index
        }
        guard let match else { return .failure(.moved) }
        return .success(match)
    }

    // Never substitute the focused window. Resolve within the selected PID
    // and verify the same AX object again immediately before acting.
    private static func exactWindow(_ app: AXUIElement, _ target: WindowTarget) -> Result<AXUIElement, WindowControlFailure> {
        guard let all = AX.get(app,kAXWindowsAttribute) as? [AXUIElement], all.count <= 128 else {
            return .failure(AXIsProcessTrusted() ? .unavailable : .accessibility)
        }
        guard !all.isEmpty else { return .failure(.unsupported) }
        var frames = [CGRect]()
        for candidate in all {
            guard let geometry=AX.windowGeometry(candidate) else { return .failure(.unavailable) }
            if geometry.modal { return .failure(.sheet) }
            frames.append(geometry.rect)
        }
        guard frames.contains(where:{ !$0.isNull }) else { return .failure(.unavailable) }
        return uniqueFrame(frames,matching:target.bounds).flatMap { index in
            let window = all[index]
            guard AX.owned(window,by:target.pid),let info=AX.windowAttributes(window) else { return .failure(.unavailable) }
            guard !info.minimized else { return .failure(.hidden) }
            guard info.role == kAXWindowRole, info.subrole == kAXStandardWindowSubrole else {
                return .failure(.unsupported)
            }
            guard let children = info.children, children.count <= 256 else {
                return .failure(.unavailable)
            }
            if children.contains(where: { AX.role($0) == kAXSheetRole }) { return .failure(.sheet) }
            return .success(window)
        }
    }

    private static func targetWindow(_ app:AXUIElement)->AXUIElement?{
        if let focused=AX.element(app,kAXFocusedWindowAttribute){return focused}
        // An inactive app can lack a focused window when Twinpoint is in
        // front. Still require its main window to match the exact surface.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier==getpid(){
            return AX.element(app,kAXMainWindowAttribute)
        }
        return nil
    }
    func same(_ a:AXUIElement,_ b:AXUIElement)->Bool{CFEqual(a,b)}
    private func validated(_ e:AXUIElement) -> AX.Node? {
        guard AX.owned(e,by:target.pid), let info=AX.inspect(e), let owner=info.window,
              same(owner,window), info.safe(), info.enabled else { return nil }
        return info
    }
    private func valid(_ e:AXUIElement)->Bool { validated(e) != nil }
    private func selectionFailure() -> WindowControlFailure? {
        #if NATIVE_TEST
        if target.ownTypingFixture {
            guard target.geometry() == bounds, case .success(let current) = Self.exactWindow(app,target),
                  same(current,window) else { return .moved }
            return nil
        }
        #endif
        guard AXIsProcessTrusted() else { return .accessibility }
        if independent {
            if let failure = target.controlFailure() { return failure }
            switch Self.exactWindow(app,target) {
            case .failure(let failure): return failure
            case .success(let matching): return same(matching,window) ? nil : .unavailable
            }
        }
        guard let active=Self.targetWindow(app),same(active,window),
              target.validForInput(overlay:overlay,preview:preview) else { return .unavailable }
        return nil
    }
    private func stillSelected()->Bool { selectionFailure() == nil }
    private func rawHit(_ point:CGPoint) -> AXUIElement? {
        var result:AXUIElement?
        guard bounds.insetBy(dx:5,dy:5).contains(point),independent || point.y>=bounds.minY+36 else{return nil}
        if AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&result) == .success,
           let hit=result {
            if let owner=AX.element(hit,kAXWindowAttribute), same(owner,window) {
                return valid(hit) ? hit : nil
            }
            if !same(hit,window) && AX.role(hit) != kAXWindowRole &&
                AX.element(hit,kAXWindowAttribute) == nil { return nil }
        }
        // An app-level hit may see a sibling window in front of the shared
        // one. Search only the actual selected window for a semantic control.
        // Neither a canvas nor a coordinate event is an acceptable fallback.
        return independent ? controlBehindWindow(at:point) : nil
    }
    private func controlBehindWindow(at point:CGPoint) -> AXUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.12
        var budget = 160
        var node = window
        for _ in 0..<24 {
            guard let children = AX.get(node,kAXChildrenAttribute) as? [AXUIElement],
                  !children.isEmpty, children.count <= budget else { return nil }
            budget -= children.count
            var next:AXUIElement?
            for child in children {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                guard let frame=AX.frame(child), frame.contains(point),
                      AX.get(child,kAXHiddenAttribute) as? Bool != true else { continue }
                guard next == nil, AX.owned(child,by:target.pid), AX.inspect(child)?.safe(allowToolbar:true) == true else { return nil }
                next = child
            }
            guard let match=next else { return nil }
            switch kind(match) {
            case .button,.text,.slider: return match
            default: break
            }
            guard [kAXGroupRole,kAXScrollAreaRole,kAXToolbarRole,kAXSplitGroupRole,kAXTabGroupRole,
                   kAXRowRole,kAXCellRole,"AXWebArea","AXLayoutArea"].contains(AX.role(match)) else { return nil }
            node = match
        }
        return nil
    }

    private func isField(_ element:AXUIElement) -> Bool {
        switch AX.role(element) {
        case kAXTextAreaRole,kAXTextFieldRole: return true
        case kAXComboBoxRole: return AX.writable(element,kAXSelectedTextAttribute)
        default: return false
        }
    }

    func permitsHeaderField(_ element:AXUIElement, at point:CGPoint) -> Bool {
        independent && point.x >= bounds.minX+80 && kind(element) == .text &&
            AX.frame(element)?.contains(point) == true
    }

    private func editablePath(_ field:AXUIElement) -> Bool {
        guard valid(field),isField(field), let frame=AX.frame(field),
              bounds.intersects(frame) else { return false }
        var node=field
        for _ in 0..<32 {
            if same(node,window) { return true }
            guard let info=AX.inspect(node), info.safe(allowToolbar:independent),
                  let parent=info.parent else { return false }
            node=parent
        }
        return false
    }
    func hit(_ point:CGPoint)->AXUIElement?{
        resolvedHit(point)?.element
    }
    // Inspect the hit itself and at most two immediate wrappers inside web
    // content. Never turn a page, scroll area or arbitrary ancestor into a
    // button. An unreadable action list cannot justify moving up the tree.
    static func webPressIndex(in roles: [String], actions: (Int) -> [String]?) -> Int? {
        guard let web = roles.firstIndex(of: "AXWebArea") else { return nil }
        for index in 0..<min(web, 3) {
            guard [kAXImageRole,kAXStaticTextRole,kAXGroupRole].contains(roles[index]),
                  let names = actions(index) else { return nil }
            if names.contains(kAXPressAction) { return index }
        }
        return nil
    }
    private func resolvedHit(_ point: CGPoint, inspectActions: Bool = false)
        -> (element: AXUIElement, explicitPress: AXUIElement?)? {
        guard let first=rawHit(point) else{return nil}
        var current=first
        var chosen:AXUIElement?
        var chosenIsField=false
        var path = [AXUIElement]()
        var roles = [String]()
        for _ in 0..<32 {
            if same(current,window){
                if point.y < bounds.minY+36 {
                    guard let chosen, permitsHeaderField(chosen,at:point) else { return nil }
                }
                if let chosen { return (chosen,nil) }
                // Some native and custom views expose a group or image with
                // an explicit press action. Only activate the exact leaf in
                // native content. Never guess that its parent is clickable.
                if let role=roles.first, !roles.contains("AXWebArea"),
                   [kAXGroupRole,kAXImageRole,kAXStaticTextRole,kAXCellRole,kAXRowRole].contains(role),
                   AX.actions(first)?.contains(kAXPressAction) == true { return (first,first) }
                let index = Self.webPressIndex(in:roles) { AX.actions(path[$0]) }
                return (first,index.map { path[$0] })
            }
            guard let info=AX.inspect(current), info.safe(allowToolbar:independent && chosenIsField) else { return nil }
            if chosen == nil {
                let role = info.role
                if [kAXButtonRole,kAXRadioButtonRole,kAXCheckBoxRole,kAXSliderRole,
                    kAXTextAreaRole,kAXTextFieldRole,kAXComboBoxRole,kAXScrollBarRole,"AXLink"].contains(role) {
                    chosen=current
                    chosenIsField = role==kAXTextAreaRole || role==kAXTextFieldRole ||
                        (role==kAXComboBoxRole && isField(current))
                } else if inspectActions {
                    guard info.enabled else { return nil }
                    roles.append(role)
                    path.append(current)
                }
            }
            guard let parent=info.parent else{return nil}
            current=parent
        }
        return nil
    }
    func kind(_ e:AXUIElement)->WidgetKind {
        guard let info=validated(e) else{return .unavailable}
        switch info.role {
        case kAXButtonRole,kAXCheckBoxRole,kAXRadioButtonRole,"AXLink":return .button
        case kAXTextFieldRole,kAXTextAreaRole,kAXComboBoxRole:
            if AX.writable(e,kAXSelectedTextAttribute) { return .text }
            guard info.role != kAXComboBoxRole else { return .unavailable }
            if independent && AX.writable(e,kAXSelectedTextRangeAttribute) { return .text }
            guard AX.writable(e,kAXValueAttribute) else { return .unavailable }
            return info.role==kAXTextFieldRole || (independent && inWebContent(e)) ? .text:.unavailable
        case kAXSliderRole,kAXScrollBarRole:return AX.writable(e,kAXValueAttribute) ? .slider:.unavailable
        case kAXGroupRole,kAXImageRole,kAXScrollAreaRole,kAXStaticTextRole,kAXCellRole,
             kAXRowRole,"AXWebArea","AXLayoutArea","AXCanvas":return .canvas
        default:return .unavailable
        }
    }
    func press(_ e:AXUIElement)->Bool{
        guard kind(e) == .button, stillSelected() else{return false}
        return AXUIElementPerformAction(e,kAXPressAction as CFString) == .success
    }
    // Some web controls advertise a button role but don't implement AXPress.
    // Never issue a second click after success, a timeout or an unknown error.
    static func mayUsePointer(after error:AXError) -> Bool {
        error == .actionUnsupported || error == .notImplemented
    }
    func press(_ e:AXUIElement,at point:CGPoint)->Bool{
        guard independent else { return press(e) }
        guard kind(e) == .button, stillSelected(), let current = hit(point), same(current,e) else {
            return reject("The control changed before the click. Try again.")
        }
        let before = AX.role(e) == kAXCheckBoxRole ? AX.get(e,kAXValueAttribute) as? NSNumber : nil
        let status = AXUIElementPerformAction(e,kAXPressAction as CFString)
        if status == .success {
            feedback.effect = .press
            if let before {
                let check=EditReceipt("The checkbox didn’t change. Check the original before trying again.") { [target,window] in
                    guard AX.owned(e,by:target.pid), let parent=AX.element(e,kAXWindowAttribute),
                          CFEqual(parent,window), AX.role(e) == kAXCheckBoxRole,
                          let value=AX.get(e,kAXValueAttribute) as? NSNumber else { return false }
                    return value != before
                }
                feedback.effect = .toggle
                if !check.confirmed() { feedback.receipt=check }
            }
            return true
        }
        guard Self.mayUsePointer(after:status) else {
            return reject("The app didn’t confirm the press. Check the window before trying again.")
        }
        return sendGesture(e,points:[point],clicks:1,button:true)
    }
    func buttonOnly(_ p:CGPoint)->Bool{
        let point=CGPoint(x:bounds.minX+p.x*bounds.width,y:bounds.minY+p.y*bounds.height)
        guard let e=hit(point),[kAXButtonRole,kAXRadioButtonRole,kAXCheckBoxRole].contains(AX.role(e)) else{return false}
        return press(e)
    }
    private func digest(_ text:String) -> Data { Data(SHA256.hash(data:Data(text.utf8))) }
    private func inWebContent(_ field:AXUIElement) -> Bool {
        var node = field
        for _ in 0..<32 {
            guard let parent = AX.element(node,kAXParentAttribute), !same(parent,window) else { return false }
            if AX.role(parent) == "AXWebArea" { return true }
            node = parent
        }
        return false
    }
    private func canReplaceValue(_ field:AXUIElement) -> Bool {
        guard AX.get(field,"AXEditable") as? Bool != false,
              AX.writable(field,kAXValueAttribute) else { return false }
        if AX.role(field) == kAXTextFieldRole { return true }
        // Replacing an entire rich text document can strip formatting. Only
        // permit the fallback on bounded, plain HTML textareas.
        return independent && AX.role(field) == kAXTextAreaRole && inWebContent(field) &&
            AX.get(field,"AXIsMultiLine") as? Bool != false &&
            AX.get(field,"AXEditable") as? Bool != false
    }

    private func preferFieldValue(_ field:AXUIElement, value:String) -> Bool {
        // An unfocused browser can report success for a replacement of
        // the page selection while leaving the clicked input untouched.
        // Address that exact field instead. Never target the web area.
        independent && value.utf16.count <= 4096 && inWebContent(field) && canReplaceValue(field)
    }

    private func confirmValue(_ field:AXUIElement, expected:String, after:NSRange, caret:TextCaret,
                              spaces:WebSpaces, restore:Bool=false) {
        let restoring=restore ? after : nil
        if expected.utf16.count <= 4096 { caret.remember(after,digest:digest(expected)) }
        else { caret.clear() }
        guard independent else { return }
        feedback.effect = .text
        let fingerprint=digest(expected)
        let length=expected.utf16.count
        // A browser often applies AXValue on the next run loop and moves
        // its caret to the end. A subsequent selection must come *after*
        // the value arrived and before the next guest edit is dispatched.
        var issuedSelection=false
        let verify = MacWindow(target:target,app:app,window:window,overlay:overlay,preview:preview,
                               independent:independent,markers:markers)
        let verified=EditReceipt("The app didn’t confirm the edit or caret. Check the field and click it again.") { [target,window,weak caret] in
            guard let caret, AX.owned(field,by:target.pid), let parent=AX.element(field,kAXWindowAttribute),
                  CFEqual(parent,window), AX.get(field,kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
                  AX.get(field,"AXProtectedContent") as? Bool != true,
                  let actual=AX.get(field,kAXValueAttribute) as? String, actual.utf16.count==length else { return false }
            guard verify.digest(spaces.plain(actual)) == fingerprint else { return false }
            if !spaces.isEmpty, length<=4096 {
                caret.remember(after,digest:verify.digest(actual))
                caret.webSpaces=spaces.confirmed(in:actual)
            }
            guard let restoring, restoring.location < length,
                  AX.get(field,kAXFocusedAttribute) as? Bool == true,
                  AX.writable(field,kAXSelectedTextRangeAttribute) else { return true }
            let current=AX.range(AX.get(field,kAXSelectedTextRangeAttribute))
            if current == restoring { return true }
            guard !issuedSelection, verify.stillSelected(), verify.editablePath(field),
                  current == NSRange(location:length,length:0) else { return false }
            issuedSelection=true
            return AX.setSelection(field,restoring) &&
                AX.range(AX.get(field,kAXSelectedTextRangeAttribute)) == restoring
        }
        if !verified.confirmed() { feedback.receipt=verified }
    }

    private func placeCaret(_ range:NSRange, in field:AXUIElement, value:String?, caret:TextCaret, fixed:Int?=nil) -> Bool {
        feedback.effect = .localCaret
        if let value, NSMaxRange(range) > value.utf16.count { return false }
        if let value, preferFieldValue(field,value:value),
           AX.get(field,kAXFocusedAttribute) as? Bool != true {
            // Moving the global page selection on a covered window may pull
            // it forward. A value-backed caret belongs only to this guest.
            caret.remember(range,digest:digest(value),fixed:fixed,privateOnly:true)
            return true
        }
        if AX.range(AX.get(field,kAXSelectedTextRangeAttribute)) == range ||
            (AX.writable(field,kAXSelectedTextRangeAttribute) && AX.setSelection(field,range)) {
            if independent && AX.range(AX.get(field,kAXSelectedTextRangeAttribute)) != range {
                feedback.receipt=EditReceipt("The app didn’t confirm the text selection. Try selecting again.") { [target,window] in
                    guard AX.owned(field,by:target.pid),
                          let owner=AX.element(field,kAXWindowAttribute),CFEqual(owner,window),
                          AX.get(field,kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
                          AX.get(field,"AXProtectedContent") as? Bool != true else { return false }
                    return AX.range(AX.get(field,kAXSelectedTextRangeAttribute)) == range
                }
            }
            feedback.effect = .selection
            if let value, value.utf16.count <= 4096 { caret.remember(range,digest:digest(value),fixed:fixed) }
            return true
        }
        guard independent, let value, value.utf16.count <= 4096, canReplaceValue(field) else { return false }
        caret.remember(range,digest:digest(value),fixed:fixed,privateOnly:true)
        return true
    }

    func select(_ e:AXUIElement,from:CGPoint,to:CGPoint,caret:TextCaret)->Bool{
        guard kind(e) == .text, editablePath(e), let frame=AX.frame(e),
              frame.insetBy(dx:-2,dy:-2).contains(from), stillSelected() else{return false}
        // Give a single-line drag a little vertical tolerance. Clamp only
        // to this exact field, never to another element at the release.
        var endpoint=to
        if !frame.insetBy(dx:-2,dy:-2).contains(to) {
            guard independent, from != to, AX.role(e)==kAXTextFieldRole,
                  frame.insetBy(dx:-32,dy:-10).contains(to),frame.width>2,frame.height>2 else { return false }
            endpoint=CGPoint(x:min(frame.maxX-1,max(frame.minX+1,to.x)),y:frame.midY)
        }
        if from == to, AX.get(e,kAXFocusedAttribute) as? Bool != true, AX.writable(e,kAXFocusedAttribute) {
            let focused = AX.element(app,kAXFocusedWindowAttribute).map { same($0,window) } ?? false
            let front=NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid
            let page=independent && inWebContent(e)
            // NSTextField's selection belongs to a temporary field editor.
            // Asking the field itself to focus installs that editor even in
            // the background. Never change the active app's other document.
            let mayFocus = !independent || !front || focused
            if mayFocus, stillSelected(), editablePath(e) {
                let requested=AX.put(e,kAXFocusedAttribute,kCFBooleanTrue)
                if page && !requested {
                    return reject("This page didn’t focus the field. Ask the owner to click the field and try again.")
                }
                if page && AX.get(e,kAXFocusedAttribute) as? Bool != true {
                    // Chromium and WebKit can return success before installing
                    // the field editor. Resolve glyphs only after focus settles.
                    // A weak caret expires when another participant takes over.
                    let verify=MacWindow(target:target,app:app,window:window,overlay:overlay,preview:preview,
                                         independent:independent,markers:markers)
                    let initial=AX.get(e,kAXValueAttribute) as? String
                    guard initial.map({ $0.utf16.count <= 1_000_000 }) ?? true else { return false }
                    let fingerprint=initial.map(digest)
                    feedback.receipt=EditReceipt.afterFocus(ready:{ [weak caret] in
                        guard caret != nil, AX.get(e,kAXFocusedAttribute) as? Bool == true,
                              verify.stillSelected(),verify.editablePath(e),
                              let hit=verify.hit(from), verify.same(hit,e) else { return false }
                        let now=AX.get(e,kAXValueAttribute) as? String
                        return now.map(verify.digest) == fingerprint
                    }, place:{ [weak caret] in
                        guard let caret, verify.position(e,from:from,to:from,caret:caret) else { return (false,nil) }
                        return (true,verify.takeReceipt())
                    })
                    return true
                }
            } else if page {
                return reject("This page needs field focus. Select this document in its app and try again.")
            }
        }
        return position(e,from:from,to:endpoint,caret:caret)
    }

    private func position(_ e:AXUIElement,from:CGPoint,to:CGPoint,caret:TextCaret) -> Bool {
        let value = AX.get(e,kAXValueAttribute) as? String
        guard value.map({ $0.utf16.count <= 1_000_000 }) ?? true else {
            return reject("This document is too large for direct text editing.")
        }
        let deadline=ProcessInfo.processInfo.systemUptime+0.16
        var cache=[NSRange:CGRect]()
        func position(_ point:CGPoint,_ range:NSRange?) -> Int? {
            guard let value else { return range?.location }
            return TextGeometry.insertion(at:point,hit:range,in:value) { r in
                if let box=cache[r] { return box }
                guard ProcessInfo.processInfo.systemUptime < deadline,
                      let box=AX.bounds(e,for:r) else { return nil }
                cache[r]=box
                return box
            }
        }
        let initial=AX.rangeAt(e,from)
        let origin=position(from,initial)
        let desired:NSRange
        if from == to && caret.selectWord, let value, let index=initial?.location ?? origin,
           let word=TextGeometry.word(at:index,in:value) {
            desired=word
        } else if let origin, let end=from == to ? origin : position(to,AX.rangeAt(e,to)) {
            desired=NSRange(location:min(origin,end),length:abs(end-origin))
        } else {
            // Some fields expose only a value and no hit-test geometry.
            guard from==to,let count=value?.utf16.count ?? (AX.get(e,kAXNumberOfCharactersAttribute) as? Int),
                  (0...1_000_000).contains(count) else {
                return reject("This control doesn’t report text positions. Try ⌘A to select all.")
            }
            desired=NSRange(location:count,length:0)
        }
        guard stillSelected(), editablePath(e) else { return false }
        return placeCaret(desired,in:e,value:value,caret:caret,fixed:origin)
    }
    func selection(_ e:AXUIElement,caret:TextCaret?=nil) -> String? {
        guard kind(e) == .text, editablePath(e), stillSelected() else { return nil }
        // An inactive field can have only a guest-local selection. Never
        // copy an unrelated native selection, or use a changed field value.
        if let caret, caret.active {
            guard let value=AX.get(e,kAXValueAttribute) as? String, value.utf16.count<=4096,
                  let range=caret.range(for:digest(value)),range.length>0,
                  let slice=Range(range,in:value),editablePath(e),stillSelected() else { return nil }
            if !caret.isPrivate {
                guard AX.range(AX.get(e,kAXSelectedTextRangeAttribute))==range,
                      let selected=AX.get(e,kAXSelectedTextAttribute) as? String,
                      selected.utf8.elementsEqual(value[slice].utf8) else { return nil }
            }
            return String(value[slice])
        }
        guard let range = AX.range(AX.get(e,kAXSelectedTextRangeAttribute)),
              range.length > 0, range.length <= 4096,
              let value = AX.get(e,kAXSelectedTextAttribute) as? String, value.utf16.count == range.length,
              editablePath(e), stillSelected() else { return nil }
        return value
    }
    func edit(_ e:AXUIElement,input:WindowInput,caret:TextCaret)->Bool{
        guard kind(e) == .text, editablePath(e), stillSelected() else {return false}
        feedback.effect = .unverifiedEdit
        let multiline = AX.role(e)==kAXTextAreaRole
        let native = AX.range(AX.get(e,kAXSelectedTextRangeAttribute))
        guard let value=AX.get(e,kAXValueAttribute) as? String else {
            // Some editors expose selection replacement but no document text.
            // A typed character doesn't require reading the entire document.
            guard let native, case .text(let text) = input,
                  AX.get(e,"AXEditable") as? Bool != false,
                  multiline || text.rangeOfCharacter(from:.newlines) == nil,
                  AX.writable(e,kAXSelectedTextAttribute), stillSelected(), editablePath(e),
                  AX.range(AX.get(e,kAXSelectedTextRangeAttribute)) == native else { return false }
            return AX.put(e,kAXSelectedTextAttribute,text as CFString)
        }
        let cached = value.utf16.count <= 4096 ? caret.range(for:digest(value)) : nil
        let useValue = preferFieldValue(e,value:value)
        if useValue && AX.writable(e,kAXFocusedAttribute) && AX.get(e,kAXFocusedAttribute) as? Bool != true {
            return reject("The page changed focus. Click the field again.")
        }
        if caret.active && cached == nil {
            return reject("The field changed. Click in it again before editing.")
        }
        guard let current = cached ?? native,
              let edit=TextChange.plan(input,selected:current,in:value,multiline:multiline,fixedEnd:caret.fixedEnd) else {
            return reject("The text changed or the field has no insertion point. Click in it again.")
        }
        guard let text = edit.insert else {
            let fixed:Int?
            if case .edit(_,extend:true)=input { fixed=caret.fixedEnd } else { fixed=nil }
            return placeCaret(edit.selection,in:e,value:value,caret:caret,fixed:fixed)
        }
        guard AX.get(e,"AXEditable") as? Bool != false,
              AX.writable(e,kAXSelectedTextAttribute) || canReplaceValue(e) else {
            return reject("This text is read only. You can select and copy it.")
        }
        if !useValue && edit.selection != native && AX.writable(e,kAXSelectedTextRangeAttribute) {
            _ = AX.setSelection(e,edit.selection)
        }
        guard stillSelected(), editablePath(e),
              let latest=AX.get(e,kAXValueAttribute) as? String, latest.utf8.elementsEqual(value.utf8) else {
            return reject("The text changed. Click in the field again.")
        }
        let actualSelection = AX.range(AX.get(e,kAXSelectedTextRangeAttribute))
        let after=NSRange(location:edit.selection.location+text.utf16.count,length:0)
        let web=independent && value.utf16.count<=4096 &&
            (!caret.webSpaces.isEmpty || text.utf8.contains(32)) && (useValue || inWebContent(e))
        let spaces=web ? caret.webSpaces.replacing(edit.selection,with:text) : WebSpaces()
        func replacement() -> String {
            let current=web ? caret.webSpaces.plain(value) : value
            return (current as NSString).replacingCharacters(in:edit.selection,with:text)
        }
        if !useValue && actualSelection == edit.selection && AX.writable(e,kAXSelectedTextAttribute) {
            let status = AXUIElementSetAttributeValue(e,kAXSelectedTextAttribute as CFString,text as CFString)
            if status == .success {
                if value.utf16.count <= 4096 {
                    confirmValue(e,expected:replacement(),after:after,caret:caret,spaces:spaces)
                }
                return true
            }
            // Never repeat an ambiguous write, in particular on AX timeout.
            guard status == .attributeUnsupported || status == .notImplemented else { return false }
        }
        // Without a live field editor, track a caret per granted guest. A
        // changed value invalidates that caret instead of overwriting new text.
        guard value.utf16.count<=4096, canReplaceValue(e),
              (cached != nil || actualSelection == edit.selection),
              stillSelected(), editablePath(e),
              let before=AX.get(e,kAXValueAttribute) as? String, before.utf8.elementsEqual(value.utf8) else{return false}
        let changed=replacement()
        let outgoing=spaces.forDisplay(changed)
        guard changed.utf16.count <= 4096, AX.put(e,kAXValueAttribute,outgoing as CFString) else{return false}
        confirmValue(e,expected:changed,after:after,caret:caret,spaces:spaces,restore:true)
        return true
    }
    func adjust(_ e:AXUIElement,to point:CGPoint)->Bool{
        guard kind(e) == .slider, let frame=AX.frame(e), let min=AX.get(e,kAXMinValueAttribute) as? Double,
              let max=AX.get(e,kAXMaxValueAttribute) as? Double, max>min, min.isFinite, max.isFinite,
              bounds.intersects(frame),stillSelected() else{return false}
        feedback.effect = .adjust
        let vertical=(AX.get(e,kAXOrientationAttribute) as? String)==kAXVerticalOrientationValue || frame.height>frame.width
        var ratio=vertical ? (point.y-frame.minY)/frame.height : (point.x-frame.minX)/frame.width
        if vertical && AX.role(e)==kAXSliderRole {ratio=1-ratio}
        let value=min+(max-min)*Swift.max(0,Swift.min(1,ratio))
        return value.isFinite && AX.put(e,kAXValueAttribute,NSNumber(value:value))
    }
    func scroll(_ e:AXUIElement,at point:CGPoint,amount:Int)->Bool{
        feedback.message = nil
        guard valid(e) else { return false }
        if let failure = selectionFailure() { return reject(failure.message) }
        var item=e
        for _ in 0..<18 {
            if same(item,window){break}
            if let bar=AX.element(item,kAXVerticalScrollBarAttribute), valid(bar),AX.role(bar)==kAXScrollBarRole,
               let value=AX.get(bar,kAXValueAttribute) as? Double,value.isFinite,AX.writable(bar,kAXValueAttribute) {
                feedback.effect = .adjust
                return AX.put(bar,kAXValueAttribute,NSNumber(value:max(0,min(1,value+0.055*Double(amount)))))
            }
            guard let parent=AX.element(item,kAXParentAttribute) else{break}
            item=parent
        }
        guard let ev=WindowPointer.wheel(at:point,target:target,amount:amount) else {
            return reject("Twinpoint couldn’t address a scroll event to this Mac window.")
        }
        if independent {
            guard let current=hit(point),same(e,current) else { return false }
        }
        guard canPost(at:[point]) else { return false }
        feedback.effect = .pointer
        ev.postToPid(target.pid)
        return true
    }

    // A visible document may still be its application's main window while
    // another application is active. Never use that fact to switch documents
    // within an app, raise a window, or click through something covering it.
    static func permitsPointer(independent:Bool, front:Bool, focused:Bool?,
                               main:Bool, exposed:Bool) -> Bool {
        guard exposed else { return false }
        if front { return focused == true }
        return independent && main && focused != false
    }

    // There is no desktop event tap or host cursor warp. Keys and modifiers
    // never use this path. The host and guest have separate keyboard focus.
    private func canPost(at points: [CGPoint]) -> Bool {
        #if OFFSCREEN_TEST
        if target.ownTypingFixture { return reject("No pointer posting in hidden fixtures.") }
        #endif
        guard ControlPermission.pointerAllowed(trusted:AXIsProcessTrusted()) else {
            return reject(independent
                ? "Pointer access is unavailable. Ask the window owner to open Twinpoint → Permissions."
                : "Ask the host to review Twinpoint in Privacy & Security → \(ControlPermission.pane).")
        }
        if let failure = selectionFailure() { return reject(failure.message) }
        guard let active = NSWorkspace.shared.frontmostApplication else { return reject("No active app on the host.") }
        let front = active.processIdentifier == target.pid
        let focused = AX.element(app,kAXFocusedWindowAttribute).map { same($0,window) }
        let main = !front && AX.element(app,kAXMainWindowAttribute).map { same($0,window) } == true
        if !independent {
            return front && focused == true && target.unobstructed(overlay:overlay,ignoring:markers)
        }
        // A screen sharing outline or a window covering an unrelated part
        // of the app needn't block input. Ask AppKit who receives each point
        // before posting any of the events, including every drag sample.
        let exposed = !points.isEmpty && points.allSatisfy { target.receivesMouse(at:$0) }
        guard Self.permitsPointer(independent:independent,front:front,focused:focused,main:main,exposed:exposed) else {
            return reject(exposed ? "This action needs focus. Ask the owner to click the shared window." :
                "The shared window can’t receive clicks here. Ask the owner to uncover this area.")
        }
        guard active.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier,
              target.geometry() == target.bounds else { return reject("The active window changed. Try again.") }
        return true
    }
    // PDFKit exposes a document as a group. The hit may be the group
    // itself, or separate lines on one page. Never cross links, form
    // controls or arbitrary web containers when joining a selection.
    private func document(for leaf:AXUIElement) -> AXUIElement? {
        var node=leaf
        for _ in 0..<10 {
            guard let info=validated(node) else { return nil }
            if info.role==kAXGroupRole && info.subrole=="AXSharedDocumentContainer" { return node }
            guard [kAXGroupRole,kAXStaticTextRole,kAXImageRole].contains(info.role),
                  let parent=info.parent, !same(parent,window) else { return nil }
            node=parent
        }
        return nil
    }

    // A missing selection is different from an unsupported or failed
    // read. Never authorize a copy of an old selection on an uncertain hit.
    private func documentText(_ document:AXUIElement) -> String? {
        guard let info=validated(document),info.role==kAXGroupRole,
              info.subrole=="AXSharedDocumentContainer" else { return nil }
        var node=info.parent
        for _ in 0..<24 {
            guard let parent=node else { return nil }
            if same(parent,window) { break }
            guard let ancestor=validated(parent) else { return nil }
            node=ancestor.parent
        }
        guard let parent=node,same(parent,window) else { return nil }
        var result:CFTypeRef?
        let status=AXUIElementCopyAttributeValue(document,kAXSelectedTextAttribute as CFString,&result)
        if status == .noValue { return "" }
        guard status == .success, let text=result as? String, text.utf8.count<=1_000_000 else { return nil }
        return text
    }

    private func observeSelection(_ document:AXUIElement) {
        guard let before=documentText(document) else { return }
        let initial=digest(before)
        var confirmed:Data?
        let verify=MacWindow(target:target,app:app,window:window,overlay:overlay,preview:preview,
                             independent:independent,markers:markers)
        feedback.effect = .documentSelection
        feedback.receipt=EditReceipt("No change in PDF selection. Use Text Selection on selectable text and keep the page uncovered.") {
            guard let text=verify.documentText(document), !text.isEmpty else { return false }
            let current=verify.digest(text)
            guard current != initial, verify.stillSelected() else { return false }
            if confirmed == nil { confirmed=current }
            return confirmed==current
        }
        // Keep only a digest. A later explicit Copy must be from this same
        // viewer, document and selection, with the regular grant and nonce.
        feedback.documentCopy={
            guard let confirmed, verify.stillSelected(), let text=verify.documentText(document),
                  text.utf8.count<=4096, verify.digest(text)==confirmed,verify.stillSelected() else { return nil }
            return text
        }
    }

    func gesture(_ e:AXUIElement,points:[CGPoint],clicks:Int)->Bool{
        sendGesture(e,points:points,clicks:clicks,button:false)
    }
    private func sendGesture(_ e:AXUIElement,points:[CGPoint],clicks:Int,button:Bool)->Bool{
        feedback.message = nil
        // Discover an explicit press only on a completed click. Standard controls
        // retain priority and drags can never activate a clickable parent.
        let inspectActions = independent && !button && points.count == 1
        guard kind(e) == (button ? .button : .canvas), let first=points.first,let last=points.last, points.count<=42,
              let hitTest=resolvedHit(first,inspectActions:inspectActions),same(e,hitTest.element) else {
            return reject("The content changed or is protected. Try clicking again.")
        }
        var selection:AXUIElement?
        // The hit leaf can lack a frame. A background AX press always needs
        // a verified frame on the actionable element containing the point.
        if points.count == 1 && independent {
            if let frame=AX.frame(e),!frame.contains(first) {
                return reject("This part of the app couldn’t be verified. Try another control.")
            }
            if let control = hitTest.explicitPress {
                guard stillSelected(), let current=resolvedHit(first,inspectActions:true),
                      same(current.element,e), let match=current.explicitPress, same(match,control),
                      valid(control), let frame=AX.frame(control), frame.contains(first) else {
                    return reject("The control changed. Try clicking again.")
                }
                let status = AXUIElementPerformAction(control,kAXPressAction as CFString)
                if status == .success { feedback.effect = .press; return true }
                guard Self.mayUsePointer(after:status) else {
                    return reject("The app didn’t confirm the press. Check the window before trying again.")
                }
                guard let currentHit=hit(first),same(currentHit,e) else {
                    return reject("The content changed. Try clicking again.")
                }
            }
        } else if independent, points.count>1, let doc=document(for:e) {
            guard let frame=AX.frame(doc), points.allSatisfy({frame.contains($0)}) else {
                return reject("Keep the drag inside the same PDF document.")
            }
            let deadline=ProcessInfo.processInfo.systemUptime+0.35
            for point in points.dropFirst() {
                guard ProcessInfo.processInfo.systemUptime<deadline, let leaf=hit(point),
                      let match=document(for:leaf),same(doc,match) else {
                    return reject("Select text on the same page, away from links and form controls.")
                }
            }
            selection=doc
        } else {
            guard let frame=AX.frame(e), points.allSatisfy({frame.contains($0)}),
                  let b=hit(last),same(e,b) else {
                return reject("Keep the drag inside the same control in the shared window.")
            }
        }
        let unavailable = "Twinpoint couldn’t address a pointer event to this Mac window."
        var events=[CGEvent]()
        let number=Int.random(in:1...32767)
        func add(_ type:NSEvent.EventType,_ point:CGPoint)->Bool{
            guard let event=WindowPointer.mouse(type,at:point,target:target,number:number,clicks:clicks) else{return false}
            events.append(event)
            return true
        }
        guard add(.leftMouseDown,first) else{return reject(unavailable)}
        for q in points.dropFirst(){if !add(.leftMouseDragged,q){return reject(unavailable)}}
        guard add(.leftMouseUp,last) else {return reject(unavailable)}
        feedback.effect = .pointer
        if let selection { observeSelection(selection) }
        #if OFFSCREEN_TEST
        if target.ownTypingFixture && selection != nil {
            feedback.fixtureEvents=events
            return true
        }
        #endif
        guard canPost(at:points) else{return false}
        for event in events { event.postToPid(target.pid) }
        return true
    }
}
