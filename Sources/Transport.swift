import Foundation
import Network
import Security
import CryptoKit

// New, in-memory TLS identity for each room. The invitation pins the full leaf.
// No CA installation, keychain write, or external name resolution is needed.
struct RoomIdentity {
    let identity: sec_identity_t
    let pin: String
    enum Failure: Error { case identity }

    init() throws {
        let key = P256.Signing.PrivateKey()
        let der = try Self.certificate(for: key)
        let attributes = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate
        ] as CFDictionary
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData),
              let priv = SecKeyCreateWithData(key.x963Representation as CFData, attributes, nil),
              let pair = SecIdentityCreate(nil, certificate, priv),
              let id = sec_identity_create(pair) else { throw Failure.identity }
        identity = id
        pin = Data(SHA256.hash(data: der)).token
    }

    // Minimal DER writer for this fixed X.509 profile. No remote data is parsed here.
    private static func certificate(for key: P256.Signing.PrivateKey) throws -> Data {
        func tlv(_ tag: UInt8, _ contents: Data) -> Data {
            let n = contents.count
            let length: [UInt8] = n < 128 ? [UInt8(n)] :
                (n < 256 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 255)])
            return Data([tag] + length) + contents
        }
        func seq(_ d: Data) -> Data { tlv(0x30, d) }
        let alg = seq(Data([6, 8, 42, 134, 72, 206, 61, 4, 3, 2]))  // ecdsa-with-SHA256
        let name = seq(tlv(0x31, seq(Data([6,3,85,4,3]) + tlv(12, Data("Twinpoint".utf8)))))
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMddHHmmss'Z'"
        func time(_ offset: TimeInterval) -> Data {
            tlv(0x18, Data(fmt.string(from: Date().addingTimeInterval(offset)).utf8))
        }
        let version = Data([0xa0, 3, 2, 1, 2])
        let serial = tlv(2, Data([1]) + randomBytes(15))
        let validity = seq(time(-3600) + time(172800))
        let body = seq(version + serial + alg + name + validity + name + key.publicKey.derRepresentation)
        return seq(body + alg + tlv(3, Data([0]) + (try key.signature(for: body)).derRepresentation))
    }

    func hostParameters(ip: String) -> NWParameters {
        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(options.securityProtocolOptions, identity)
        let parameters = Self.parameters(options)
        parameters.requiredLocalEndpoint = .hostPort(host: .init(ip), port: .any)
        return parameters
    }

    static func guestParameters(pin: String) -> NWParameters {
        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, trust, done in
            let ref = sec_trust_copy_ref(trust).takeRetainedValue()
            guard let cert = (SecTrustCopyCertificateChain(ref) as? [SecCertificate])?.first else {
                done(false)
                return
            }
            let hash = Data(SHA256.hash(data: SecCertificateCopyData(cert) as Data)).token
            done(hash == pin)
        }, .global(qos: .userInitiated))
        return parameters(options)
    }

    private static func parameters(_ tls: NWProtocolTLS.Options) -> NWParameters {
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        sec_protocol_options_set_tls_resumption_enabled(tls.securityProtocolOptions, false)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        return NWParameters(tls: tls, tcp: tcp)
    }
}

func randomBytes(_ count: Int) -> Data {
    var rng = SystemRandomNumberGenerator()
    return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) })
}

extension Data {
    var token: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

typealias Message = [String: Any]

func json(_ message: Message) -> Data? {
    try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes])
}

struct Invitation: Equatable {
    let ip: String
    let port: UInt16
    let pin: String
    let secret: String
    var text: String { "twinpoint://\(ip):\(port)/\(pin)#\(secret)" }

    init(ip: String, port: UInt16, pin: String, secret: String) {
        self.ip = ip
        self.port = port
        self.pin = pin
        self.secret = secret
    }

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count < 200, value.hasPrefix("twinpoint://") else { return nil }
        let fields = value.dropFirst(12).split(whereSeparator: { ":/#".contains($0) }).map(String.init)
        guard fields.count == 4, Self.allowed(fields[0]),
              let port = UInt16(fields[1]), port >= 1024,
              fields[2].utf8.count == 43, fields[3].utf8.count == 32,
              (fields[2]+fields[3]).utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                || (97...122).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        self.init(ip: fields[0], port: port, pin: fields[2], secret: fields[3])
        guard text == value else { return nil }
    }

    // Only literal private, shared address space, link-local and loopback IPv4.
    static func allowed(_ ip: String) -> Bool {
        let fields = ip.split(separator: ".", omittingEmptySubsequences: false)
        let parts = fields.compactMap { UInt8($0) }
        guard parts.count == 4, parts.map(String.init).joined(separator: ".") == ip else { return false }
        let a = parts[0], b = parts[1]
        return ip == "127.0.0.1" || a == 10 || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b)) || (a == 169 && b == 254)
    }

    static func interfaces() -> [[String: String]] {
        var result: [[String: String]] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&head) == 0 {
            defer { freeifaddrs(head) }
            var ptr = head
            while let entry = ptr?.pointee {
                ptr = entry.ifa_next
                guard let addr = entry.ifa_addr, addr.pointee.sa_family == AF_INET,
                      (Int32(entry.ifa_flags) & IFF_UP) != 0 else { continue }
                var str = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &str, socklen_t(str.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
                let ip = String(cString: str), device = String(cString: entry.ifa_name)
                guard allowed(ip), ip != "127.0.0.1", !result.contains(where: { $0["ip"] == ip }) else { continue }
                let label = device.hasPrefix("en") ? "Local network" : (device.hasPrefix("utun") ? "VPN" : "Network")
                result.append(["ip": ip, "label": label, "device": device])
            }
        }
        result.sort { a, b in
            func rank(_ device: String) -> Int { device.hasPrefix("en") ? 0 : (device.hasPrefix("utun") ? 1 : 2) }
            return rank(a["device"]!) < rank(b["device"]!)
        }
        result.append(["ip": "127.0.0.1", "label": "This Mac only", "device": "lo0"])
        return result
    }
}

