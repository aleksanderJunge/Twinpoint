import Foundation

// The viewer only receives a category. Never send an executable path,
// bundle identifier or app-provided error text in the diagnostics.
enum ControlHint:String,CaseIterable {
    case preview, web, restricted

    static func classify(_ bundle:String,interactive:Bool,electron:Bool) -> ControlHint? {
        guard interactive else { return .restricted }
        switch bundle.lowercased() {
        case "com.apple.preview": return .preview
        case "org.whispersystems.signal-desktop", "com.spotify.client", "com.apple.safari",
             "com.google.chrome", "com.microsoft.edgemac", "org.mozilla.firefox": return .web
        default: return electron ? .web : nil
        }
    }

    var advice:String {
        switch self {
        case .preview:
            return "In Preview, use Text Selection on a PDF with selectable text. Keep the page uncovered. Type in search or an editable form field."
        case .web:
            return "Web and chat apps can limit editing. Try a search field first. If the message editor ignores input, ask the owner to click it once."
        case .restricted:
            return "Some apps are view only. The owner can share a different window to allow interaction."
        }
    }
}

// v4 exposes only session-scoped integers. A guest never picks a Mac window
// number, process, window title, accessibility attribute, or system event.
struct Surface: Equatable {
    static let limit = 6
    let id: Int
    let version: Int
    let title: String
    let size: CGSize
    let interactive: Bool
    var icon: String? = nil
    var hint:ControlHint? = nil
    var aspect: CGFloat { size.width / size.height }

    var packet: Message {
        var result: Message = ["t":"surface", "s":id, "v":version, "title":title, "width":Int(size.width),
                               "height":Int(size.height), "interactive":interactive]
        if let icon { result["icon"] = icon }
        if let hint { result["hint"] = hint.rawValue }
        return result
    }

    static func parse(_ m: Message) -> Surface? {
        let id = m.num("s"), version = m.num("v")
        let w = m.num("width"), h = m.num("height")
        let title = clean(m.str("title"), limit: 100)
        guard (1...Int(UInt32.max)).contains(id), (1...Int(UInt32.max)).contains(version),
              (32...32768).contains(w), (32...32768).contains(h), !title.isEmpty else { return nil }
        return Surface(id:id, version:version, title:title, size:CGSize(width:w,height:h),
                       interactive:m.flag("interactive"),icon:DockArtwork.valid(m["icon"] as? String),
                       hint:ControlHint(rawValue:m.str("hint")))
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
    private struct Delivery {
        let number: Int
        let size: Int
        var supersededAt: TimeInterval?
    }
    private var queued = [Int:ImagePacket]()
    private var order = [Int]()
    private var pending = [Int:Delivery]()
    private var displayed = [Int:Delivery]()
    private(set) var paused = Set<Int>()
    private var bytes = 0
    private let write: (Data) -> Void

    init(write: @escaping (Data) -> Void) { self.write = write }

    // Only the first newer image starts the clock. A still document can
    // remain current indefinitely. A late ACK can't revive an obsolete view.
    func offer(_ frame: ImagePacket, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let id = frame.surface
        guard !paused.contains(id) else { return }
        if let seen = displayed[id], seen.number < frame.number, seen.supersededAt == nil {
            displayed[id]?.supersededAt = now
        }
        if let sent = pending[id], sent.number < frame.number, sent.supersededAt == nil {
            pending[id]?.supersededAt = now
        }
        if queued[id] == nil { order.append(id) }
        queued[id] = frame
        flush()
    }

    func acknowledge(_ id: Int, _ number: Int) {
        guard pending[id]?.number == number, let sent = pending.removeValue(forKey: id) else { return }
        bytes -= sent.size
        displayed[id] = sent
        flush()
    }

    func accepts(_ id: Int, frame: Int, latest: Int, now: TimeInterval) -> Bool {
        guard frame > 0, let seen = displayed[id], seen.number == frame, !paused.contains(id) else { return false }
        if frame == latest { return seen.supersededAt == nil }
        guard frame < latest, let changed = seen.supersededAt else { return false }
        return (0...1.5).contains(now-changed)
    }

    func forget(_ id: Int, pause: Bool = false) {
        if let old = pending.removeValue(forKey:id) { bytes -= old.size }
        queued[id] = nil
        displayed[id] = nil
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
            pending[id] = Delivery(number:next.number,size:next.bytes.count)
            bytes += next.bytes.count
            write(next.bytes)
        }
    }
}

