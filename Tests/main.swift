import Foundation
import Network

var assertions = 0
func check(_ condition: @autoclosure () -> Bool, _ label: String, line: Int = #line) {
    assertions += 1
    if !condition() {
        print("FAIL line \(line) — \(label)")
        exit(1)
    }
}
func wait(_ label: String, timeout: Double = 5, _ condition: () -> Bool) {
    let end = Date().addingTimeInterval(timeout)
    while !condition(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.012)) }
    check(condition(), label)
}

func stateTests() {
    let a = Member(id: 0, name: "Host", color: 0)
    let b = Member(id: 8, name: "Guest", color: 1)
    let board = Board()
    func cmd(_ who: Member, _ t: String, _ key: Int, _ x: Double, _ y: Double, _ time: Double = 100) {
        board.event(["t": t, "id": key, "x": x, "y": y, "epoch": board.epoch], from: who, now: time)
    }
    func note(_ id: Int) -> Note { board.notes.first { $0.id == id }! }
    cmd(a, "begin", 1, 0, 0)
    cmd(b, "begin", 2, 0, 0)
    cmd(a, "move", 1, 0.39, 0.7)
    cmd(b, "move", 2, 0.8, 0.5)
    check(note(1).x == 0.39 && note(2).x == 0.8, "independent owners")
    cmd(b, "begin", 1, 0, 0)
    cmd(b, "end", 1, 0.1, 0.1)
    check(note(1).x == 0.39 && note(1).owner == a.id, "same card locked")
    cmd(a, "move", 1, .infinity, 0)
    check(note(1).x == 0.39, "invalid coordinate")
    board.removePeer(b.id)
    check(note(2).owner == -1, "disconnect releases card")
    board.expire(106)
    check(note(1).owner == -1, "abandoned drag expires")
    for person in [a,b] {
        board.event(["t": "ink", "start": true, "epoch": 1, "p": [[0.5, 0.7]]], from: person)
    }
    board.event(["t": "ink", "epoch": 1, "p": [[1.0, 0.4]]], from: a)
    check(board.ink.count == 3 && board.ink.lines.first?.points.count == 2, "interleaved ink")
    board.event(["t": "undo", "epoch": 1], from: b)
    board.event(["t": "clearInk", "epoch": 1], from: b)
    board.event(["t": "blank", "epoch": 1], from: b)
    check(board.ink.count == 2 && board.notes.count == 2, "guest privileges")
    board.switchSurface("Test window")
    check(board.ink.count == 0 && board.sharing, "separate surface")
    board.event(["t": "ink", "start": true, "epoch": 1, "p": [[0.6, 0.2]]], from: b)
    check(board.ink.count == 0, "stale epoch")
    board.switchSurface("")
    check(board.ink.count == 2 && !board.sharing, "board restored")
    board.event(["t": "edit", "epoch": 3, "id": 2, "rev": 0, "text": "new", "tint": 3], from: b)
    board.event(["t": "edit", "epoch": 3, "id": 2, "rev": 0, "text": "old", "tint": 2], from: a)
    check(note(2).text == "new" && note(2).rev == 1, "optimistic revision")
    check(clean(" a\u{202e}\u{0}b\nc ", limit: 24) == "abc", "restricted names")
    let inv = Invitation(ip: "127.0.0.1", port: 5060, pin: randomBytes(32).token, secret: randomBytes(24).token)
    check(Invitation(inv.text) == inv, "invite round trip")
    for ip in ["1.1.1.1","192.168.022.2","10.2.3.256","10.2.3.4.example","localhost","100.128.1.1","172.32.0.1","0.0.0.0"] {
        check(Invitation(inv.text.replacingOccurrences(of: inv.ip, with: ip)) == nil, "deny \(ip)")
    }
    for ip in ["10.0.0.2","192.168.1.2","100.64.22.1","172.31.0.15","169.254.77.1"] {
        check(Invitation.allowed(ip), "allow \(ip)")
    }
    check(Invitation(inv.text + "/extra") == nil, "invite format")
    check(WindowInput.parse(["op":"key","k":"Cmd+Q"]) == nil, "no arbitrary shortcuts")
    check(WindowInput.parse(["op":"key","text":"\n"]) == nil, "no control chars")
    check(WindowInput.parse(["op":"down","x":1.08,"y":0]) == nil, "no out-of-window coordinates")
    check(WindowInput.parse(["op":"wheel","x":0.4,"y":0.3,"dir":0]) == nil, "explicit scroll direction")
    check(WindowInput.parse(["op":"key","text":"abc"]) == nil, "one character per edit")
    if case .down(let point,let word) = WindowInput.parse(["op":"down","x":0.2,"y":0.6,"word":true]) {
        check(point == CGPoint(x:0.2,y:0.6) && word,"word selection follows only a mouse down")
    } else { check(false,"double click parser") }
    if case .down(_,let word) = WindowInput.parse(["op":"down","x":0.1,"y":0.5]) {
        check(!word,"older peers keep ordinary single clicks")
    } else { check(false,"single click parser") }
    func hit(_ x:CGFloat,_ y:CGFloat,_ range:NSRange?=nil)->Int? {
        TextGeometry.insertion(at:CGPoint(x:x,y:y),hit:range,in:"abc\ndef") { pos in
            let offset=pos.location
            let row=offset<4 ? 0:1
            return CGRect(x:(offset%4)*10,y:row*17,width:10,height:17)
        }
    }
    check(hit(2,6,NSRange(location:0,length:1)) == 0 && hit(9,6,NSRange(location:0,length:1)) == 1,
          "left and right halves of a glyph differ")
    check(hit(235,6,NSRange(location:0,length:0)) == 3 && hit(235,23,NSRange(location:0,length:0)) == 7,
          "blank space to the right lands at each line end")
    check(hit(220,5,NSRange(location:0,length:1)) == 3,"ignore a false first glyph at a search field's far edge")
    check(hit(-2,18) == 4 && hit(280,88) == 7,"beginning of the second line and below the text")
    check(hit(27,6,NSRange(location:Int.max,length:Int.max)) == 3,"bad accessibility ranges cannot wrap")
    check(TextGeometry.insertion(at:.zero,hit:nil,in:"") { _ in nil } == 0,"empty field insertion")
    check(TextGeometry.insertion(at:CGPoint(x:15,y:0),hit:NSRange(location:1,length:1),in:"🌊") {
        $0 == NSRange(location:0,length:2) ? CGRect(x:0,y:0,width:20,height:12):nil
    } == 2,"selection stays on whole emoji boundaries")
    check(TextGeometry.word(at:1,in:"Café news") == NSRange(location:0,length:4) &&
          TextGeometry.word(at:8,in:"Café news") == NSRange(location:5,length:4),
          "double click selects a Unicode word")
    check(TextGeometry.word(at:0,in:"👩🏽‍💻 test")?.length == "👩🏽‍💻".utf16.count,"double click keeps joined emoji intact")
    check(TextGeometry.word(at:-1,in:"abc") == nil && TextGeometry.word(at:Int.max,in:"abc") == nil,
          "refuse an invalid word offset")
    var probes=0
    let last=TextGeometry.insertion(at:CGPoint(x:1_000_001,y:3),hit:nil,in:String(repeating:"a",count:1_000_000)) { r in
        probes += 1
        return CGRect(x:r.location,y:0,width:1,height:10)
    }
    check(last == 1_000_000 && probes<=21,"glyph search is bounded even on a long line")
    let emoji = TextChange.plan(.edit(.back,extend:false),selected:NSRange(location:3,length:0),in:"a🌿",multiline:false)
    check(emoji?.selection == NSRange(location:1,length:2) && emoji?.insert == "", "backspace preserves composed characters")
    check(TextChange.plan(.edit(.newline,extend:false),selected:NSRange(location:0,length:0),in:"",multiline:false) == nil,"single line return blocked")
    check(TextChange.plan(.text("a"),selected:NSRange(location:Int.max,length:1),in:"b",multiline:false) == nil,"bad range ignored")
    let spaces=WebSpaces().replacing(NSRange(location:3,length:0),with:" ")
    let observed="A\u{a0}b\u{a0}"
    check(spaces.plain(observed) == "A\u{a0}b " && spaces.plain("A b\u{a0}") != "A\u{a0}b ",
          "Only a space the guest entered can match a web nonbreaking space")
    let shifted=spaces.confirmed(in:observed).replacing(NSRange(location:2,length:1),with:"🌊")
    check(shifted.plain("A\u{a0}🌊\u{a0}")=="A\u{a0}🌊 ","Space positions account for UTF-16 replacement lengths")
    check(shifted.replacing(NSRange(location:0,length:5),with:"a\u{a0}b").isEmpty,
          "Replacing a selection clears its old spaces and preserves explicit nonbreaking spaces")
    let plainPair=WebSpaces().replacing(NSRange(location:1,length:0),with:"  ")
    check(plainPair.forDisplay("a  b")=="a  b","Plain inputs keep ordinary repeated spaces")
    let pair=plainPair.confirmed(in:"a \u{a0}")
    check(pair.forDisplay("a  b")=="a \u{a0}b" && pair.plain(pair.forDisplay("a  b"))=="a  b",
          "HTML double spaces round trip without changing user text elsewhere")
    let backward=TextChange.plan(.edit(.left,extend:true),selected:NSRange(location:0,length:1),in:"a🌊",
                                 multiline:false,fixedEnd:0)
    let forward=TextChange.plan(.edit(.right,extend:true),selected:NSRange(location:0,length:3),in:"a🌊",
                                multiline:false,fixedEnd:3)
    check(backward?.selection == NSRange(location:0,length:0) && forward?.selection == NSRange(location:1,length:2),
          "Reversing Shift-selection keeps the fixed end and grapheme boundaries")
    check((try? HostRoom(ip:"10.0.0.1",name:"Host",online:true)) == nil,"internet rooms require local TLS")
}