// All callbacks and session mutations are serial on the main queue. Each TLS
// record stream carries a big-endian UInt32 length and a JSON object.
// A v4 guest also accepts typed binary images after admission.
final class Link {
    let connection: NWConnection
    let maxIncoming: Int
    private let maxMessages: Int
    private let windowMessages: Int
    // Only the authenticated, admitted native connection can negotiate
    // incoming images. Its pre-admission limit remains 16 KiB.
    private var acceptsWindows = false
    func allowWindowFrames(_ receive:@escaping (Data)->Void) {
        acceptsWindows = true
        onImage = receive
    }
    var onReady: (() -> Void)?
    var onMessage: ((Message) -> Void)?
    var onImage: ((Data) -> Void)?
    var onClose: ((String) -> Void)?
    private(set) var closed = false
    private var pending = 0
    private var interval = Date.timeIntervalSinceReferenceDate
    private var count = 0
    private(set) var lastRead = Date.timeIntervalSinceReferenceDate
    private var frameBusy = false
    private var newestFrame: Data?
    private var frameStarted = 0.0
    private var frameID = 0
    private var nextID = 0
    private var lastFrame: (Int, Double)?
    private var previousFrame: (Int, Double)?

    init(_ connection: NWConnection, incoming: Int = 16_384, nativeHost: Bool = false) {
        self.connection = connection
        maxIncoming = incoming
        // Six native windows can produce 144 frame receipts per second
        // in addition to the guest's separately bounded actions and motion.
        maxMessages = incoming > 16_384 ? 1800 : (nativeHost ? 400 : 220)
        // A guest also receives markers relayed from the other four guests.
        windowMessages = nativeHost ? 720 : 1800
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, !self.closed else { return }
            switch state {
            case .ready:
                self.onReady?()
                self.readHeader()
            case .failed, .cancelled, .waiting(.tls):
                self.close("Connection lost. Check the invitation and network.")
            default: break
            }
        }
        connection.start(queue: .main)
    }

    private func readHeader() {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, _ in
            guard let self, !self.closed else { return }
            guard let data, data.count == 4 else { self.close(); return }
            let size = data.reduce(0) { ($0 << 8) | Int($1) }
            guard size > 1, size <= (self.acceptsWindows ? 2_400_013 : self.maxIncoming) else { self.close(); return }
            self.readBody(size)
        }
    }

    private func readBody(_ size: Int) {
        connection.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, _, _ in
            guard let self, !self.closed else { return }
            let now = Date.timeIntervalSinceReferenceDate
            if now - self.interval >= 1 { self.count = 0; self.interval = now }
            self.count += 1
            guard self.count <= (self.acceptsWindows ? self.windowMessages : self.maxMessages),
                  let data, data.count == size else { self.close(); return }
            if data.first == 0x84, let image = self.onImage {
                self.lastRead = now
                image(data)
                self.readHeader()
                return
            }
            // A surface announcement may contain a 128 x 128 RGBA icon.
            // Reject oversize input/control JSON even on a two-way link.
            guard !self.acceptsWindows || data.count <= 98_304,
                  let object = try? JSONSerialization.jsonObject(with: data) as? Message,
                  let type = object["t"] as? String,
                  !self.acceptsWindows || size <= 16_384 || type == "surface" else { self.close(); return }
            self.lastRead = now
            self.onMessage?(object)
            self.readHeader()
        }
    }

    func send(_ object: Message) {
        guard let data = json(object) else { return }
        send(data)
    }

    func send(_ data: Data) {
        guard !closed else { return }
        guard data.count <= 4_000_000, pending < 5_000_000 else { close(); return }
        var size = UInt32(data.count).bigEndian
        let packet = withUnsafeBytes(of: &size) { Data($0) } + data
        pending += packet.count
        connection.send(content: packet, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.pending -= packet.count
            if error != nil { self.close() }
        })
    }

    // A slow client retains only the most recent unsent frame, never a video queue.
    func frame(_ data: Data, id: Int) {
        let now = Date.timeIntervalSinceReferenceDate
        if frameBusy && now - frameStarted < 4 {
            newestFrame = data
            nextID = id
        } else {
            frameBusy = true
            frameStarted = now
            frameID = id
            previousFrame = lastFrame
            lastFrame = (id, now)
            newestFrame = nil
            send(data)
        }
    }

    func ack(_ id: Int) {
        guard frameBusy, frameID == id else { return }
        frameBusy = false
        if let data = newestFrame { frame(data, id: nextID) }
    }

    func hasShown(_ id: Int) -> Bool {
        [lastFrame, previousFrame].compactMap { $0 }.contains { $0.0 == id }
    }

    func resetFrames() {
        newestFrame = nil
        frameBusy = false
        lastFrame = nil
        previousFrame = nil
    }

    func close(_ reason: String = "The connection closed.") {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?(reason)
        onClose = nil
        onReady = nil
        onMessage = nil
        onImage = nil
    }
}
