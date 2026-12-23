import Foundation

private final class TestVisitor {
    let client: GuestRoom
    var id = 0
    var code = ""
    var ended = false
    var grant = 0
    var frames = [Int:Int]()
    var selection:Message?
    var feedback = ""
    var issue:InputIssue?
    var ack = true
    init(_ ticket: Invitation, _ name: String, offer:Bool = true) {
        let client = GuestRoom(invite:ticket,name:name,nativeWindows:true,offersShareBack:offer)
        self.client = client
        client.sendUI = { [weak self] m in
            switch m.str("t") {
            case "self": self?.id = m.num("id")
            case "waiting": self?.code = m.str("code")
            case "access": self?.grant = m.num("grant")
            case "selection": self?.selection=m
            case "feedback": self?.feedback = m.str("message"); self?.issue=InputIssue(rawValue:m.str("issue"))
            default: break
            }
        }
        client.onImage = { [weak self] data in
            guard let self, let packet = ImagePacket(data) else { return }
            self.frames[packet.surface] = packet.number
            if self.ack {
                self.client.event(["t":"seen","s":packet.surface,"v":packet.version,"n":packet.number])
            }
        }
        client.onEnd = { [weak self] _ in self?.ended = true }
        client.start()
    }
    func click(_ id: Int, claim: Int = 0) {
        client.event(["t":"action","op":"down","s":id,"v":1,"grant":grant,"n":frames[id] ?? 0,
                      "x":0.42,"y":0.65,"who":claim,"user":claim])
    }
}

