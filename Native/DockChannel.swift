import Darwin
import Foundation

// The two inherited pipe ends belong exclusively to this channel. All public
// calls and completions run on main. DispatchIO performs the actual pipe I/O.
final class DockChannel {
    private static let maxPayload = 2_400_000 + 13  // JPEG plus ImagePacket header
    private let reader: DispatchIO
    private let writer: DispatchIO
    private let safeToWrite: Bool
    private var started = false
    private var closed = false
    private var pendingBytes = 0
    private var pendingWrites = 0
    var onData: (Data) -> Void = { _ in }
    var onEnd: () -> Void = {}

    init(read: FileHandle, write: FileHandle) {
        // A disappearing renderer must never signal the entire app. Set this
        // only on our write end, before DispatchIO takes over its descriptor.
        safeToWrite = fcntl(write.fileDescriptor,F_SETNOSIGPIPE,1) == 0
        reader = DispatchIO(type:.stream,fileDescriptor:read.fileDescriptor,queue:.main) { _ in
            try? read.close()
        }
        writer = DispatchIO(type:.stream,fileDescriptor:write.fileDescriptor,queue:.main) { _ in
            try? write.close()
        }
        // Request one completion per fixed-length operation, including when
        // a large image arrives in many pipe-sized pieces.
        reader.setLimit(lowWater:Int.max)
        writer.setLimit(lowWater:Int.max)
    }

    func start() {
        guard !started, !closed else { return }
        guard safeToWrite else { fail(); return }
        started = true
        receive(4,header:true)
    }

    private func receive(_ count: Int, header: Bool) {
        guard !closed else { return }
        reader.read(offset:0,length:count,queue:.main) { [weak self] done, bytes, error in
            guard let self, !self.closed else { return }
            guard done, error == 0, let bytes, bytes.count == count else { self.fail(); return }
            if header {
                let length = bytes.reduce(0) { ($0 << 8) | Int($1) }
                guard (1...Self.maxPayload).contains(length) else { self.fail(); return }
                self.receive(length,header:false)
            } else {
                // Until this callback returns, the next payload remains in
                // the pipe. A busy UI cannot accumulate a backlog of frames.
                self.onData(Data(bytes))
                self.receive(4,header:true)
            }
        }
    }

    func send(_ data: Data) {
        guard !closed else { return }
        guard safeToWrite, (1...Self.maxPayload).contains(data.count),
              pendingWrites < 512, pendingBytes + data.count + 4 <= 5_000_000 else { fail(); return }
        var length = UInt32(data.count).bigEndian
        var packet = withUnsafeBytes(of:&length) { DispatchData(bytes:$0) }
        data.withUnsafeBytes { packet.append(DispatchData(bytes:$0)) }
        let size = packet.count
        pendingBytes += size
        pendingWrites += 1
        // Stream operations execute in submission order. Keep complete frames
        // charged to the queue until their completion reaches the main queue.
        writer.write(offset:0,data:packet,queue:.main) { [weak self] done, remaining, error in
            guard let self, !self.closed else { return }
            guard error == 0 else { self.fail(); return }
            guard done else { return }
            guard (remaining?.count ?? 0) == 0 else { self.fail(); return }
            self.pendingBytes -= size
            self.pendingWrites -= 1
        }
    }

    private func fail() {
        guard !closed else { return }
        stop()
        // Even a synchronous send limit failure must not re-enter the owner.
        DispatchQueue.main.async { [self] in
            let notify = onEnd
            onEnd = {}
            notify()
        }
    }

    private func stop() {
        guard !closed else { return }
        closed = true
        onData = { _ in }
        reader.close(flags:.stop)
        writer.close(flags:.stop)
    }

    func close() {
        onEnd = {}
        stop()
    }

    deinit { stop() }
}
