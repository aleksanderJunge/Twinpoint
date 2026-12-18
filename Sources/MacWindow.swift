import AppKit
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
    static func value(_ e: AXUIElement, _ key: String) -> AXValue? {
        guard let result=get(e,key),CFGetTypeID(result)==AXValueGetTypeID() else{return nil}
        return (result as! AXValue)
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        var p=CGPoint.zero, s=CGSize.zero
        guard let pos=value(e,kAXPositionAttribute), let size=value(e,kAXSizeAttribute),
              AXValueGetValue(pos,.cgPoint,&p),AXValueGetValue(size,.cgSize,&s),
              p.x.isFinite,p.y.isFinite,s.width>0,s.height>0,s.width.isFinite,s.height.isFinite else{return nil}
        return CGRect(origin:p,size:s)
    }
    static func role(_ e:AXUIElement) -> String {get(e,kAXRoleAttribute) as? String ?? ""}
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

    // Background controls may act only through an exact accessibility window
    // and its own children. This check never activates or raises the app.
    func stillOpen() -> Bool {
        guard supportsInteraction, let running = NSRunningApplication(processIdentifier:pid),
              running.bundleIdentifier == bundle, !running.isTerminated, !running.isHidden,
              let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow,id) as? [[String:Any]],
              let one = windows.first, one[kCGWindowOwnerPID as String] as? Int32 == pid,
              one[kCGWindowNumber as String] as? UInt32 == id,
              one[kCGWindowIsOnscreen as String] as? Bool == true,
              one[kCGWindowLayer as String] as? Int == 0, Self.rect(one) == bounds else { return false }
        return true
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

    init?(_ target:WindowTarget,overlay:Int,preview:Int, independent: Bool = false, markers: Set<Int> = []) {
        guard AXIsProcessTrusted(),
              independent ? target.stillOpen() : target.validForInput(overlay:overlay,preview:preview) else{return nil}
        let app=AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.16)
        guard let window = independent ? Self.exactWindow(app,target) : Self.targetWindow(app),
            AX.owned(window,by:target.pid),
            AX.role(window)==kAXWindowRole, AX.get(window,kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
            AX.get(window,kAXMinimizedAttribute) as? Bool != true, AX.get(window,kAXModalAttribute) as? Bool != true,
            let frame=AX.frame(window),abs(frame.minX-target.bounds.minX)<=1,abs(frame.minY-target.bounds.minY)<=1,
            abs(frame.width-target.bounds.width)<=1, abs(frame.height-target.bounds.height)<=1 else{return nil}
        self.target=target;self.overlay=overlay;self.preview=preview
        self.app=app;self.window=window
        self.independent=independent;self.markers=markers
    }

    // Public AX APIs do not supply a stable CGWindowID. Never guess between
    // two documents with coincident bounds. Recheck the AX object on edit.
    private static func exactWindow(_ app: AXUIElement, _ target: WindowTarget) -> AXUIElement? {
        guard let all = AX.get(app,kAXWindowsAttribute) as? [AXUIElement], all.count <= 128 else { return nil }
        var match: AXUIElement?
        for candidate in all {
            if AX.get(candidate,kAXModalAttribute) as? Bool == true { return nil }
            guard let frame = AX.frame(candidate), abs(frame.minX-target.bounds.minX) <= 1,
                  abs(frame.minY-target.bounds.minY) <= 1, abs(frame.width-target.bounds.width) <= 1,
                  abs(frame.height-target.bounds.height) <= 1 else { continue }
            guard match == nil, AX.owned(candidate,by:target.pid) else { return nil }
            match = candidate
        }
        guard let window = match, let children = AX.get(window,kAXChildrenAttribute) as? [AXUIElement],
              children.count <= 256, !children.contains(where: { AX.role($0) == kAXSheetRole }) else { return nil }
        return window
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
    private func safe(_ e:AXUIElement)->Bool{
        let sub=AX.get(e,kAXSubroleAttribute) as? String ?? ""
        return ![kAXSecureTextFieldSubrole,kAXCloseButtonSubrole,kAXMinimizeButtonSubrole,
                 kAXZoomButtonSubrole,kAXFullScreenButtonSubrole].contains(sub)
            && (AX.get(e,"AXProtectedContent") as? Bool) != true
            && ![kAXSheetRole,kAXToolbarRole,kAXMenuRole,kAXMenuBarRole,kAXMenuItemRole,
                 kAXPopoverRole,"AXDialog"].contains(AX.role(e))
    }
    private func valid(_ e:AXUIElement)->Bool{
        guard AX.owned(e,by:target.pid),let parent=AX.element(e,kAXWindowAttribute),same(parent,window),
              safe(e),AX.get(e,kAXEnabledAttribute) as? Bool != false else{return false}
        return true
    }
    private func stillSelected()->Bool{
        if independent {
            guard AXIsProcessTrusted(), target.stillOpen(), let matching = Self.exactWindow(app,target) else { return false }
            return same(matching,window)
        }
        guard let active=Self.targetWindow(app),same(active,window),
              AXIsProcessTrusted() else{return false}
        return target.validForInput(overlay:overlay,preview:preview)
    }
    private func rawHit(_ point:CGPoint) -> AXUIElement? {
        var result:AXUIElement?
        guard bounds.insetBy(dx:5,dy:5).contains(point),point.y>=bounds.minY+36,
              AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&result) == .success,
              let hit=result,valid(hit) else{return nil}
        return hit
    }
    func hit(_ point:CGPoint)->AXUIElement?{
        guard let first=rawHit(point) else{return nil}
        var current=first
        var chosen:AXUIElement?
        for _ in 0..<32 {
            if same(current,window){return chosen ?? first}
            guard safe(current) else{return nil}
            if chosen==nil && [kAXButtonRole,kAXRadioButtonRole,kAXCheckBoxRole,kAXSliderRole,
                               kAXTextAreaRole,kAXTextFieldRole,kAXScrollBarRole,"AXLink"].contains(AX.role(current)){
                chosen=current
            }
            guard let parent=AX.element(current,kAXParentAttribute) else{return nil}
            current=parent
        }
        return nil
    }
    func kind(_ e:AXUIElement)->WidgetKind {
        guard valid(e) else{return .unavailable}
        switch AX.role(e){
        case kAXButtonRole,kAXCheckBoxRole,kAXRadioButtonRole,"AXLink":return .button
        case kAXTextFieldRole,kAXTextAreaRole:
            let editable=AX.writable(e,kAXSelectedTextAttribute) ||
                (AX.role(e)==kAXTextFieldRole && AX.writable(e,kAXValueAttribute))
            return editable ? .text:.unavailable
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
    func buttonOnly(_ p:CGPoint)->Bool{
        let point=CGPoint(x:bounds.minX+p.x*bounds.width,y:bounds.minY+p.y*bounds.height)
        guard let e=hit(point),[kAXButtonRole,kAXRadioButtonRole,kAXCheckBoxRole].contains(AX.role(e)) else{return false}
        return press(e)
    }
    func select(_ e:AXUIElement,from:CGPoint,to:CGPoint)->Bool{
        guard kind(e) == .text, let frame=AX.frame(e),frame.insetBy(dx:-2,dy:-2).contains(to),
              stillSelected() else{return false}
        let focused = AX.element(app,kAXFocusedWindowAttribute).map { same($0,window) } ?? false
        if from==to && (!independent || (focused && NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid))
             && AX.writable(e,kAXFocusedAttribute) { AX.put(e,kAXFocusedAttribute,kCFBooleanTrue) }
        guard let origin=AX.rangeAt(e,from)?.location, let end=AX.rangeAt(e,to)?.location else{
            // Fields without point lookup can still be edited at the end.
            guard from==to,let count=(AX.get(e,kAXNumberOfCharactersAttribute) as? Int)
                    ?? (AX.get(e,kAXValueAttribute) as? String)?.utf16.count,
                  (0...1_000_000).contains(count),stillSelected(),valid(e) else{return false}
            return AX.setSelection(e,NSRange(location:count,length:0))
        }
        return AX.setSelection(e,NSRange(location:min(origin,end),length:abs(end-origin)))
    }
    func selection(_ e:AXUIElement) -> String? {
        guard kind(e) == .text, let frame = AX.frame(e), bounds.intersects(frame),
              stillSelected(), let range = AX.range(AX.get(e,kAXSelectedTextRangeAttribute)),
              range.length > 0, range.length <= 4096,
              let value = AX.get(e,kAXSelectedTextAttribute) as? String, value.utf16.count == range.length,
              valid(e), stillSelected() else { return nil }
        return value
    }
    func edit(_ e:AXUIElement,input:WindowInput)->Bool{
        guard kind(e) == .text,let visible=AX.frame(e),visible.intersects(bounds),
              let current=AX.range(AX.get(e,kAXSelectedTextRangeAttribute)),
              let value=AX.get(e,kAXValueAttribute) as? String,
              let edit=TextChange.plan(input,selected:current,in:value,multiline:AX.role(e)==kAXTextAreaRole),
              stillSelected(),valid(e) else{return false}
        if edit.selection != current && !AX.setSelection(e,edit.selection){return false}
        guard let text=edit.insert else{return true}
        if AX.writable(e,kAXSelectedTextAttribute){return AX.put(e,kAXSelectedTextAttribute,text as CFString)}
        // A few single-line controls expose an editable value and a selection
        // but not AXSelectedText. Refuse to overwrite any concurrent change.
        guard AX.role(e)==kAXTextFieldRole, value.utf16.count<=4096,
              AX.writable(e,kAXValueAttribute), valid(e), stillSelected(),
              (AX.get(e,kAXValueAttribute) as? String)==value,
              AX.range(AX.get(e,kAXSelectedTextRangeAttribute))==edit.selection else{return false}
        let changed=(value as NSString).replacingCharacters(in:edit.selection,with:text)
        guard AX.put(e,kAXValueAttribute,changed as CFString) else{return false}
        return AX.setSelection(e,NSRange(location:edit.selection.location+text.utf16.count,length:0))
    }
    func adjust(_ e:AXUIElement,to point:CGPoint)->Bool{
        guard kind(e) == .slider, let frame=AX.frame(e), let min=AX.get(e,kAXMinValueAttribute) as? Double,
              let max=AX.get(e,kAXMaxValueAttribute) as? Double, max>min, min.isFinite, max.isFinite,
              bounds.intersects(frame),stillSelected() else{return false}
        let vertical=(AX.get(e,kAXOrientationAttribute) as? String)==kAXVerticalOrientationValue || frame.height>frame.width
        var ratio=vertical ? (point.y-frame.minY)/frame.height : (point.x-frame.minX)/frame.width
        if vertical && AX.role(e)==kAXSliderRole {ratio=1-ratio}
        let value=min+(max-min)*Swift.max(0,Swift.min(1,ratio))
        return value.isFinite && AX.put(e,kAXValueAttribute,NSNumber(value:value))
    }
    func scroll(_ e:AXUIElement,at point:CGPoint,amount:Int)->Bool{
        guard valid(e),stillSelected() else{return false}
        var item=e
        for _ in 0..<18 {
            if same(item,window){break}
            if let bar=AX.element(item,kAXVerticalScrollBarAttribute), valid(bar),AX.role(bar)==kAXScrollBarRole,
               let value=AX.get(bar,kAXValueAttribute) as? Double,value.isFinite,AX.writable(bar,kAXValueAttribute) {
                return AX.put(bar,kAXValueAttribute,NSNumber(value:max(0,min(1,value+0.055*Double(amount)))))
            }
            guard let parent=AX.element(item,kAXParentAttribute) else{break}
            item=parent
        }
        guard canPost(),let ev=CGEvent(scrollWheelEvent2Source:CGEventSource(stateID:.privateState),
            units:.pixel,wheelCount:1,wheel1:Int32(-amount*55),wheel2:0,wheel3:0) else{return false}
        ev.location=point
        bind(ev)
        ev.postToPid(target.pid)
        return true
    }

    // There is no desktop event tap and no warp of the host cursor. Only
    // pointer gestures on a verified, unobscured frontmost app may use
    // process-directed events. Keys and modifiers never use this path.
    private func canPost()->Bool {
        guard let focused=AX.element(app,kAXFocusedWindowAttribute), same(focused,window) else {return false}
        return CGPreflightPostEventAccess() && stillSelected() && target.unobstructed(overlay:overlay,ignoring:markers)
    }
    private func bind(_ e:CGEvent){
        e.flags=[]
        e.setIntegerValueField(.mouseEventWindowUnderMousePointer,value:Int64(target.id))
        e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,value:Int64(target.id))
    }
    func gesture(_ e:AXUIElement,points:[CGPoint],clicks:Int)->Bool{
        guard kind(e) == .canvas, let first=points.first,let last=points.last, points.count<=42,
              let frame=AX.frame(e),points.allSatisfy({frame.contains($0)}),canPost(),
              let a=hit(first),let b=hit(last),same(e,a),same(e,b),
              let source=CGEventSource(stateID:.privateState) else{return false}
        var events=[CGEvent]()
        let number=Int64.random(in:1...32767)
        func add(_ type:CGEventType,_ point:CGPoint)->Bool{
            guard let event=CGEvent(mouseEventSource:source,mouseType:type,mouseCursorPosition:point,mouseButton:.left) else{return false}
            bind(event)
            event.setIntegerValueField(.mouseEventClickState,value:Int64(clicks))
            event.setIntegerValueField(.mouseEventNumber,value:number)
            events.append(event)
            return true
        }
        guard add(.leftMouseDown,first) else{return false}
        for q in points.dropFirst(){if !add(.leftMouseDragged,q){return false}}
        guard add(.leftMouseUp,last),canPost() else{return false}
        for event in events {event.postToPid(target.pid)}
        return true
    }
}
