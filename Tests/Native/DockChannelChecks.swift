import Foundation

@MainActor func dockChannelChecks() async {
    func expect(_ condition: Bool, _ detail: String) {
        require(condition,detail)
    }
    func eventually(_ detail: String, _ ready: () -> Bool) async {
        for _ in 0..<500 {
            if ready() { break }
            try? await Task.sleep(nanoseconds:10_000_000)
        }
        expect(ready(),detail)
    }
    let large = Data([0x84]) + Data(repeating:0x72,count:2_400_012)
    let small = Data(#"{"t":"show"}"#.utf8)
    do {
        let input = Pipe(), output = Pipe()
        let a = DockChannel(read:input.fileHandleForReading,write:output.fileHandleForWriting)
        let b = DockChannel(read:output.fileHandleForReading,write:input.fileHandleForWriting)
        var first = [Data](), second = [Data]()
        var ends = 0, localEnds = 0
        a.onData = { dispatchPrecondition(condition:.onQueue(.main)); first.append($0) }
        b.onData = { dispatchPrecondition(condition:.onQueue(.main)); second.append($0) }
        a.onEnd = { localEnds += 1 }
        b.onEnd = { dispatchPrecondition(condition:.onQueue(.main)); ends += 1 }
        let frames = [small,large,Data([42]),small]
        a.start()
        a.start()
        b.start()
        for data in frames { a.send(data); b.send(data) }
        await eventually("Dock pipes preserve FIFO in both directions through maximum-sized frames") {
            first == frames && second == frames
        }
        a.close()
        a.close()
        await eventually("A renderer sees EOF when its parent closes pending reads") { ends == 1 }
        b.send(small)
        b.close()
        expect(localEnds == 0 && ends == 1,"Dock channel closure is idempotent and only notifies the peer")
    }

    do {
        let input = Pipe(), output = Pipe()
        let receiver = DockChannel(read:input.fileHandleForReading,write:output.fileHandleForWriting)
        defer { receiver.close() }
        var delivered = [Data]()
        receiver.onData = { [weak receiver] data in
            delivered.append(data)
            receiver?.close()
        }
        receiver.onEnd = { fatalError("An explicit close was reported as a failure") }
        receiver.start()
        try! input.fileHandleForWriting.write(contentsOf:Data([0,0]))
        await Task.yield()
        try! input.fileHandleForWriting.write(contentsOf:Data([0,2,65,66,0,0,0,1,67]))
        try! input.fileHandleForWriting.close()
        await eventually("A split big-endian header delivers its exact payload") { !delivered.isEmpty }
        expect(delivered == [Data([65,66])],"Closing from onData stops the next buffered message")
    }

    // Hand-write malformed records to test the receiving end independently
    // of the sending end's own length checks.
    for bytes: [UInt8] in [[0,0,0,0],[0xff,0xff,0xff,0xff],[0,0],[0,0,0,3,1,2]] {
        let input = Pipe(), output = Pipe()
        let receiver = DockChannel(read:input.fileHandleForReading,write:output.fileHandleForWriting)
        var ends = 0
        receiver.onData = { _ in fatalError("Malformed frame was delivered") }
        receiver.onEnd = { ends += 1 }
        receiver.start()
        try! input.fileHandleForWriting.write(contentsOf:Data(bytes))
        try! input.fileHandleForWriting.close()
        await eventually("Invalid or truncated pipe frame closes without delivery") { ends == 1 }
        receiver.close()
    }

    do {
        let input = Pipe(), output = Pipe()
        let sender = DockChannel(read:input.fileHandleForReading,write:output.fileHandleForWriting)
        try! output.fileHandleForReading.close()
        var ends = 0
        sender.onEnd = { ends += 1 }
        sender.send(small)
        await eventually("A broken write pipe ends one renderer without SIGPIPE") { ends == 1 }
        sender.close()
    }

    for payloads in [[Data()],[large + Data([0])],[large,large,large],Array(repeating:small,count:513)] {
        let input = Pipe(), output = Pipe()
        let stalled = DockChannel(read:input.fileHandleForReading,write:output.fileHandleForWriting)
        var ends = 0
        stalled.onEnd = { ends += 1 }
        payloads.forEach { stalled.send($0) }
        expect(ends == 0,"Send failure does not reenter a renderer callback")
        await eventually("Message, byte and count limits bound a slow pipe") { ends == 1 }
        stalled.close()
    }
}