// Keep an actionable reason after the transient notice fades. Reports
// must never copy an arbitrary peer message into the local clipboard.
enum InputIssue:String {
    case permission, window, picture, focus, selection, edit, control, pending

    var summary:String {
        switch self {
        case .permission: return "Owner needs to check Permissions"
        case .window: return "Owner needs to check the selected window or dismiss a dialog"
        case .picture: return "Waiting for the picture to catch up"
        case .focus: return "Click the intended field in the active copy"
        case .selection: return "No supported text selection"
        case .edit: return "The field declined an edit"
        case .control: return "The control declined the action"
        case .pending: return "The app didn’t confirm a change in time"
        }
    }
}

struct InteractionTotals {
    private(set) var clicks=0, drags=0, text=0, wheels=0
    private(set) var effects=[InputEffect:Int]()
    private(set) var warnings=0
    private(set) var lastIssue:InputIssue?
    mutating func observe(_ op:String) {
        switch op {
        case "down": clicks += 1
        case "drag": drags += 1
        case "key","paste": text += 1
        case "wheel": wheels += 1
        default: break
        }
    }
    mutating func record(_ effect:InputEffect) { effects[effect,default:0] += 1 }
    mutating func warning(_ code:String) {
        warnings += 1
        lastIssue=InputIssue(rawValue:code)
    }
    var summary:[String] {
        let names=["Clicks \(clicks)", "Drag samples \(drags)", "Text commands \(text)", "Scrolls \(wheels)"]
        return [names.joined(separator:" · ")] + InputEffect.allCases.compactMap { effect in
            guard let count=effects[effect] else { return nil }
            return "\(effect.label)  \(count)"
        }
    }
}

// Host-only, per-connection diagnostics. Never retain a point, key, field
// value, window title or app-provided error message in the counters.
struct GuestStatus {
    fileprivate enum Rejection: String {
        case changed = "Window changed"
        case hidden = "Window paused"
        case access = "View only"
        case unsupported = "Window does not support interaction"
        case grant = "Access changed"
        case rate = "Input rate exceeded"
        case stale = "Waiting for a current picture"
        case focus = "Click in this window first"
        case copy = "No copyable selection"
        case invalid = "Unsupported input"
        case declined = "Window owner declined input"
    }
    fileprivate(set) var totals=InteractionTotals()
    fileprivate(set) var pointers = 0
    fileprivate(set) var actions = 0
    fileprivate(set) var accepted = 0
    fileprivate var rejection: Rejection?
    fileprivate var reason: String?
    var lastRejection: String? { reason ?? rejection?.rawValue }
}

struct InputResult {
    let problem:String?
    let receipt:EditReceipt?
    let effect:InputEffect?
    let issue:InputIssue?
    init(_ problem:String? = nil, receipt:EditReceipt? = nil, effect:InputEffect? = nil, issue:InputIssue? = nil) {
        self.issue=issue
        self.effect = problem == nil ? effect : nil
        self.problem = problem
        self.receipt = problem == nil ? receipt : nil
    }
}

private final class Listener {
    let feed: WindowFeed
    var allowed = false
    var grant = 0
    var inputStart = 0.0
    var actions = 0
    var motions = 0
    var status = GuestStatus()
    var wantsResults = false
    var blockedSurface:Int?
    var lastWarning = -100.0
    var issue:InputIssue?
    var pointer: Int?
    var focus: Int?
    var waiting:EditReceipt?
    var buffered = [(input:WindowInput,time:TimeInterval)]()
    func cancelInput() {
        waiting = nil
        buffered.removeAll()
        focus = nil
        blockedSurface = nil
    }
    init(_ feed: WindowFeed) { self.feed = feed }
}

// A publisher owns one independent set of grants, frame IDs and surfaces.
// The room initiator shares to admitted members. A guest can share back to
// the initiator alone over their existing authenticated connection.
protocol WindowRoom: AnyObject {
    var nativeWindows:Bool { get }
    var running:Bool { get }
    var demo:Bool { get }
    var members:[Int:Member] { get }
    var onAdmit:(Member)->Void { get set }
    var onRemove:(Int)->Void { get set }
    var onWindowPacket:(Int,Message)->Void { get set }
    func sendWindowData(_ data:Data,to id:Int)
    #if NATIVE_TEST
    var ip: String { get }
    #endif
}
extension HostRoom: WindowRoom {}

