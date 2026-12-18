import Foundation

private final class TestVisitor {
    let client: GuestRoom
    var id = 0
    var code = ""
    var ended = false
    var grant = 0
    var frames = [Int:Int]()
    var feedback = ""
    var ack = true
    init(_ ticket: Invitation, _ name: String) {
        let client = GuestRoom(invite:ticket,name:name,nativeWindows:true)
        self.client = client
        client.sendUI = { [weak self] m in
            switch m.str("t") {
            case "self": self?.id = m.num("id")
            case "waiting": self?.code = m.str("code")
            case "access": self?.grant = m.num("grant")
            case "feedback": self?.feedback = m.str("message")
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
    room.sendUI = { m in if m.str("t") == "room" { requests = m["requests"] as? [Message] ?? [] } }
    hub.onInput = { surface, id, _ in actions[surface] = id; return nil }
    hub.onPoint = { surface,member,_ in pointerWindows[member.id] = surface }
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
        let visitor = TestVisitor(room.invitation!,"Member \(i)")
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
    hub.onInput = { _,_,_ in explanation }
    sam.click(2)
    await waitFor("Host and guest receive the same specific explanation for refused input") {
        hub.status(sam.id)?.lastRejection == explanation && sam.feedback == explanation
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
    require(pointerWindows[alex.id] == nil && hub.status(alex.id) == nil,"Guest removal clears its marker and counters")
    hub.revokeAll()
    await waitFor("Revoke All reaches remaining guest") { sam.grant == 3 && !hub.controls(sam.id) }
    room.stop()
    await waitFor("Ending session disconnects every participant") { guests.allSatisfy { $0.ended } }
}
