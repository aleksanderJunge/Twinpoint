import Foundation

// v4 exposes only session-scoped integers. A guest never picks a Mac window
// number, process, window title, accessibility attribute, or system event.
struct Surface: Equatable {
    static let limit = 6
    let id: Int
    let version: Int
    let title: String
    let size: CGSize
    let interactive: Bool
    var aspect: CGFloat { size.width / size.height }

    var packet: Message {
        ["t":"surface", "s":id, "v":version, "title":title, "width":Int(size.width),
         "height":Int(size.height), "interactive":interactive]
    }

    static func parse(_ m: Message) -> Surface? {
        let id = m.num("s"), version = m.num("v")
        let w = m.num("width"), h = m.num("height")
        let title = clean(m.str("title"), limit: 100)
        guard (1...Int(UInt32.max)).contains(id), (1...Int(UInt32.max)).contains(version),
              (32...32768).contains(w), (32...32768).contains(h), !title.isEmpty else { return nil }
        return Surface(id:id, version:version, title:title, size:CGSize(width:w,height:h),
                       interactive:m.flag("interactive"))
    }
}

struct ImagePacket {
    static let maxBytes = 2_400_000
    static let header = 13
    let surface: Int
    let version: Int
    let number: Int
    let bytes: Data

    init?(surface: Surface, number: Int, jpeg: Data) {
        guard (4...Self.maxBytes).contains(jpeg.count) else { return nil }
        var data = Data([0x84])
        for field in [surface.id, surface.version, number] {
            guard var value = UInt32(exactly: field)?.bigEndian, value != 0 else { return nil }
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        data.append(jpeg)
        self.surface = surface.id
        self.version = surface.version
        self.number = number
        bytes = data
    }

    init?(_ data: Data) {
        guard data.first == 0x84, data.count >= Self.header + 4,
              data.count <= Self.header + Self.maxBytes else { return nil }
        func field(_ start: Int) -> Int {
            data.dropFirst(start).prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        }
        surface = field(1)
        version = field(5)
        number = field(9)
        guard surface > 0, version > 0, number > 0 else { return nil }
        bytes = data
    }
}

// Each guest keeps just the most recent unsent image of each window.
// A delayed acknowledgement on one window cannot replace a different one.
final class WindowFeed {
    private var queued = [Int:ImagePacket]()
    private var order = [Int]()
    private var pending = [Int:(number:Int, size:Int)]()
    private(set) var visible = [Int:Int]()
    private(set) var paused = Set<Int>()
    private var bytes = 0
    private let write: (Data) -> Void

    init(write: @escaping (Data) -> Void) { self.write = write }

    func offer(_ frame: ImagePacket) {
        let id = frame.surface
        guard !paused.contains(id) else { return }
        if queued[id] == nil { order.append(id) }
        queued[id] = frame
        flush()
    }

    func acknowledge(_ id: Int, _ number: Int) {
        guard pending[id]?.number == number, let sent = pending.removeValue(forKey: id) else { return }
        bytes -= sent.size
        visible[id] = number
        flush()
    }

    func forget(_ id: Int, pause: Bool = false) {
        if let old = pending.removeValue(forKey:id) { bytes -= old.size }
        queued[id] = nil
        visible[id] = nil
        order.removeAll { $0 == id }
        if pause { paused.insert(id) } else { paused.remove(id) }
        flush()
    }

    private func flush() {
        for id in order {
            guard pending[id] == nil, let next = queued[id] else { continue }
            guard next.bytes.count + bytes <= 3_000_000 else { break }
            order.removeAll { $0 == id }
            queued[id] = nil
            pending[id] = (next.number, next.bytes.count)
            bytes += next.bytes.count
            write(next.bytes)
        }
    }
}

private final class Listener {
    let feed: WindowFeed
    var allowed = false
    var grant = 0
    var inputStart = 0.0
    var actions = 0
    var lastWarning = -100.0
    var pointer: Int?
    var focus: Int?
    init(_ feed: WindowFeed) { self.feed = feed }
}

final class WindowHub {
    private weak var room: HostRoom?
    private var peers = [Int:Listener]()
    private var latest = [Int:ImagePacket]()
    private var nextID = 0
    private var sequence = [Int:Int]()
    private(set) var surfaces = [Int:Surface]()
    private var hostPointer: Int?
    var onPoint: (Int, Member, CGPoint?) -> Void = { _,_,_ in }
    var onReset: (Int, Int) -> Void = { _,_ in }
    var onInput: (Int, Int, WindowInput) -> String? = { _,_,_ in "Input is unavailable." }
    var onCopy: (Int, Int) -> String? = { _,_ in nil }
    var onChange: () -> Void = {}

