import SwiftUI
import AppKit
import ApplicationServices
import Darwin

// The per-window system picker is itself the capture permission. Never
// request full display capture, microphone or a global keyboard monitor.
struct HostAccess: Equatable {
    let accessibility: Bool
    let pointer: Bool
    var ready: Bool { accessibility && pointer }
    var title: String {
        if !accessibility { return "Accessibility" }
        return pointer ? "Interaction ready" : "Pointer access"
    }

    static func current() -> HostAccess {
        HostAccess(accessibility:AXIsProcessTrusted(),pointer:CGPreflightPostEventAccess())
    }

    func request() {
        if !accessibility {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        } else if !pointer {
            _ = CGRequestPostEventAccess()
        }
    }
}

enum LocalAccess {
    // Apple TN3179. Use the system's local routing check on a datagram
    // socket. There is no send, broadcast, discovery service or listener.
    // A successful connect is not proof of a user grant.
    static func ask() -> Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return false }
        defer { freeifaddrs(list) }
        var next = list
        var attempted = false
        var scopes = Set<UInt32>()
        while let entry = next?.pointee {
            next = entry.ifa_next
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_BROADCAST != 0,
                  flags & IFF_LOOPBACK == 0, let addr = entry.ifa_addr,
                  addr.pointee.sa_family == AF_INET6,
                  Int(addr.pointee.sa_len) >= MemoryLayout<sockaddr_in6>.size else { continue }
            var dest = addr.withMemoryRebound(to:sockaddr_in6.self,capacity:1) { $0.pointee }
            let bytes = dest.sin6_addr.__u6_addr.__u6_addr8
            guard bytes.0 == 0xfe, bytes.1 & 0xc0 == 0x80 else { continue }
            let scope = if_nametoindex(entry.ifa_name)
            guard scope > 0, scopes.insert(scope).inserted else { continue }
            dest.sin6_scope_id = scope
            dest.sin6_port = UInt16(9).bigEndian
            withUnsafeMutableBytes(of:&dest.sin6_addr) { address in
                for i in 8..<16 { address[i] = UInt8.random(in:0...255) }
            }
            let fd = socket(AF_INET6, SOCK_DGRAM, 0)
            guard fd >= 0 else { continue }
            let size = socklen_t(dest.sin6_len)
            withUnsafePointer(to:&dest) { p in
                _ = p.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.connect(fd,$0,size) }
            }
            Darwin.close(fd)
            attempted = true
        }
        return attempted
    }
}

struct PermissionSetup: View {
    @ObservedObject var app: NativeApp
    @State private var access: HostAccess?
    @State private var lastRequest: HostAccess?
    @State private var local: Bool?
    private var current: HostAccess { access ?? HostAccess(accessibility:false,pointer:false) }

    private func row(_ icon:String, _ title:String, _ description:String,
                     @ViewBuilder action:() -> some View) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:icon).font(.title3).frame(width:22).foregroundStyle(.secondary)
            VStack(alignment:.leading,spacing:4) {
                Text(title).fontWeight(.medium)
                Text(description).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            action().controlSize(.regular)
        }
    }
    private var guidance: String {
        if current.ready { return "You still choose who can interact in each session." }
        if lastRequest == current { return "Enable Twinpoint in Privacy & Security → Accessibility, then return here." }
        if current.accessibility { return "Allow clicks and scrolling in supported host windows." }
        return "Only hosts need this to let a guest control other apps. You can join without it."
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            row("cursorarrow.click",current.title,guidance) {
                if current.ready {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Granted")
                } else if lastRequest == current {
                    Button("Settings…") {
                        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } else {
                    Button("Request…") { lastRequest = current; current.request() }
                        .disabled(access == nil)
                }
            }
            Divider()
            row("wifi","Local Network",local == nil ? "For direct connections on the same Wi-Fi or Ethernet." :
                local == true ? "Allow access if prompted. If needed, review Local Network in Privacy & Security." :
                    "Connect to Wi-Fi or Ethernet and try again. macOS can also ask when you connect.") {
                Button(local == nil ? "Request…" : "Retry") { local = LocalAccess.ask() }
            }
            Divider()
            row("macwindow.on.rectangle","Window sharing","When you share, macOS asks you to choose each window. Guests can see only the windows you choose.") { EmptyView() }
        }
        HStack {
            Button("Check Again") { access = HostAccess.current() }.buttonStyle(.link).controlSize(.regular)
            Spacer()
            Button("Continue") { app.finishPermissions() }.keyboardShortcut(.defaultAction)
        }
        .onAppear { access = HostAccess.current() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            access = HostAccess.current()
        }
    }
}
