import AppKit

// One locally chosen slot owns one AppKit process. The parent retains the
// session, the remote peer and every network credential. Its child receives
// only the single surface it renders over a pair of inherited pipes.
final class DockCopy {
    static var bundleIDs:[String] {
        (1...Surface.limit).map { "\(Bundle.main.bundleIdentifier ?? "local.twinpoint.windows").viewer\($0)" }
    }
    let slot:Int
    private(set) var info:Surface
    private(set) var hidden = false
    private(set) var ready = false
    private(set) var process:Process?
    private var pipe:DockChannel?
    private var members:[Int:Member]
    private let me:Int
    private var allowed:Bool
    private var grant:Int
    private var ended = false
    var send:(Message)->Void = { _ in }
    var changed:()->Void = {}
    var showSession:()->Void = {}

    init(_ surface:Surface,slot:Int,me:Int,members:[Int:Member],allowed:Bool,grant:Int) {
        self.slot = slot
        self.me = me
        info = surface
        self.members = members
        self.allowed = allowed
        self.grant = grant
    }
    func start(focus:Bool) -> Bool {
        guard !ended, process == nil, (1...Surface.limit).contains(slot) else { return false }
        let dir = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Twinpoint Window \(slot).app")
        guard let bundle = Bundle(url:dir), bundle.bundleIdentifier == Self.bundleIDs[slot-1],
              let executable = bundle.executableURL,
              executable.lastPathComponent == "TwinpointWindow" else { return false }
        let child = Process()
        let input = Pipe(), output = Pipe()
        child.executableURL = executable
        child.standardInput = input
        child.standardOutput = output
        child.arguments = ["--shared-window"]
        do { try child.run() } catch { return false }
        let channel = DockChannel(read:output.fileHandleForReading,write:input.fileHandleForWriting)
        process = child
        pipe = channel
        channel.onData = { [weak self,weak channel] data in
            guard let self, let channel, self.pipe === channel, !self.ended else { return }
            self.response(data)
        }
        channel.onEnd = { [weak self,weak channel] in
            guard let self, let channel, self.pipe === channel else { return }
            self.disconnect()
        }
        channel.start()
        forward(["t":"configure","id":me,"focus":focus])
        people(members)
        access(allowed,grant:grant)
        forward(info.packet)
        DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self,weak channel] in
            guard let self, let channel, self.pipe === channel, !self.ready else { return }
            self.disconnect()
        }
        return true
    }

    private func response(_ data:Data) {
        guard data.count <= 16_384, let m = try? JSONSerialization.jsonObject(with:data) as? Message else { return }
        let type = m.str("t")
        if type == "session" { showSession(); return }
        guard m.num("s") == info.id else { return }
        if type == "ready" { ready = true; changed(); return }
        if type == "closed" { disconnect(); return }
        if type == "hidden" || type == "show" {
            // A local visibility change may cross a resize in flight.
            visibility(hidden:type == "hidden")
            return
        }
        guard !hidden, m.num("v") == info.version else { return }
        switch type {
        case "seen": guard m.num("n") > 0 else { return }
        case "action": guard allowed, info.interactive, m.num("grant") == grant else { return }
        case "pointer": guard m.point != nil else { return }
        case "gone": break
        default: return
        }
        send(m)
    }

    func people(_ next:[Int:Member]) {
        members = next
        forward(["t":"roster","users":next.values.map(\.info)])
    }
    func access(_ active:Bool,grant:Int) {
        allowed = active
        self.grant = grant
        forward(["t":"access","active":active,"grant":grant])
    }
    func change(_ surface:Surface) {
        info = surface
        forward(surface.packet)
    }
    func forward(_ m:Message) {
        guard let pipe, let data = json(m) else { return }
        pipe.send(data)
    }
    func picture(_ data:Data) { pipe?.send(data) }

    func present() {
        guard !ended else { return }
        if pipe != nil { forward(["t":"present"]); return }
        if start(focus:true) { visibility(hidden:false) }
    }
    private func visibility(hidden:Bool) {
        guard !ended, self.hidden != hidden else { return }
        self.hidden = hidden
        send(["t":hidden ? "hidden":"show","s":info.id,"v":info.version])
        changed()
    }
    private func disconnect() {
        pipe?.close()
        pipe = nil
        ready = false
        if let child = process {
            // EOF normally closes the child immediately. Stop only our own
            // remaining child if its event loop is no longer responsive.
            DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                if child.isRunning { child.terminate() }
            }
        }
        process = nil
        visibility(hidden:true)
    }
    func finish() {
        ended = true
        disconnect()
    }
    deinit { pipe?.close() }
}