final class ReturnRoom: WindowRoom {
    static let viewerID = 1
    let nativeWindows = true, demo = false
    #if NATIVE_TEST
    let ip = "127.0.0.1"
    #endif
    let members:[Int:Member]
    private weak var guest:GuestRoom?
    var running:Bool { guest?.shareBack == true }
    var onAdmit:(Member)->Void = { _ in }
    var onRemove:(Int)->Void = { _ in }
    var onWindowPacket:(Int,Message)->Void = { _,_ in }

    // Both ends derive the pair from the authenticated roster. The window
    // owner is always 0 and the only viewer is always 1 in this direction.
    static func pair(owner:Member,viewer:Member) -> [Int:Member] {
        [0:Member(id:0,name:owner.name,color:owner.color),
         viewerID:Member(id:viewerID,name:viewer.name,color:viewer.color)]
    }
    init(guest:GuestRoom,owner:Member,viewer:Member) {
        self.guest = guest
        members = Self.pair(owner:owner,viewer:viewer)
    }
    func start() {
        guard running, let viewer=members[Self.viewerID] else { return }
        guest?.onViewerPacket = { [weak self] packet in
            guard let self,self.running else { return }
            self.onWindowPacket(Self.viewerID,packet)
        }
        onAdmit(viewer)
    }
    func sendWindowData(_ data:Data,to id:Int) {
        guard id == Self.viewerID, running else { return }
        guest?.sendSharedWindow(data)
    }
    func stop() {
        guest?.onViewerPacket = { _ in }
        guest = nil
        onRemove(Self.viewerID)
    }
}

final class WindowHub {
    private weak var room: WindowRoom?
    private var peers = [Int:Listener]()
    private var latest = [Int:ImagePacket]()
    private var nextID = 0
    private var sequence = [Int:Int]()
    private(set) var surfaces = [Int:Surface]()
    private var hostPointer: Int?
    var onPoint: (Int, Member, CGPoint?) -> Void = { _,_,_ in }
    var onClearPointer: (Int, Int) -> Void = { _,_ in }
    var onReset: (Int, Int) -> Void = { _,_ in }
    var onInput: (Int, Int, WindowInput) -> InputResult = { _,_,_ in InputResult("Input is unavailable.") }
    var onCopy: (Int, Int) -> String? = { _,_ in nil }
    var onChange: () -> Void = {}

    init(_ room: WindowRoom) {
        precondition(room.nativeWindows)
        self.room = room
        room.onAdmit = { [weak self] member in self?.add(member) }
        room.onRemove = { [weak self] id in self?.remove(id) }
        room.onWindowPacket = { [weak self] who, packet in self?.receive(packet, from:who) }
    }

