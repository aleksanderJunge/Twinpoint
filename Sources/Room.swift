import Foundation
import Network
import CryptoKit

private final class Visitor {
    let link: Link
    let id: Int
    let created = Date.timeIntervalSinceReferenceDate
    var name = ""
    var code = ""
    var admitted = false
    var shareBack = false
    var lastPress: TimeInterval = 0
    var lastAsk: TimeInterval = 0
    var lastWarning: TimeInterval = 0
    var inputStart: TimeInterval = 0
    var inputCount = 0
    var request: Message { ["id": id, "name": name, "code": code] }
    init(link: Link, id: Int) { self.link = link; self.id = id }
}

final class HostRoom {
    let ip: String
    // Version 4 uses admission and transport only. Its messages have no
    // route to board, VM, legacy control, or host management operations.
    let nativeWindows: Bool
    var onAdmit: (Member) -> Void = { _ in }
    var onRemove: (Int) -> Void = { _ in }
    var onWindowPacket: (Int, Message) -> Void = { _, _ in }
    var onShareBack: (Member) -> Void = { _ in }
    var onShareBackEnd: (Int) -> Void = { _ in }
    var onSharedPacket: (Int, Message) -> Void = { _, _ in }
    var onSharedImage: (Int, Data) -> Void = { _, _ in }
    let board = Board()
    let demo: Bool
    let online: Bool
    var hasWaitingRequest: Bool { guests.values.contains { !$0.name.isEmpty && !$0.admitted } }
    var onTicketUsed: (Int) -> Void = { _ in }
    var onDepart: (Int) -> Void = { _ in }
    var onRotate: () -> Void = {}
    private let listener: NWListener
    private let tls: RoomIdentity
    private var secret = randomBytes(24).token
    private var guests = [Int: Visitor]()
    private var serial = 0
    private(set) var members: [Int: Member]
    private(set) var running = false
    private var timer: Timer?
    private var startTime = Date.timeIntervalSinceReferenceDate
    private var lastBeat = 0.0
    private var frameID = 0
    private var currentFrame: Data?
    private var controlID = -1
    private var controlDeadline: TimeInterval = 0
    private var fullControl = false
    private var grantVersion = 0
    private(set) var previewEnabled = false
    var guestControlActive: Bool { controlID > 0 }
    private var stopped = false
    var sendUI: (Message) -> Void = { _ in }
    var onOpen: (Invitation) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }
    var onPress: ([Double]) -> String? = { _ in "Presses are unavailable." }
    var onWindowInput: (Int, WindowInput) -> String? = { _,_ in "Window interaction is unavailable." }
    var onWindowReset: (Int) -> Void = { _ in }
    var onControlChange: (String?) -> Void = { _ in }
    var onOverlay: (Message) -> Void = { _ in }
    var onVirtualInput: ((Message) -> Void)?
    private var held = Set<Int>()
    private var lastVirtualAction = [Int:TimeInterval]()

    init(ip: String, name: String, demo: Bool = false, online: Bool = false, nativeWindows: Bool = false) throws {
        self.nativeWindows = nativeWindows
        if online && (ip != "127.0.0.1" || demo) { throw CocoaError(.featureUnsupported) }
        self.ip = ip
        self.online = online
        self.demo = demo && ip == "127.0.0.1"
        members = [0: Member(id: 0, name: name, color: 0)]
        tls = try RoomIdentity()
        listener = try NWListener(using: tls.hostParameters(ip: ip))
        board.broadcast = { [weak self] m in self?.publish(m) }
        board.direct = { [weak self] id, m in self?.direct(id, m) }
    }

    var invitation: Invitation? {
        guard running, let port = listener.port?.rawValue else { return nil }
        return Invitation(ip: ip, port: port, pin: tls.pin, secret: secret)
    }

    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready:
                guard !self.running else { return }
                self.running = true
                guard let invitation = self.invitation else { return }
                self.sendUI(["t": "self", "id": 0, "demo": self.demo, "online": self.online])
                self.sendUI(self.roster)
                if !self.nativeWindows { self.sendUI(self.board.snapshot) }
                self.updateRoom()
                self.onOpen(invitation)
            case .failed, .cancelled:
                self.onProblem("Couldn’t open this address. Check your network or choose another interface.")
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self, !self.stopped, self.guests.count < 12 else { conn.cancel(); return }
            self.connect(conn)
        }
        listener.start(queue: .main)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard !stopped else { return }
        let now = Date.timeIntervalSinceReferenceDate
        if !running && now - startTime > 12 { onProblem("This network took too long to respond."); return }
        if controlID >= 0 && ProcessInfo.processInfo.systemUptime >= controlDeadline { setControl(nil) }
        board.expire(now)
        for id in Array(held) where now - (lastVirtualAction[id] ?? 0) > 20 {
            if let member=members[id] { releaseSeat(member) }
        }
        for visitor in Array(guests.values) {
            let age = now - visitor.created
            if (visitor.name.isEmpty && age > 10) || (!visitor.admitted && age > 95)
                || now - visitor.link.lastRead > 23 { visitor.link.close() }
        }
        if now - lastBeat > 4 {
            for v in guests.values where !v.name.isEmpty { v.link.send(["t": "beat"]) }
            lastBeat = now
        }
    }

    private func connect(_ connection: NWConnection) {
        serial += 1
        let id = serial
        let link = Link(connection,nativeHost:nativeWindows)
        let visitor = Visitor(link: link, id: id)
        guests[id] = visitor
        link.onMessage = { [weak self, weak visitor] m in
            guard let self, let v = visitor else { return }
            if v.name.isEmpty {
                guard m.str("t") == "hello", m.num("v") == (self.nativeWindows ? 4 : 1),
                      m.str("secret").utf8.count == 32,
                      self.validSecret(m.str("secret")), self.members.count < 6 else {
                    link.close()
                    return
                }
                let name = clean(m.str("name"), limit: 24)
                guard !name.isEmpty else { link.close(); return }
                v.name = name
                v.shareBack = self.nativeWindows && !self.demo && m.flag("shareBack")
                if self.online || self.nativeWindows {
                    self.secret = randomBytes(24).token
                    self.onTicketUsed(id)
                }
                v.code = String(Int.random(in: 100_000...999_999))
                v.link.send(["t": "waiting", "code": v.code])
                if self.demo && self.members.count == 1 { self.admit(id) }
                else { self.updateRoom() }
            } else if m.str("t") == "beat" {
                return
            } else if let member = self.members[id], v.admitted {
                if self.nativeWindows {
                    // The wire direction and message type define the owner.
                    // A guest can never send a roster, replace our own
                    // surfaces or send a guest image to another participant.
                    switch m.str("t") {
                    case "action", "pointer", "seen", "hidden", "show", "gone":
                        self.onWindowPacket(id,m)
                    case "surface", "retire", "access", "marker", "feedback", "selection":
                        if v.shareBack { self.onSharedPacket(id,m) }
                    default: break
                    }
                    return
                }
                switch m.str("t") {
                case "ack": v.link.ack(m.num("id"))
                case "press": self.press(m, visitor: v)
                case "window": self.windowInput(m,visitor:v)
                case "askControl":
                    let now = Date.timeIntervalSinceReferenceDate
                    if self.board.sharing, self.board.virtual.isEmpty, self.controlID < 0,
                       m.num("epoch") == self.board.epoch, now-v.lastAsk > 25 {
                        v.lastAsk = now
                        self.sendUI(["t":"controlRequest","id":v.id,"name":v.name,"epoch":self.board.epoch])
                    }
                case "giveBack":
                    if self.controlID == v.id && m.num("grant") == self.grantVersion { self.setControl(nil) }
                case "vm": self.virtualEvent(m,from:member)
                default: self.board.event(m, from: member)
                }
            } else { v.link.close() }
        }
        link.onClose = { [weak self] _ in self?.drop(id) }
        link.start()
    }

    private func validSecret(_ value: String) -> Bool {
        let key = SymmetricKey(data: Data(secret.utf8))
        let tag = HMAC<SHA256>.authenticationCode(for: Data(secret.utf8), using: key)
        return HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: Data(value.utf8), using: key)
    }

    func admit(_ id: Int) {
        guard let visitor = guests[id], !visitor.admitted, !visitor.name.isEmpty else { return }
        guard let color = (1...5).first(where: { c in !members.values.contains { $0.color == c } }) else {
            visitor.link.close()
            return
        }
        visitor.admitted = true
        let member = Member(id: id, name: visitor.name, color: color)
        members[id] = member
        if visitor.shareBack {
            visitor.link.allowWindowFrames { [weak self] bytes in
                guard let self, self.members[id] != nil, self.running else { return }
                self.onSharedImage(id,bytes)
            }
            onShareBack(member)
        }
        visitor.link.send(["t": "self", "id": id, "demo": demo, "online": online,
                           "v": nativeWindows ? 4 : 1,"shareBack":visitor.shareBack])
        publish(roster)
        if nativeWindows {
            if members[id] != nil { onAdmit(member) }
        } else {
            visitor.link.send(board.snapshot)
            if let currentFrame { visitor.link.frame(currentFrame, id: frameID) }
        }
        updateRoom()
    }

    func sendWindowData(_ data: Data, to id: Int) {
        guard nativeWindows, running, let guest = guests[id], guest.admitted else { return }
        guest.link.send(data)
    }

    func remove(_ id: Int) {
        let active = guests[id]?.admitted == true
        guests[id]?.link.close()
        if active { rotate() }
    }

    private func drop(_ id: Int) {
        guard let guest = guests.removeValue(forKey: id), !stopped else { return }
        onDepart(id)
        if guest.admitted {
            if guest.shareBack { onShareBackEnd(id) }
            if let member=members[id] { releaseSeat(member) }
            members[id] = nil
            if nativeWindows { onRemove(id) } else { board.removePeer(id) }
            if controlID == id { setControl(nil) }
            publish(roster)
        }
        if !guest.name.isEmpty { updateRoom() }
    }

    func rotate() {
        secret = randomBytes(24).token
        onRotate()
        for guest in Array(guests.values) where !guest.admitted { guest.link.close() }
        updateRoom()
    }

    private func updateRoom() {
        guard running else { return }
        let requests = guests.values.filter { !$0.admitted && !$0.name.isEmpty }
            .sorted { $0.id < $1.id }.map(\.request)
        sendUI(["t": "room", "requests": requests, "ip": ip, "online": online])
    }

    private var roster: Message {
        ["t": "roster", "users": members.values.sorted { $0.id < $1.id }.map(\.info),
         "control": controlID, "seconds": max(0, Int(ceil(controlDeadline - ProcessInfo.processInfo.systemUptime))),
         "interactive":fullControl, "grant":grantVersion]
    }

    func setControl(_ id: Int?, interactive: Bool = false) {
        if controlID>0 {onWindowReset(controlID)}
        grantVersion += 1
        if let id, id > 0, members[id] != nil, board.sharing, board.virtual.isEmpty {
            controlID = id
            controlDeadline = ProcessInfo.processInfo.systemUptime + 60
            fullControl = interactive
        } else {
            controlID = -1
            controlDeadline = 0
            fullControl = false
        }
        onControlChange(members[controlID]?.name)
        publish(roster)
    }

    func setPreview(_ enabled: Bool) {
        if previewEnabled {onWindowReset(0)}
        previewEnabled = enabled && board.sharing && board.virtual.isEmpty && !stopped
        sendUI(["t":"preview","active":previewEnabled])
    }

    // Only locally generated UI messages can enable the host preview or
    // grant a visitor control. All guest operations recheck the exact grant,
    // share generation and the frame last sent to that visitor.
    private func windowInput(_ m:Message,visitor:Visitor?) {
        let now = ProcessInfo.processInfo.systemUptime
        let id = visitor?.id ?? 0
        guard !stopped, board.sharing, board.virtual.isEmpty, currentFrame != nil,
              m.num("epoch")==board.epoch else{return}
        if let v=visitor {
            guard v.admitted, fullControl, id==controlID, m.num("grant")==grantVersion, now<controlDeadline else{return}
            if now-v.inputStart >= 1 {v.inputStart=now;v.inputCount=0}
            v.inputCount += 1
            if v.inputCount>95 {setControl(nil);return}
        } else if !previewEnabled {return}
        guard let action=WindowInput.parse(m) else{onWindowReset(id);return}
        if case .reset = action {onWindowReset(id);return}
        let frame=m.num("frame")
        func warn(_ reason:String){
            if let v=visitor {
                if now-v.lastWarning<1 {return}
                v.lastWarning=now
            }
            direct(id,["t":"notice","text":reason])
        }
        guard frame>0, frame<=frameID, frameID-frame<=6, visitor?.link.hasShown(frame) ?? true else{
            onWindowReset(id)
            warn("The window changed. Click again after it updates.")
            return
        }
        if let reason=onWindowInput(id,action) {warn(reason)}
        if let p=m.point, let member=members[id] {
            board.event(["t":"cursor","x":p[0],"y":p[1],"epoch":board.epoch,
                         "down":["down","drag"].contains(m.str("op"))],from:member)
        }
    }

    private func press(_ m: Message, visitor: Visitor) {
        let now = ProcessInfo.processInfo.systemUptime
        let id = visitor.id
        guard board.sharing, !fullControl, board.virtual.isEmpty, m.num("epoch") == board.epoch,
              (m["grant"]==nil || m.num("grant")==grantVersion),
              controlID == id, now < controlDeadline, let p = m.point,
              now - visitor.lastPress >= 0.35 else { return }
        visitor.lastPress = now
        guard visitor.link.hasShown(m.num("frame")), frameID - m.num("frame") <= 4 else {
            direct(id, ["t": "notice", "text": "The window changed. Try again."])
            return
        }
        if let reason = onPress(p) { direct(id, ["t": "notice", "text": reason]) }
        else { board.event(["t": "ping", "epoch": board.epoch, "x": p[0], "y": p[1]], from: members[id]!) }
    }

    func surface(_ name: String, aspect: Double = 16.0/9.0, virtual mode:String = "") {
        setControl(nil)
        if previewEnabled {setPreview(false)}
        held.removeAll()
        lastVirtualAction.removeAll()
        currentFrame = nil
        guests.values.forEach { $0.link.resetFrames() }
        board.switchSurface(name, aspect: aspect, virtual: mode)
    }

    func frame(_ jpeg: Data) {
        guard board.sharing, jpeg.count < 2_900_000 else { return }
        frameID += 1
        let packet: Message = ["t": "frame", "epoch": board.epoch, "id": frameID, "image": jpeg.base64EncodedString()]
        sendUI(packet)
        guard let data = json(packet) else { return }
        currentFrame = data
        for v in guests.values where v.admitted { v.link.frame(data, id: frameID) }
    }

    func local(_ m: Message) {
        guard let me=members[0] else{return}
        if m.str("t")=="window" {windowInput(m,visitor:nil)}
        else if m.str("t")=="vm" {virtualEvent(m,from:me)}
        else {board.event(m, from: me)}
    }

    private func releaseSeat(_ member: Member) {
        held.remove(member.id)
        lastVirtualAction[member.id]=nil
        if !board.virtual.isEmpty {onVirtualInput?(["op":"reset","s":member.color])}
    }

    // Only this allowlist is exposed to admitted clients. Never forward the
    // incoming dictionary, a caller-supplied seat, program data or VM controls.
    private func virtualEvent(_ m:Message,from member:Member) {
        guard !stopped, !board.virtual.isEmpty, currentFrame != nil,
              m.num("epoch")==board.epoch, let forward=onVirtualInput else{return}
        let op=m.str("op")
        var out:Message=["s":member.color,"op":op]
        switch op {
        case "down","up","move","wheel":
            guard let point=m.point else{return}
            out["x"]=min(1151,Int(point[0]*1152))
            out["y"]=min(719,Int(point[1]*720))
            if op=="down" {
                if held.contains(member.id){releaseSeat(member)}
                held.insert(member.id)
            }
            if op=="up" && held.remove(member.id)==nil{return}
            if op=="wheel"{out["dir"]=m.num("dir")==1 ? 1 : -1}
            board.event(["t":"cursor","epoch":board.epoch,"x":point[0],"y":point[1],"down":held.contains(member.id)],from:member)
        case "key":
            let key=m.str("k")
            if key.isEmpty {
                let text=m.str("text")
                guard !text.isEmpty,text.utf8.count<=96,text.unicodeScalars.count<=24,
                      text.unicodeScalars.allSatisfy({$0.value>=32 && !CharacterSet.controlCharacters.contains($0)}) else{return}
                out["text"]=text
            } else {
                guard ["All","BackSpace","Return","Tab","Escape","Left","Right","Up","Down","Home","End","Delete"].contains(key) else{return}
                out["k"]=key
                out["shift"]=m.flag("shift")
            }
        case "reset":releaseSeat(member);return
        default:return
        }
        lastVirtualAction[member.id]=Date.timeIntervalSinceReferenceDate
        forward(out)
    }

    private func publish(_ m: Message) {
        if stopped { return }
        if board.sharing && board.virtual.isEmpty { onOverlay(m) }
        let skip = ["cursor", "gone"].contains(m.str("t")) ? m.num("user") : -1
        if skip != 0 { sendUI(m) }
        guard guests.count > 0, let data = json(m) else { return }
        for v in guests.values where v.admitted && v.id != skip { v.link.send(data) }
    }

    private func direct(_ id: Int, _ m: Message) {
        if id == 0 { sendUI(m) }
        else if let v = guests[id], v.admitted { v.link.send(m) }
    }

    func stop() {
        if stopped {return}
        if controlID>0 {onWindowReset(controlID)}
        if previewEnabled {onWindowReset(0)}
        stopped = true
        running = false
        timer?.invalidate()
        listener.cancel()
        currentFrame = nil
        for v in Array(guests.values) { v.link.close() }
        guests = [:]
    }

    deinit { stop() }
}