@MainActor func peopleChecks() async throws {
    let room = try HostRoom(ip:"127.0.0.1",name:"Host",nativeWindows:true)
    let hub = WindowHub(room)
    var requests = [Message]()
    var actions = [Int:Int]()
    var pointerWindows = [Int:Int]()
    var clicks = [Int:Int]()
    var owners = Set<Int>()
    var reverse = [Int:Int]()
    var descriptors = [Int:Surface]()
    room.onShareBack = { owners.insert($0.id) }
    room.onShareBackEnd = { id in owners.remove(id) }
    room.onSharedPacket = { owner, m in
        if m.str("t") == "surface" { descriptors[owner] = Surface.parse(m) }
    }
    room.onSharedImage = { owner,data in reverse[owner] = ImagePacket(data)?.surface }
    room.sendUI = { m in if m.str("t") == "room" { requests = m["requests"] as? [Message] ?? [] } }
    hub.onInput = { surface, id, _ in actions[surface] = id; return InputResult() }
    hub.onPoint = { surface,member,_ in pointerWindows[member.id] = surface }
    hub.onClick = { surface,member,_ in clicks[member.id]=surface }
    hub.onClearPointer = { surface,id in
        if pointerWindows[id] == surface { pointerWindows[id] = nil }
    }
    room.start()
    defer { room.stop() }
    await waitFor("Private Mac-only TLS listener") { room.invitation != nil }
    let original = room.invitation!
    for n in 1...Surface.limit {
        let surface = hub.register(title:"Example \(n)",size:CGSize(width:300,height:180),interactive:true)!
        hub.picture(surface,jpeg:Data(repeating:9,count:512))
    }
    require(hub.register(title:"Too many",size:CGSize(width:300,height:180),interactive:true) == nil,"Bounded window count")
    var guests = [TestVisitor]()
    for i in 1...5 {
        let visitor = TestVisitor(room.invitation!,"Member \(i)",offer:i != 5)
        if i == 5 { visitor.ack = false }
        guests.append(visitor)
        await waitFor("Admission \(i) waits for host") { !visitor.code.isEmpty && requests.first?.str("code") == visitor.code }
        require(visitor.frames.isEmpty,"No pre-admission pixels")
        room.admit(requests[0].num("id"))
        await waitFor("Guest \(i) receives all six static windows") { visitor.frames.count == Surface.limit && visitor.grant > 0 }
        if i == 1 {
            let duplicate = TestVisitor(original,"Duplicate")
            await waitFor("Consumed local invitation cannot be used twice") { duplicate.ended }
        }
    }
    require(room.members.count == 6,"Six-person native session")
    require(owners.count == 4 && !guests[4].client.shareBack && !owners.contains(guests[4].id),
            "One-way v4 clients keep receiving windows without reverse publishing")
    let privateInfo = Surface(id:88,version:1,title:"Private",size:CGSize(width:500,height:300),interactive:true,
                            icon:Data(repeating:68,count:65_536).base64EncodedString())
    var spoof = privateInfo.packet
    spoof["who"] = guests[1].id
    guests[4].client.event(["t":"surface","s":90,"v":1,"width":400,"height":200,"title":"Legacy"])
    guests[0].client.sendSharedWindow(json(spoof)!)
    guests[0].client.sendSharedWindow(ImagePacket(surface:privateInfo,number:1,jpeg:Data(repeating:55,count:340_000))!.bytes)
    await waitFor("Return metadata, artwork and binary images use the authenticated sender") {
        descriptors[guests[0].id] == privateInfo && reverse[guests[0].id] == 88
    }
    require(descriptors.count == 1 && reverse.count == 1 && !guests.contains(where: { $0.frames[88] != nil }),
            "Guest images never cross over to the other guests")
    for key in 1...Surface.limit {
        for n in 2...8 { hub.picture(key,jpeg:Data(repeating:UInt8(n),count:4096)) }
    }
    await waitFor("Four responsive guests receive fresh images while a fifth stalls") {
        guests.prefix(4).allSatisfy { $0.frames.count == 6 && $0.frames.values.allSatisfy { $0 == 8 } }
    }
    require(guests[4].frames.values.allSatisfy { $0 == 1 },"One outstanding image per window on slow peer")
    let alex = guests[0], sam = guests[1], viewer = guests[2]
    hub.setAccess(alex.id,allowed:true)
    hub.setAccess(sam.id,allowed:true)
    await waitFor("Two independent access grants") { alex.grant == 2 && sam.grant == 2 }
    alex.click(1,claim:sam.id)
    sam.click(2,claim:alex.id)
    viewer.click(3,claim:sam.id)
    viewer.client.event(["t":"allow","id":viewer.id,"active":true])
    viewer.client.event(["t":"retire","s":2,"v":1])
    await waitFor("Simultaneous input is bound to the authenticated connection") {
        actions[1] == alex.id && actions[2] == sam.id
    }
    require(actions[3] == nil && !hub.controls(viewer.id) && hub.surfaces.count == 6,"View-only peers cannot escalate or stop sharing")
    await waitFor("View-only pointer reaches host independently of an edit rejection") {
        pointerWindows[viewer.id] == 3 && hub.status(viewer.id)?.lastRejection == "View only"
    }
    require(clicks == [alex.id:1,sam.id:2],"Only admitted clicks pulse on the owner’s copy")
    let alexActions = hub.status(alex.id)?.actions ?? 0
    let alexPoints = hub.status(alex.id)?.pointers ?? 0
    for _ in 0..<160 {
        alex.client.event(["t":"pointer","s":1,"v":1,"x":0.44,"y":0.63])
    }
    alex.click(4)
    await waitFor("Pointer traffic does not revoke interaction or consume the action budget") {
        actions[4] == alex.id && hub.controls(alex.id)
    }
    require(hub.status(alex.id)?.actions == alexActions+1 && (hub.status(alex.id)?.pointers ?? 0) > alexPoints+1 &&
            hub.status(alex.id)?.accepted == 2, "Host counts pointer delivery separately from successful actions")
    alex.client.event(["t":"action","op":"down","s":4,"v":1,"n":999,"grant":alex.grant,"x":0.8,"y":0.6])
    await waitFor("An invalid picture rejects input without hiding the guest marker") {
        hub.status(alex.id)?.lastRejection != nil && pointerWindows[alex.id] == 4
    }
    require(hub.status(alex.id)?.accepted == 2,"A rejected input is never counted as delivered")
    let explanation = "The shared window is covered."
    hub.onInput = { _,_,_ in InputResult(explanation,issue:.window) }
    sam.click(2)
    await waitFor("Host and guest receive the same specific explanation for refused input") {
        hub.status(sam.id)?.lastRejection == explanation && sam.feedback == explanation && sam.issue == .window
    }
    viewer.client.event(["t":"gone","s":3,"v":1])
    await waitFor("Leaving the window clears only that pointer") {
        pointerWindows[viewer.id] == nil && pointerWindows[alex.id] == 4
    }
    hub.resize(2,to:CGSize(width:480,height:360))
    require(pointerWindows[sam.id] == nil && pointerWindows[alex.id] == 4,"Resizing removes only affected markers")
    room.remove(alex.id)
    await waitFor("Removing a participant revokes just their grant") {
        alex.ended && !hub.controls(alex.id) && hub.controls(sam.id) && room.members.count == 5
    }
    require(pointerWindows[alex.id] == nil && hub.status(alex.id) == nil && !owners.contains(alex.id),
            "Guest removal clears its marker, return receiver and counters")
    hub.revokeAll()
    await waitFor("Revoke All reaches remaining guest") { sam.grant == 3 && !hub.controls(sam.id) }
    room.stop()
    await waitFor("Ending session disconnects every participant") { guests.allSatisfy { $0.ended } }
}