final class TestPeer {
    let guest: GuestRoom
    var packets = [Message]()
    var stopped = false
    func last(_ t: String) -> Message? { packets.last { $0.str("t") == t } }
    var id: Int { last("self")?.num("id") ?? -1 }
    func card(_ id: Int) -> Message? {
        packets.compactMap { $0["note"] as? Message }.last { $0.num("id") == id }
    }
    init(_ name: String, _ invite: Invitation) {
        guest = GuestRoom(invite: invite, name: name)
        guest.sendUI = { [weak self] m in self?.packets.append(m) }
        guest.onEnd = { [weak self] _ in self?.stopped = true }
        guest.start()
    }
    func send(_ t: String, _ params: Message = [:]) {
        var m = params
        m["t"] = t
        m["epoch"] = last("state")?.num("epoch") ?? 1
        guest.event(m)
    }
}

func linkTests() throws {
    let host = try HostRoom(ip: "127.0.0.1", name: "Local")
    defer { host.stop() }
    var pending = [Message]()
    var presses = 0
    host.sendUI = { m in if let list = m["requests"] as? [Message] { pending = list } }
    host.onProblem = { reason in print(reason); exit(1) }
    host.onPress = { _ in presses += 1; return nil }
    host.start()
    wait("listener ready") { host.invitation != nil }
    let invitation = host.invitation!
    let bad = TestPeer("Wrong pin", Invitation(ip: invitation.ip, port: invitation.port, pin: randomBytes(32).token, secret: invitation.secret))
    let stale = TestPeer("Wrong secret", Invitation(ip: invitation.ip, port: invitation.port, pin: invitation.pin, secret: randomBytes(24).token))
    wait("reject wrong pin & secret") { bad.stopped && stale.stopped }
    check(pending.isEmpty && bad.packets.isEmpty && stale.packets.isEmpty, "no data disclosure")
    let a = TestPeer("Mint", invitation), b = TestPeer("Peach", invitation)
    wait("both pending") { pending.count == 2 && a.last("waiting") != nil && b.last("waiting") != nil }
    host.local(["t":"ping", "x":0.1, "y":0.1, "epoch":1])
    check(a.last("state") == nil && b.last("state") == nil && a.last("ping") == nil, "approval gate")
    check(pending.first { $0.str("name") == "Mint" }!.str("code") == a.last("waiting")!.str("code"), "comparison code")
    for request in pending { host.admit(request.num("id")) }
    wait("approved snapshot") { a.last("state") != nil && b.last("state") != nil }
    check(a.id > 0 && b.id > 0 && a.id != b.id && host.members.count == 3, "separate identities")
    for (peer,id) in [(a,1),(b,2)] { peer.send("begin", ["id":id]) }
    wait("drag locks") { a.card(2)?.num("owner") == b.id && b.card(1)?.num("owner") == a.id }
    for i in 1...45 {
        a.send("move", ["id":1, "x":Double(i)/100, "y":0.2])
        b.send("move", ["id":2, "x":0.83, "y":Double(i)/100])
    }
    a.send("cursor", ["x":0.22, "y":0.33, "user":0])
    b.send("cursor", ["x":0.44, "y":0.66, "user":a.id])
    wait("concurrent drags") {
        a.card(2)?["y"] as? Double == 0.45 && b.card(1)?["x"] as? Double == 0.45 &&
        a.last("cursor")?.num("user") == b.id && b.last("cursor")?.num("user") == a.id
    }
    a.send("blank")
    a.send("admit", ["id": 0])
    b.send("allow", ["id": b.id])
    a.send("ink", ["p":[[0.44,0.55]], "start":true])
    wait("ink delivered") { b.last("ink")?.num("user") == a.id }
    check(host.board.notes.count == 2 && host.members.count == 3, "host actions cannot be spoofed")
    host.surface("Synthetic", aspect: 1.5)
    host.frame(Data([1,2,3]))
    wait("received frame") { b.last("frame")?.num("id") == 1 && a.last("frame") != nil }
    let late = TestPeer("Late", invitation)
    wait("request during capture") { pending.count == 1 && late.last("waiting") != nil }
    host.frame(Data([4,5]))
    host.frame(Data([6,7]))
    b.send("ack", ["id":1])
    wait("video backpressure") { b.last("frame")?.num("id") == 3 }
    check(a.last("frame")?.num("id") == 1 && late.last("frame") == nil, "independent queues and waiting room")
    host.admit(pending.first!.num("id"))
    wait("late join sync") { late.last("frame")?.num("id") == 3 && late.last("state")?.str("live") == "Synthetic" }
    b.send("press", ["frame":3, "x":0.3, "y":0.2])
    b.send("ink", ["p":[[0.4,0.2]], "start":true])
    wait("press denied") { host.board.ink.count == 1 }
    check(presses == 0, "no implicit control")
    host.setControl(b.id)
    a.send("press", ["frame":1, "x":0.2, "y":0.33])
    b.send("press", ["frame":3, "x":0.3, "y":0.2])
    wait("authorized press to test double only") { presses == 1 }
    var edits = [Int](), resets = [Int]()
    host.onWindowInput = { id,_ in edits.append(id);return nil }
    host.onWindowReset = { resets.append($0) }
    host.setControl(b.id,interactive:true)
    wait("interactive control granted"){b.last("roster")?.flag("interactive")==true}
    let version = b.last("roster")!.num("grant")
    let action:Message=["op":"down","x":0.24,"y":0.7,"frame":3,"grant":version]
    a.send("window",action)
    b.send("window",["op":"key","k":"Quit","frame":3,"grant":version])
    b.send("window",["op":"key","text":"b","frame":3,"grant":version-1])
    b.send("window",["op":"down","x":0.5,"y":0.3,"grant":version,"frame":900])
    b.send("window",action)
    b.send("window",["op":"drag","x":0.63,"y":0.7,"frame":3,"grant":version])
    b.send("window",["op":"up","x":0.63,"y":0.7,"frame":3,"grant":version])
    b.send("window",["op":"key","text":"🦊","frame":3,"grant":version])
    wait("click drag release and one text edit"){edits.count==4}
    check(edits==[b.id,b.id,b.id,b.id],"other guests and invalid grants ignored")
    var local=action
    local["epoch"]=host.board.epoch;local["t"]="window"
    host.local(local);check(edits.count==4,"preview initially read-only")
    host.setPreview(true)
    host.local(local);check(edits.last==0 && edits.count==5,"host preview independent of guest grant")
    b.send("giveBack",["grant":version])
    wait("guest relinquishes access"){!host.guestControlActive}
    host.setControl(b.id,interactive:true)
    b.send("window",action)
    b.send("giveBack",["grant":version+2])
    wait("second authorization has a new grant"){!host.guestControlActive}
    check(edits.count==5 && resets.contains(b.id),"delayed input cannot cross grants")
    host.setControl(b.id,interactive:true)
    host.surface("")
    check(!host.previewEnabled && !host.guestControlActive && resets.contains(0),"shared window closes both input paths")
    host.surface("Another")
    wait("second share") { b.last("state")?.str("live") == "Another" }
    check(b.last("roster")?.num("control") == -1 && presses == 1, "share change revokes")
    host.surface("")
    wait("board returned") { a.last("state")?.str("live") == "" }
    a.send("begin", ["id": 1])
    wait("acquired") { host.board.notes.contains { $0.owner == a.id } }
    a.guest.stop()
    wait("network disconnect release") { host.members.count == 3 && host.board.notes.allSatisfy { $0.owner == -1 } }
    host.remove(late.id)
    wait("host removal") { late.stopped && host.members.count == 2 }
    check(host.invitation?.secret != invitation.secret, "removal rotates")
    let old = TestPeer("Stale", invitation)
    wait("rotated invite declined") { old.stopped }
    check(old.packets.isEmpty && pending.isEmpty, "no admission with old invite")
    host.stop()
    wait("shutdown") { b.stopped }
}
func capacityTests() throws {
    let host=try HostRoom(ip:"127.0.0.1",name:"Host")
    defer {host.stop()}
    host.sendUI = { [weak host] m in
        guard let ids=m["requests"] as? [Message] else {return}
        for v in ids {host?.admit(v.num("id"))}
    }
    host.start()
    wait("capacity listener"){host.invitation != nil}
    let all=(0..<5).map{ TestPeer("Peer \($0)",host.invitation!) }
    wait("six participants"){all.allSatisfy{$0.last("state") != nil} && host.members.count==6}
    check(Set(host.members.values.map(\.color)).count==6,"six distinct colors")
    let extra=TestPeer("Extra",host.invitation!)
    wait("seventh refused"){extra.stopped && host.members.count==6}
    host.surface("Load test")
    let sample=Data(repeating:0x55,count:384*1024)
    var counts=[Int:Int]()
    for (index,peer) in all.enumerated() {
        peer.guest.sendUI = { [weak peer] m in
            guard let peer else{return}
            if m.str("t")=="frame"{
                counts[index,default:0]+=1
                if index != 0 {peer.send("ack",["id":m.num("id")])}
                if m.num("id")==12 {
                    check(Data(base64Encoded:m.str("image"))==sample,"large frame intact")
                }
            }else{peer.packets.append(m)}
        }
    }
    wait("all switched"){all.allSatisfy{$0.last("state")?.str("live")=="Load test"}}
    let start=Date()
    for i in 1...12 {
        host.frame(sample)
        for j in all.indices {
            all[j].send("cursor",["x":Double(i)/12,"y":Double(j)/5])
        }
        RunLoop.current.run(until:start.addingTimeInterval(Double(i)/12))
    }
    wait("large stream",{ (1...4).allSatisfy{(counts[$0] ?? 0)>1} })
    wait("no stalled cursor"){all.allSatisfy{ $0.last("cursor")?["x"] as? Double == 1 }}
    check(counts[0]==1,"one in-flight frame for a slow peer")
    check((1...4).allSatisfy{(counts[$0] ?? 0)>5},"responsive clients make progress")
    all[0].send("ack",["id":1])
    wait("slow peer catches up"){counts[0]==2}
    check(all.allSatisfy{!$0.stopped},"clients remain connected")
    print("Six participants, 12 frames sent, deliveries per guest", all.indices.map{counts[$0] ?? 0})
    for peer in all{peer.guest.stop()}
}
stateTests()
if !CommandLine.arguments.contains("--board-only") { try linkTests();try capacityTests() }
print("PASS — \(assertions) checks")