    init(_ room: HostRoom) {
        precondition(room.nativeWindows)
        self.room = room
        room.onAdmit = { [weak self] member in self?.add(member) }
        room.onRemove = { [weak self] id in self?.remove(id) }
        room.onWindowPacket = { [weak self] who, packet in self?.receive(packet, from:who) }
    }

    func controls(_ id: Int) -> Bool { peers[id]?.allowed == true }

    private func send(_ packet: Message, to id: Int) {
        guard let data = json(packet) else { return }
        room?.sendWindowData(data, to:id)
    }

    private func broadcast(_ packet: Message, except excluded: Int = -1) {
        guard let data = json(packet) else { return }
        for id in peers.keys where id != excluded { room?.sendWindowData(data, to:id) }
    }

    private func add(_ member: Member) {
        let id = member.id
        let feed = WindowFeed { [weak room] bytes in room?.sendWindowData(bytes, to:id) }
        peers[id] = Listener(feed)
        setAccess(id, allowed:false)
        for key in surfaces.keys.sorted() {
            guard let info = surfaces[key] else { continue }
            send(info.packet, to:id)
            if let frame = latest[key] { feed.offer(frame) }
        }
        onChange()
    }

    private func remove(_ id: Int) {
        guard let listener = peers.removeValue(forKey:id) else { return }
        if let s = listener.pointer { clearPointer(s, who:id) }
        for s in surfaces.keys { onReset(s,id) }
        onChange()
    }

    func setAccess(_ id: Int, allowed: Bool) {
        guard let listener = peers[id] else { return }
        listener.allowed = allowed
        listener.grant += 1
        listener.focus = nil
        for s in surfaces.keys { onReset(s,id) }
        send(["t":"access", "active":allowed, "grant":listener.grant], to:id)
        onChange()
    }

    func revokeAll() {
        for (id, p) in peers where p.allowed { setAccess(id, allowed:false) }
    }

    func register(title: String, size: CGSize, interactive: Bool) -> Int? {
        guard surfaces.count < Surface.limit, size.width.isFinite, size.height.isFinite,
              (32...32768).contains(size.width), (32...32768).contains(size.height) else { return nil }
        nextID += 1
        let label = clean(title, limit:100)
        let value = Surface(id:nextID, version:1, title:label.isEmpty ? "Window \(nextID)" : label,
                            size:size, interactive:interactive)
        surfaces[nextID] = value
        broadcast(value.packet)
        onChange()
        return nextID
    }

    func resize(_ id: Int, to size: CGSize) {
        guard let old = surfaces[id], size != old.size, (32...32768).contains(size.width),
              (32...32768).contains(size.height) else { return }
        let value = Surface(id:id, version:old.version+1, title:old.title, size:size, interactive:old.interactive)
        resetSurface(id, closing:false)
        surfaces[id] = value
        broadcast(value.packet)
        onChange()
    }

    func retire(_ id: Int) {
        guard surfaces.removeValue(forKey:id) != nil else { return }
        resetSurface(id, closing:true)
        sequence[id] = nil
        broadcast(["t":"retire", "s":id])
        onChange()
    }

    private func resetSurface(_ id: Int, closing: Bool) {
        latest[id] = nil
        if hostPointer == id { hostPointer = nil }
        for (who, peer) in peers {
            if peer.pointer == id { peer.pointer = nil }
            if peer.focus == id { peer.focus = nil }
            onReset(id,who)
            peer.feed.forget(id, pause:!closing && peer.feed.paused.contains(id))
        }
    }

    func picture(_ id: Int, jpeg: Data) {
        guard let surface = surfaces[id] else { return }
        let number = (sequence[id] ?? 0) + 1
        guard let frame = ImagePacket(surface:surface, number:number, jpeg:jpeg) else { return }
        latest[id] = frame
        sequence[id] = number
        for listener in peers.values { listener.feed.offer(frame) }
    }