@MainActor func receiptChecks() async throws {
    let room = try HostRoom(ip:"127.0.0.1",name:"Owner",nativeWindows:true)
    let hub = WindowHub(room)
    var requests=[Message]()
    room.sendUI = { m in if let list = m["requests"] as? [Message] { requests=list } }
    room.start()
    defer { room.stop() }
    await waitFor("Receipt test has a private listener") { room.invitation != nil }
    let client = TestVisitor(room.invitation!,"Editor")
    await waitFor("Receipt test guest ready for admission") { !requests.isEmpty }
    room.admit(requests[0].num("id"))
    let s=hub.register(title:"Slow field",size:CGSize(width:240,height:180),interactive:true)!
    hub.picture(s,jpeg:Data(repeating:8,count:200))
    await waitFor("Receipt test picture arrives") { client.frames[s] == 1 && client.id > 0 }
    hub.setAccess(client.id,allowed:true)
    await waitFor("Receipt test grant arrives") { client.grant == 2 }
    var ready=false, applied = 0, began = 0
    hub.onInput = { _,_,event in
        if case .down = event {
            began += 1
            return InputResult(receipt:EditReceipt("Test field did not respond"){ready})
        }
        applied += 1
        return InputResult()
    }
    func sendPair() {
        client.click(s)
        client.client.event(["t":"action","op":"key","s":s,"v":1,"n":1,"grant":client.grant,"text":"X"])
    }
    sendPair()
    await waitFor("A pending write holds further input") { hub.status(client.id)?.actions == 2 && began == 1 }
    require(applied == 0 && hub.status(client.id)?.accepted == 0,"A successful AX call alone does not count as confirmed")
    hub.setAccess(client.id,allowed:false)
    ready=true
    await waitFor("Revoked before the field confirmed") { client.grant == 3 }
    try await Task.sleep(for:.milliseconds(80))
    require(applied == 0 && hub.status(client.id)?.accepted == 0,"Revoked queued input cannot run late")
    ready=false
    hub.setAccess(client.id,allowed:true)
    await waitFor("Owner re-authorized the test editor") { client.grant == 4 }
    sendPair()
    await waitFor("Missing field confirmation produces feedback") { client.feedback == "Test field did not respond" }
    require(applied == 0 && began == 2,"A timeout cannot replay a write or apply its queued characters")
    sendPair()
    await waitFor("A fresh click starts a new confirmation") { began == 3 }
    ready=true
    await waitFor("Confirmed input runs once and only once") { applied == 1 && hub.status(client.id)?.accepted == 2 }
    ready=false
    sendPair()
    await waitFor("A fourth receipt is pending") { began == 4 && hub.status(client.id)?.actions == 8 }
    hub.resize(s,to:CGSize(width:320,height:210))
    ready=true
    try await Task.sleep(for:.milliseconds(100))
    require(applied == 1,"Geometry changes cancel both the receipt and buffered text")
}