final class GuestRoom {
    private let link: Link
    private var timer: Timer?
    private var admitted = false
    private var waiting = false
    var sendUI: (Message) -> Void = { _ in }
    var onEnd: (String) -> Void = { _ in }

    var onImage: (Data) -> Void = { _ in }
    private(set) var shareBack = false
    private(set) var localConnection = false
    var onViewerPacket:(Message) -> Void = { _ in }

    init(invite: Invitation, name: String, nativeWindows: Bool = false, offersShareBack:Bool = true) {
        let parameters = RoomIdentity.guestParameters(pin: invite.pin)
        let connection = NWConnection(host: .init(invite.ip), port: NWEndpoint.Port(rawValue: invite.port)!, using: parameters)
        let offer = nativeWindows && offersShareBack
        link = Link(connection, incoming:nativeWindows ? 16_384 : 4_000_000)
        link.onReady = { [weak self] in
            self?.link.send(["t": "hello", "v": nativeWindows ? 4 : 1, "name": name,
                             "secret": invite.secret,"shareBack":offer])
        }
        link.onMessage = { [weak self] m in
            guard let self else { return }
            let t = m.str("t")
            switch t {
            case "beat": self.link.send(["t": "beat"]); return
            case "waiting": self.waiting = true
            case "self":
                guard !self.admitted, self.waiting, !nativeWindows || m.num("v") == 4 else { self.link.close(); return }
                self.admitted = true
                self.localConnection = invite.ip != "127.0.0.1" && !m.flag("online") && !m.flag("demo")
                if nativeWindows {
                    self.shareBack = offer && m.flag("shareBack") && !m.flag("demo")
                    self.link.allowWindowFrames { [weak self] data in self?.onImage(data) }
                }
            case "action","pointer","seen","hidden","show","gone":
                if self.shareBack && self.admitted { self.onViewerPacket(m) }
                else if !nativeWindows && self.admitted && t == "gone" { self.sendUI(m) }
                return
            case "surface", "retire", "access", "marker", "feedback", "selection":
                guard nativeWindows, self.admitted else { return }
            case "roster", "state", "frame", "ink", "undo", "clearInk", "card", "delete",
                 "cursor", "ping", "notice": guard self.admitted else { return }
            default: return
            }
            self.sendUI(m)
        }
        link.onClose = { [weak self] _ in
            guard let self else { return }
            self.shareBack = false
            self.localConnection = false
            self.timer?.invalidate()
            self.onEnd(self.admitted ? "The host ended your session or the connection was lost."
                       : self.waiting ? "Your request was declined or expired."
                       : "Couldn’t join. Check the network and ask for a current invite.")
        }
    }

    func start() {
        link.start()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date.timeIntervalSinceReferenceDate - self.link.lastRead > (self.waiting ? 22 : 12) { self.link.close() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func event(_ m: Message) {
        if admitted { link.send(m) }
    }

    func sendSharedWindow(_ packet:Data) {
        if admitted && shareBack { link.send(packet) }
    }

    func stop() {
        shareBack = false
        localConnection = false
        timer?.invalidate()
        link.onClose = nil
        link.close()
    }

    deinit { stop() }
}
