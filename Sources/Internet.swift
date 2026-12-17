import Foundation
import Darwin

// The app only accepts the signed-in-bundle helper. Neither a remote peer nor
// a pasted invite can choose its executable, launch arguments or TCP target.
final class DirectHelper {
    let id = UUID()
    private let process = Process()
    private let writer = Pipe()
    private let reader = Pipe()
    private var buffer = Data()
    private var finished = false
    var receive: (Message) -> Void = { _ in }
    var exited: () -> Void = {}

    static var executable: URL? {
        #if PORTABLE_TEST
        return URL(fileURLWithPath:CommandLine.arguments[2])
        #else
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/TwinpointLink")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
        #endif
    }

    func start(_ request: Message) throws {
        guard let url = Self.executable else { throw CocoaError(.fileNoSuchFile) }
        process.executableURL = url
        process.standardOutput = reader
        process.standardInput = writer
        process.standardError = FileHandle.nullDevice
        _ = fcntl(writer.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let handle = reader.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            while true {
                let data = handle.availableData
                DispatchQueue.main.async { [weak self] in self?.read(data) }
                if data.isEmpty { break }
            }
        }
        send(request)
    }

    private func read(_ data: Data) {
        guard !finished else { return }
        if data.isEmpty {
            let completion = exited
            stop()
            completion()
            return
        }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]
            buffer.removeSubrange(...end)
            if line.count < 2048, let event = try? JSONSerialization.jsonObject(with: line) as? Message {
                receive(event)
            }
            if finished { return }
        }
        if buffer.count > 4096 { stop() }
    }

    func send(_ message: Message) {
        guard !finished, var data = json(message), data.count < 1024 else { return }
        data.append(10)
        try? writer.fileHandleForWriting.write(contentsOf: data)
    }

    func stop() {
        guard !finished else { return }
        finished = true
        receive = { _ in }
        exited = {}
        try? writer.fileHandleForWriting.close()
        // EOF asks the helper to send QUIC CONNECTION_CLOSE first. Killing it
        // immediately would leave the other end waiting for an idle timeout.
        if process.isRunning {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [process] in
                if process.isRunning { process.terminate() }
            }
        }
    }
    deinit { stop() }
}

// Main-queue owner of short-lived invitations. A used offer becomes a private
// transport for exactly one visitor. Rotating an invitation can't interrupt
// the other admitted guests.
final class InternetRoom {
    private weak var room: HostRoom?
    private var pending: DirectHelper?
    private var visitors = [Int: DirectHelper]()
    private var client: DirectHelper?
    private var ipv6Only = false
    private var expires = 0
    private var code = ""
    private var checking = false
    private var linked = false
    private(set) var joining = false
    var deliver: (Message) -> Void = { _ in }
    var clearClipboard: () -> Void = {}

    var invitation: String? {
        guard pending != nil, !linked, !code.isEmpty, expires > Int(Date().timeIntervalSince1970) else { return nil }
        return code
    }
    var reply: String? {
        guard joining, !code.isEmpty, expires > Int(Date().timeIntervalSince1970) else { return nil }
        return code
    }

    func host(_ room: HostRoom, ipv6Only: Bool) {
        guard room.online, room.running, room.ip == "127.0.0.1", !room.demo else { return }
        self.room = room
        self.ipv6Only = ipv6Only
        room.onTicketUsed = { [weak self] id in
            guard let self, let peer = self.pending else { return }
            self.pending = nil
            self.visitors[id] = peer
            self.code = ""
            self.clearClipboard()
            self.status("idle")
        }
        room.onDepart = { [weak self] id in self?.visitors.removeValue(forKey: id)?.stop() }
        room.onRotate = { [weak self] in
            self?.discard()
            self?.status("idle")
        }
        create(show: true)
    }

    private func status(_ state: String, _ reason: String = "", show: Bool = false) {
        deliver(["t":"pair", "state":state, "reason":reason, "expires":expires, "ipv6":ipv6Only, "show":show])
    }
    private func discard() {
        pending?.stop()
        pending = nil
        checking = false
        linked = false
        code = ""
        expires = 0
        clearClipboard()
    }
    func create(show: Bool = false) {
        guard let room, room.running, room.online, !room.hasWaitingRequest, room.members.count < 6 else {
            status("error","Admit or decline waiting guests first. Each room has six seats.")
            return
        }
        room.rotate()
        guard let invite = room.invitation else { return }
        let helper = DirectHelper()
        pending = helper
        status("gather",show: show)
        helper.receive = { [weak self, weak helper] packet in
            guard let self, let helper, self.pending === helper else { return }
            switch packet.str("t") {
            case "offer":
                self.code = packet.str("code")
                self.expires = packet.num("expires")
                self.status("offer")
            case "mismatch":
                self.checking = false
                self.status("offer",packet.str("reason"))
            case "checking": self.status("checking")
            case "linked":
                self.linked = true
                self.code = ""
                self.clearClipboard()
                self.status("linking")
            case "failure": self.fail(packet.str("reason"))
            default: break
            }
        }
        helper.exited = { [weak self, weak helper] in
            guard let self, let helper, self.pending === helper else { return }
            self.fail("This connection ended. Make a fresh invite.")
        }
        do {
            try helper.start(["op":"offer","port":Int(invite.port),"pin":invite.pin,"secret":invite.secret,"ipv6":ipv6Only])
        } catch { fail("Couldn’t start the Internet helper. Check your Twinpoint installation.") }
    }
    private func fail(_ message: String) {
        room?.rotate()
        status("error",message)
    }
    func answer(_ raw: String) {
        guard let pending, !checking, !linked, invitation != nil else { return }
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.hasPrefix("twinpoint3r-"), text.utf8.count <= 112 else {
            status("offer","Paste the reply copied by your guest.")
            return
        }
        checking = true
        pending.send(["op":"answer","code":text])
    }

    func join(_ input: String, ready: @escaping (Invitation) -> Void, failed: @escaping (String) -> Void) {
        guard client == nil, room == nil else { return }
        let helper = DirectHelper()
        client = helper
        joining = true
        helper.receive = { [weak self, weak helper] packet in
            guard let self, let helper, self.joining, self.client === helper else { return }
            switch packet.str("t") {
            case "reply":
                self.code = packet.str("code")
                self.expires = packet.num("expires")
                self.deliver(["t":"pairReply","expires":self.expires])
            case "local":
                guard let port = UInt16(exactly:packet.num("port")), port >= 1024 else {
                    failed("The local connection failed.")
                    return
                }
                let inv = Invitation(ip:"127.0.0.1",port:port,pin:packet.str("pin"),secret:packet.str("secret"))
                guard Invitation(inv.text) == inv else { failed("This invite is incomplete."); return }
                self.joining = false
                self.code = ""
                self.clearClipboard()
                self.deliver(["t":"pairReady"])
                ready(inv)
            case "failure": failed(packet.str("reason"))
            default: break
            }
        }
        helper.exited = { [weak self, weak helper] in
            guard let self, let helper, self.joining, self.client === helper else { return }
            failed("The direct connection closed. Ask the host for a new invite.")
        }
        do { try helper.start(["op":"join","code":input]) }
        catch { failed("Couldn’t start the Internet helper. Check your Twinpoint installation.") }
    }
    func stop() {
        joining = false
        client?.stop()
        client = nil
        for h in visitors.values { h.stop() }
        visitors.removeAll()
        room = nil
        discard()
    }
}