    private func clearPointer(_ s: Int, who: Int) {
        guard let surface = surfaces[s] else { return }
        if let member = room?.members[who] { onPoint(s,member,nil) }
        broadcast(["t":"marker","s":s,"v":surface.version,"who":who], except:who)
    }

    func hostCursor(in id: Int?, at point: CGPoint?) {
        if let old = hostPointer, old != id { clearPointer(old, who:0) }
        hostPointer = id
        guard let id, let p = point, let surface = surfaces[id] else { return }
        broadcast(["t":"marker","s":id,"v":surface.version,"who":0,"x":p.x,"y":p.y])
    }

    private func receive(_ m: Message, from who: Int) {
        let id = m.num("s"), t = m.str("t")
        guard let peer = peers[who], let member = room?.members[who],
              let surface = surfaces[id], m.num("v") == surface.version else { return }
        if t == "seen" {
            peer.feed.acknowledge(id, m.num("n"))
            return
        }
        if t == "hidden" || t == "gone" {
            if peer.pointer == id { clearPointer(id,who:who); peer.pointer = nil }
            if t == "hidden" {
                if peer.focus == id { peer.focus = nil }
                onReset(id,who)
                peer.feed.forget(id,pause:true)
            }
            return
        }
        if t == "show" {
            guard peer.feed.paused.contains(id) else { return }
            peer.feed.forget(id)
            if let frame = latest[id] { peer.feed.offer(frame) }
            return
        }
        guard !peer.feed.paused.contains(id), t == "action" || t == "pointer" else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now-peer.inputStart >= 1 { peer.inputStart = now; peer.actions = 0 }
        peer.actions += 1
        if peer.actions > 150 {
            if peer.allowed { setAccess(who,allowed:false) }
            return
        }
        if let p = m.point {
            if let old = peer.pointer, old != id { clearPointer(old,who:who) }
            peer.pointer = id
            onPoint(id,member,CGPoint(x:p[0],y:p[1]))
            broadcast(["t":"marker","s":id,"v":surface.version,"x":p[0],"y":p[1],"who":who], except:who)
        }
        guard t == "action", peer.allowed, surface.interactive, m.num("grant") == peer.grant else { return }
        func feedback(_ text: String) {
            guard now-peer.lastWarning > 1.1 else { return }
            peer.lastWarning = now
            send(["t":"feedback","s":id,"v":surface.version,"message":text],to:who)
        }
        let op = m.str("op")
        if op == "reset" {
            onReset(id,who)
            if peer.focus == id { peer.focus = nil }
            return
        }
        guard let picture = latest[id], let seen = peer.feed.visible[id], seen == m.num("n"),
              picture.number-seen <= 12 else {
            onReset(id,who)
            feedback("The window changed. Try again when the picture updates.")
            return
        }
        if op == "down" {
            if let old = peer.focus, old != id { onReset(old,who) }
            peer.focus = id
        } else if op != "wheel" && peer.focus != id {
            feedback("Click in this window first.")
            return
        }
        if op == "copy" {
            let nonce = m.str("nonce")
            guard nonce.utf8.count == 24, let value = onCopy(id,who),
                  let text = PlainText.valid(value) else {
                feedback("Select text in an editable field first.")
                return
            }
            send(["t":"selection","s":id,"v":surface.version,"grant":peer.grant,"nonce":nonce,"text":text],to:who)
            return
        }
        let input: WindowInput?
        if op == "paste" { input = PlainText.valid(m.str("text")).map { .text($0) } }
        else { input = WindowInput.parse(m) }
        guard let input else { onReset(id,who); return }
        if let message = onInput(id,who,input) { feedback(message) }
    }
}

enum PlainText {
    static func valid(_ raw: String) -> String? {
        guard !raw.isEmpty, raw.utf8.count <= 4096 else { return nil }
        let text = raw.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        guard text.unicodeScalars.allSatisfy({
            ($0.value == 10 || $0.value == 9 || !CharacterSet.controlCharacters.contains($0)) &&
            !(0x202a...0x202e).contains($0.value) && !(0x2066...0x2069).contains($0.value)
        }) else { return nil }
        return text
    }
}
