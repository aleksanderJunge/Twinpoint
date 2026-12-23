import AppKit

// Run the guest room, its Go transport and a Dock window outside the owner's
// process. The pipe carries only invitations, readiness and fixed test names.
// All frames, access decisions, pointer actions and text use the v4 network.
@MainActor final class InputPeer {
    private let child = Process()
    private let channel:DockChannel
    private(set) var code = ""
    private(set) var viewerPID = 0
    private(set) var visibleFrames = 0
    private(set) var lastFrame = 0
    private(set) var controlled = false
    private(set) var confirmedClicks=0
    private(set) var received=[InputEffect:Int]()
    var pid:pid_t { child.processIdentifier }

    init(offer:InternetRoom) throws {
        let input=Pipe(), output=Pipe()
        child.executableURL=Bundle.main.executableURL
        child.arguments=["--input-guest"]
        child.standardInput=input
        child.standardOutput=output
        try child.run()
        channel=DockChannel(read:output.fileHandleForReading,write:input.fileHandleForWriting)
        channel.onData = { [weak self, weak offer] bytes in
            guard let self, let packet = try? JSONSerialization.jsonObject(with:bytes) as? Message else { return }
            switch packet.str("t") {
            case "reply": offer?.answer(packet.str("code"))
            case "waiting": self.code=packet.str("code")
            case "access": self.controlled=packet.flag("active")
            case "frame":
                self.viewerPID=packet.num("pid")
                self.visibleFrames += 1
                self.lastFrame=packet.num("n")
            case "feedback":
                if packet.num("click")>0 { self.confirmedClicks += 1 }
                if let effect=InputEffect(rawValue:packet.str("effect")) {
                    self.received[effect,default:0] += 1
                }
            case "failed": require(false,"Test guest could not establish the private direct connection")
            default: break
            }
        }
        channel.start()
        channel.send(json(["t":"join","code":offer.invitation!])!)
    }
    func run(_ step:String) {
        channel.send(json(["t":"typingStep","step":step,"wire":CommandLine.arguments.contains("--offscreen")])!)
    }
    func stop() {
        channel.close()
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [child] in
            if child.isRunning { child.terminate() }
        }
    }
}

@MainActor final class InputGuest: NSObject, NSApplicationDelegate {
    private let channel = DockChannel(read:.standardInput,write:.standardOutput)
    private let route = InternetRoom()
    private var guest:GuestRoom?
    private var windows:RemoteWindows?

    static func launchIfNeeded(_ app:NSApplication) {
        guard Array(CommandLine.arguments.dropFirst()) == ["--input-guest"] else { return }
        let owner=InputGuest()
        app.delegate=owner
        withExtendedLifetime(owner) { app.run() }
        exit(0)
    }

    private func send(_ packet:Message) { if let bytes=json(packet) { channel.send(bytes) } }
    func applicationDidFinishLaunching(_ notification:Notification) {
        channel.onEnd = { [weak self] in
            self?.windows?.end()
            self?.guest?.stop()
            self?.route.stop()
            NSApp.terminate(nil)
        }
        channel.onData = { [weak self] bytes in
            guard let self,let packet=try? JSONSerialization.jsonObject(with:bytes) as? Message else { return }
            if packet.str("t") == "typingStep" {
                self.windows?.copies.values.first?.forward(packet)
            } else if packet.str("t") == "join", self.guest == nil {
                self.route.deliver = { [weak self] message in
                    guard let self,message.str("t") == "pairReply", let reply=self.route.reply else { return }
                    self.send(["t":"reply","code":reply])
                }
                self.route.join(packet.str("code"),ready:{ [weak self] ticket in self?.join(ticket) },
                                failed:{ [weak self] _ in self?.send(["t":"failed"]) })
            }
        }
        channel.start()
    }

    private func join(_ ticket: Invitation) {
        let guest=GuestRoom(invite:ticket,name:"Keyboard",nativeWindows:true)
        let windows=RemoteWindows(guest,separate:true)
        self.guest=guest
        self.windows=windows
        let transmit=windows.send
        windows.send = { [weak self] message in
            transmit(message)
            if message.str("t") == "seen",let viewer=self?.windows?.copies[message.num("s")],
               viewer.ready, let pid=viewer.process?.processIdentifier {
                self?.send(["t":"frame","pid":Int(pid),"n":message.num("n")])
            }
        }
        guest.sendUI = { [weak self] message in
            self?.windows?.receive(message)
            if ["waiting","access","feedback"].contains(message.str("t")) { self?.send(message) }
        }
        windows.onError = { [weak self] _ in self?.send(["t":"failed"]) }
        guest.start()
    }
}
