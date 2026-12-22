import ApplicationServices

@MainActor func backgroundChecks() {
    func permit(_ front:Bool,_ focused:Bool?,_ main:Bool,_ visible:Bool,_ native:Bool=true) -> Bool {
        MacWindow.permitsPointer(independent:native,front:front,focused:focused,main:main,exposed:visible)
    }
    require(permit(false,true,true,true) && permit(false,nil,true,true),
            "An inactive app's own exposed main window can receive addressed gestures")
    require(!permit(false,false,true,true) && !permit(false,nil,false,true) && !permit(true,false,true,true),
            "Never substitute a different focus or an unverified main window")
    require(!permit(false,true,true,false) && !permit(true,true,true,false) && !permit(false,true,true,true,false),
            "Covered points and legacy inactive windows cannot receive pointer events")
    require(ControlHint.classify("org.whispersystems.signal-desktop",interactive:true,electron:false) == .web &&
            ControlHint.classify("studio.coset.editor",interactive:true,electron:false) == nil &&
            ControlHint.classify("com.apple.Preview",interactive:true,electron:false) == .preview &&
            ControlHint.classify("com.apple.Terminal",interactive:false,electron:false) == .restricted,
            "Explain web editors, document selection and restricted apps separately")
    let hinted=Surface(id:2,version:1,title:"Example",size:CGSize(width:300,height:500),interactive:true,hint:.web)
    var wire=hinted.packet
    require(Surface.parse(wire)==hinted,"Compatibility tips use a fixed wire enum")
    wire["hint"]="private input"
    require(Surface.parse(wire)?.hint == nil,"No arbitrary peer-supplied compatibility text")
    var totals=InteractionTotals()
    totals.warning("permission")
    require(totals.lastIssue == .permission,"The viewer retains the reason after a notice fades")
    totals.warning("a peer-controlled string")
    require(totals.lastIssue == nil && totals.warnings == 2,"Unknown refusal strings never reach a copied report")
    let web = "AXWebArea"
    let press = [kAXPressAction]
    let label = [kAXStaticTextRole,kAXGroupRole,web]
    require(MacWindow.webPressIndex(in:label) { $0 == 1 ? press : [] } == 1,
            "A web label can activate its explicitly pressable parent")
    require(MacWindow.webPressIndex(in:[kAXImageRole,kAXGroupRole,web]) { _ in press } == 0,
            "Use only the nearest explicit press action")
    require(MacWindow.webPressIndex(in:label) { _ in [kAXShowMenuAction] } == nil,
            "Other actions do not authorize a click")
    require(MacWindow.webPressIndex(in:label) { $0 == 0 ? nil : press } == nil,
            "An unreadable action list cannot redirect the click to a parent")
    require(MacWindow.webPressIndex(in:[kAXGroupRole]) { _ in press } == nil &&
            MacWindow.webPressIndex(in:[web]) { _ in press } == nil,
            "No inferred presses on native groups or entire web pages")
    for barrier in [kAXTextFieldRole,kAXTextAreaRole,kAXButtonRole,kAXSliderRole,
                    kAXScrollAreaRole,kAXToolbarRole,kAXMenuRole,kAXSheetRole] {
        require(MacWindow.webPressIndex(in:[barrier,kAXGroupRole,web]) { _ in press } == nil,
                "Do not cross \(barrier) to press another element")
    }
    let deep = [kAXStaticTextRole,kAXGroupRole,kAXGroupRole,kAXGroupRole,web]
    require(MacWindow.webPressIndex(in:deep) { $0 == 3 ? press : [] } == nil,
            "Do not search for actions on distant containers")
}