    func controls(_ id: Int) -> Bool { peers[id]?.allowed == true }
    func status(_ id: Int) -> GuestStatus? { peers[id]?.status }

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
        listener.cancelInput()
        if let s = listener.pointer { clearPointer(s, who:id) }
        for s in surfaces.keys { onReset(s,id) }
        onChange()
    }

    func setAccess(_ id: Int, allowed: Bool) {
        guard let listener = peers[id] else { return }
        listener.allowed = allowed
        listener.lastWarning = -100
        listener.issue = nil
        listener.grant += 1
        listener.cancelInput()
        for s in surfaces.keys { onReset(s,id) }
        send(["t":"access", "active":allowed, "grant":listener.grant], to:id)
        onChange()
    }

    func revokeAll() {
        for (id, p) in peers where p.allowed { setAccess(id, allowed:false) }
    }

    func cancelInputs() {
        for (who, peer) in peers {
            peer.cancelInput()
            for id in surfaces.keys { onReset(id,who) }
        }
    }

    func register(title: String, size: CGSize, interactive: Bool, icon:String? = nil, hint:ControlHint? = nil) -> Int? {
        guard surfaces.count < Surface.limit, size.width.isFinite, size.height.isFinite,
              (32...32768).contains(size.width), (32...32768).contains(size.height) else { return nil }
        nextID += 1
        let label = clean(title, limit:100)
        let value = Surface(id:nextID, version:1, title:label.isEmpty ? "Window \(nextID)" : label,
                            size:size, interactive:interactive,icon:DockArtwork.valid(icon),hint:hint)
        surfaces[nextID] = value
        broadcast(value.packet)
        onChange()
        return nextID
    }

    func resize(_ id: Int, to size: CGSize) {
        guard let old = surfaces[id], size != old.size, (32...32768).contains(size.width),
              (32...32768).contains(size.height) else { return }
        let value = Surface(id:id, version:old.version+1, title:old.title, size:size, interactive:old.interactive,icon:old.icon,hint:old.hint)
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
            if peer.pointer == id {
                onClearPointer(id,who)
                peer.pointer = nil
            }
            if peer.focus == id { peer.cancelInput() }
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
        // HostRoom already dropped a departing guest's Member before this
        // callback. The overlay can still be cleared by session ID alone.
        if who != 0 { onClearPointer(s,who) }
        guard let surface = surfaces[s] else { return }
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
        guard let peer = peers[who], let member = room?.members[who] else { return }
        let op = m.str("op")
        let action = t == "action" && op != "reset"
        if action { peer.status.actions += 1; peer.status.totals.observe(op) }
        func reject(_ reason: GuestStatus.Rejection, explanation: String? = nil) {
            if action {
                peer.status.rejection = reason
                peer.status.reason = explanation
            }
        }
        guard let surface = surfaces[id], m.num("v") == surface.version else { reject(.changed); return }
        if t == "seen" {
            if m.flag("results") { peer.wantsResults=true }
            peer.feed.acknowledge(id, m.num("n"))
            return
        }
        if t == "hidden" || t == "gone" {
            if peer.pointer == id { clearPointer(id,who:who); peer.pointer = nil }
            if t == "hidden" {
                if peer.focus == id { peer.cancelInput() }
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
        guard t == "action" || t == "pointer" else { return }
        guard !peer.feed.paused.contains(id) else { reject(.hidden); return }
        let now = ProcessInfo.processInfo.systemUptime
        if now-peer.inputStart >= 1 { peer.inputStart = now; peer.actions = 0; peer.motions = 0 }
        // Bursty pointer travel may be dropped, but never spends a control
        // event or revokes a grant. Actions still carry their own positions.
        if t == "pointer" {
            peer.motions += 1
            guard peer.motions <= 90 else { return }
        }
        if let p = m.point {
            if let old = peer.pointer, old != id { clearPointer(old,who:who) }
            peer.pointer = id
            peer.status.pointers += 1
            onPoint(id,member,CGPoint(x:p[0],y:p[1]))
            broadcast(["t":"marker","s":id,"v":surface.version,"x":p[0],"y":p[1],"who":who], except:who)
        }
        guard t == "action" else { return }
        guard peer.allowed else { reject(.access); return }
        guard surface.interactive else { reject(.unsupported); return }
        guard m.num("grant") == peer.grant else { reject(.grant); return }
        func feedback(_ text:String, _ issue:InputIssue) {
            sendWarning(text,issue,surface,who,peer)
        }
        if op == "reset" {
            onReset(id,who)
            if peer.focus == id { peer.cancelInput() }
            return
        }
        peer.actions += 1
        if peer.actions > 150 {
            reject(.rate)
            setAccess(who,allowed:false)
            return
        }
        guard let picture = latest[id], picture.version == surface.version,
              peer.feed.accepts(id,frame:m.num("n"),latest:picture.number,now:now) else {
            reject(.stale)
            if peer.focus == id { peer.cancelInput() }
            onReset(id,who)
            feedback("The window changed. Try again when the picture updates.",.picture)
            return
        }
        if op == "down" {
            peer.blockedSurface=nil
            if let old = peer.focus, old != id || peer.waiting != nil {
                peer.cancelInput()
                onReset(old,who)
            }
            peer.focus = id
        } else if op != "wheel" && peer.blockedSurface == id {
            // Do not count the up after a rejected down as a successful click.
            // Preserve the actual cause instead of replacing it with “click first”.
            if let reason=peer.status.lastRejection { feedback(reason,peer.issue ?? .control) }
            return
        } else if op != "wheel" && peer.focus != id {
            reject(.focus)
            feedback("Click in this window first.",.focus)
            return
        }
        if op == "copy" {
            let nonce = m.str("nonce")
            guard peer.waiting == nil, nonce.utf8.count == 24, let value = onCopy(id,who),
                  let text = PlainText.valid(value) else {
                reject(.copy)
                feedback("Select text in a supported field first.",.selection)
                return
            }
            send(["t":"selection","s":id,"v":surface.version,"grant":peer.grant,"nonce":nonce,"text":text],to:who)
            peer.status.accepted += 1
            return
        }
        let input: WindowInput?
        if op == "paste" { input = PlainText.valid(m.str("text")).map { .text($0) } }
        else { input = WindowInput.parse(m) }
        guard let input else {
            if peer.focus == id { peer.cancelInput() }
            reject(.invalid); onReset(id,who); return
        }
        if peer.waiting != nil && peer.focus == id {
            guard peer.buffered.count < 32 else {
                reject(.rate)
                peer.cancelInput()
                onReset(id,who)
                feedback("The app is slow to accept input. Click the field again.",.pending)
                return
            }
            peer.buffered.append((input,now))
            return
        }
        apply(input,to:surface,from:who,peer:peer)
    }

    private func sendWarning(_ message:String,_ issue:InputIssue,_ surface:Surface,_ who:Int,_ peer:Listener) {
        let now=ProcessInfo.processInfo.systemUptime
        let interval=peer.issue == issue ? 1.1:0.25
        peer.issue=issue
        guard now-peer.lastWarning > interval else { return }
        peer.lastWarning=now
        send(["t":"feedback","s":surface.id,"v":surface.version,"grant":peer.grant,
              "message":message,"issue":issue.rawValue],to:who)
    }

    private func reportFailure(_ message:String, _ surface:Surface, _ who:Int, _ peer:Listener, issue:InputIssue) {
        peer.status.rejection = .declined
        peer.status.reason = message
        sendWarning(message,issue,surface,who,peer)
    }

    private func accepted(_ effect:InputEffect?,_ surface:Surface,_ who:Int,_ peer:Listener) {
        peer.status.accepted += 1
        guard let effect else { return }
        peer.status.totals.record(effect)
        // Only a new viewer requests outcome receipts. Older clients already
        // ignore the extra field in their normal frame acknowledgement.
        if peer.wantsResults {
            send(["t":"feedback","s":surface.id,"v":surface.version,"grant":peer.grant,
                  "effect":effect.rawValue],to:who)
        }
    }

    private func apply(_ input:WindowInput,to surface:Surface,from who:Int,peer:Listener) {
        let outcome = onInput(surface.id,who,input)
        if let message=outcome.problem {
            let fallback:InputIssue
            switch input {
            case .edit,.text: fallback = .edit
            default: fallback = .control
            }
            reportFailure(message,surface,who,peer,issue:outcome.issue ?? fallback)
            if case .wheel = input { return }
            peer.cancelInput()
            peer.blockedSurface=surface.id
            onReset(surface.id,who)
        } else if let receipt=outcome.receipt {
            peer.waiting=receipt
            check(receipt,effect:outcome.effect,for:surface,from:who,peer:peer,deadline:ProcessInfo.processInfo.systemUptime+0.75)
        } else {
            accepted(outcome.effect,surface,who,peer)
        }
    }

    // Incoming frames, pointer updates and other people keep flowing while
    // this guest waits for the app to acknowledge focus or a text mutation.
    // All buffered actions already passed the grant, frame and input gates.
    private func check(_ receipt:EditReceipt, effect:InputEffect?, for surface:Surface, from who:Int, peer:Listener, deadline:TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.012) { [weak self,weak peer,weak receipt] in
            guard let self,let peer,let receipt,peer.waiting === receipt,
                  peer.allowed,peer.focus == surface.id,self.peers[who] === peer,
                  self.room?.running == true,self.surfaces[surface.id]?.version == surface.version else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now > deadline || peer.buffered.first.map({ now-$0.time > 0.8 }) == true {
                peer.cancelInput()
                peer.blockedSurface=surface.id
                self.onReset(surface.id,who)
                self.reportFailure(receipt.message,surface,who,peer,issue:.pending)
                return
            }
            guard receipt.confirmed() else {
                self.check(receipt,effect:effect,for:surface,from:who,peer:peer,deadline:deadline)
                return
            }
            self.accepted(effect,surface,who,peer)
            peer.waiting = nil
            while peer.waiting == nil && !peer.buffered.isEmpty {
                let next=peer.buffered.removeFirst()
                self.apply(next.input,to:surface,from:who,peer:peer)
            }
        }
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