// Use a real connection. Hold focus and selection acknowledgements separately
// so a fast copy can arrive between them, as on a busy browser renderer.
@MainActor func delayedSelectionChecks() async throws {
    let room=try HostRoom(ip:"127.0.0.1",name:"Owner",nativeWindows:true)
    let hub=WindowHub(room)
    var requests=[Message]()
    room.sendUI={ if let list=$0["requests"] as? [Message] { requests=list } }
    room.start()
    defer { room.stop() }
    await waitFor("Delayed selection listener") { room.invitation != nil }
    let client=TestVisitor(room.invitation!,"Editor")
    await waitFor("Delayed selection admission") { !requests.isEmpty }
    room.admit(requests[0].num("id"))
    let s=hub.register(title:"Web field",size:CGSize(width:400,height:240),interactive:true)!
    hub.picture(s,jpeg:Data(repeating:9,count:220))
    await waitFor("Delayed selection image") { client.frames[s] == 1 && client.id > 0 }
    hub.setAccess(client.id,allowed:true)
    await waitFor("Delayed selection grant") { client.grant == 2 }
    var focused=false, selected=false
    var events=[String]()
    hub.onInput={ _,_,input in
        switch input {
        case .down:
            events.append("down")
            return InputResult(receipt:EditReceipt("No focus"){focused})
        case .drag(let p): events.append(p.x == 0.75 ? "last drag":"old drag")
        case .up:
            events.append("up")
            return InputResult(receipt:EditReceipt("No selection"){selected})
        case .text(let text): events.append(text)
        default: events.append("unexpected")
        }
        return InputResult()
    }
    hub.onCopy={ _,_ in events.append("copy"); return "chosen" }
    let nonce=String(repeating:"x",count:24)
    func send(_ op:String, _ data:Message=[:]) {
        var m:Message=["t":"action","op":op,"s":s,"v":1,"n":1,"grant":client.grant]
        for (k,v) in data { m[k]=v }
        client.client.event(m)
    }
    client.click(s)
    for i in 1...45 { send("drag",["x":Double(i)/60,"y":0.65]) }
    send("up",["x":0.81,"y":0.65])
    send("copy",["nonce":nonce])
    for c in "abc" { send("key",["text":String(c)]) }
    await waitFor("All 51 actions arrived before focus confirmation") { hub.status(client.id)?.actions == 51 }
    require(events==["down"] && hub.status(client.id)?.coalesced==44,"Motion pressure preserves the last position and all commands")
    focused=true
    await waitFor("Release follows the newest drag once") { events==["down","last drag","up"] }
    require(client.selection == nil,"No premature read of a pending selection")
    selected=true
    await waitFor("Pending copy sees the confirmed selection before later typing") {
        events==["down","last drag","up","copy","a","b","c"] &&
        client.selection?.str("text")=="chosen" && client.selection?.str("nonce")==nonce
    }
    require(hub.status(client.id)?.accepted==7,"Intermediate drag samples never inflate the acceptance count")
    focused=false
    client.click(s)
    send("copy",["nonce":nonce])
    send("key",["text":"X"])
    send("reset")
    await waitFor("Blur reached the owner") { hub.status(client.id)?.actions == 54 && events.count==8 }
    try await Task.sleep(for:.milliseconds(60))
    focused=true
    try await Task.sleep(for:.milliseconds(90))
    require(events.count==8 && events.last=="down","Blur cancels both delayed copy and typing")

    // A quick click in a second field of the same window must not discard
    // the last letters of the first while its renderer confirms focus.
    focused=false
    events.removeAll()
    client.click(s)
    send("up",["x":0.6,"y":0.6])
    for c in "ok" { send("key",["text":String(c)]) }
    send("down",["x":0.25,"y":0.38])
    send("up",["x":0.25,"y":0.38])
    send("key",["text":"Z"])
    await waitFor("A second field click arrived while the first was pending") { hub.status(client.id)?.actions==61 }
    require(events==["down"],"A fast click in the same window waits for preceding edits")
    focused=true
    await waitFor("Typing and clicking a second field stay in wire order") {
        events==["down","up","o","k","down","up","Z"]
    }
}
