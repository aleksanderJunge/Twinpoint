import SwiftUI
import AppKit
import ApplicationServices
import Darwin

// The per-window system picker is itself the capture permission. Never
// request full display capture, microphone or a global keyboard monitor.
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
    var inSession = false
    @StateObject private var check = HostVerification()
    @State private var local: Bool?

    private var localConfirmed: Bool {
        app.hasLocalConnection
    }
    private var localMessage: String {
        if localConfirmed { return "Verified by the current local connection." }
        guard let local else { return "For sharing over the same Wi-Fi or Ethernet. Skip this for Internet sessions." }
        return local ? "Choose Allow if asked. You can check the switch in Settings. A local session confirms access."
            : "No local network found. Connect to Wi-Fi or Ethernet, then request access."
    }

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

    private var hostTitle: String {
        guard let access = check.access else { return "Window control" }
        if !access.accessibility { return "Window control" }
        return access.pointer ? "Window control allowed" : "Pointer access needed"
    }

    private var hostMessage: String {
        guard let access = check.access else { return "Checking macOS permissions…" }
        if access.ready { return "Only people you approve can control your shared windows." }
        if check.requested == access {
            return "Review Twinpoint in Privacy & Security → \(ControlPermission.pane). If it’s already on, remove the old entry with − and add this copy."
        }
        if access.accessibility { return "App control is allowed. Clicks and scrolling still need permission." }
        return "Allow \(ControlPermission.pane) so others can interact with your windows. Twinpoint checks automatically when you return."
    }

    @ViewBuilder private var feedback: some View {
        let passed = check.result == .passed
        let message: String = {
            switch check.result {
            case .idle: return ""
            case .checking: return "Testing pointer delivery inside Twinpoint…"
            case .passed: return "Permissions verified. Twinpoint received the test pointer movement."
            case .needsControl: return "Allow window control in Settings. Twinpoint checks again when you return."
            case .needsPointer:
                return "macOS hasn’t enabled pointer events for this copy. If the switch is already on, quit Twinpoint with ⌘Q and reopen the same copy. Reconnect with a new invite."
            case .noReceipt: return "macOS granted access, but the pointer test didn’t finish. Keep Twinpoint in front for the test."
            case .unsupported: return "Permissions are granted. This Mac doesn’t support Twinpoint’s window-specific pointer events."
            }
        }()
        if !message.isEmpty {
            HStack(alignment:.top,spacing:9) {
                if check.result == .checking { ProgressView().controlSize(.small) }
                else {
                    Image(systemName:passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(passed ? Color.green : Color.orange)
                }
                Text(message).font(.callout).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
            }.padding(10).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
                .accessibilityElement(children:.combine)
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            row("cursorarrow.click",hostTitle,hostMessage) {
                if let access = check.access {
                    if access.ready {
                        if check.result != .passed { Text("Allowed").foregroundStyle(.secondary) }
                    } else if check.requested == access {
                        VStack(alignment:.trailing,spacing:8) {
                            Button("Open Settings…") {
                                check.returnedFromSettings()
                                if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            Button("Show This Copy") {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }.buttonStyle(.link).help("Select this exact Twinpoint app in Finder.")
                        }
                    } else {
                        Button("Request Access…") { check.request() }
                    }
                }
            }
            feedback
            Divider()
            row("wifi","Local Network",localMessage) {
                if localConfirmed {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Connected")
                } else if local == true {
                    Button("Open Settings…") {
                        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                            NSWorkspace.shared.open(url)
                        }
                    }.help("Review Twinpoint under Privacy & Security → Local Network.")
                } else {
                    Button("Request Access…") { local = LocalAccess.ask() }
                        .help("Ask macOS to let Twinpoint connect on this Wi-Fi or Ethernet network.")
                }
            }
            if !inSession {
                Divider()
                row("macwindow.on.rectangle","Window sharing","macOS asks you to choose each window when you share it.") { EmptyView() }
            }
        }
        HStack {
            if check.result == .noReceipt {
                Button("Run Pointer Test") { check.verify(in:app.panel) }.controlSize(.regular)
            } else if check.access?.accessibility == true && check.access?.pointer == false {
                Button("Check Pointer Access") { check.verify(in:app.panel) }.controlSize(.regular)
            }
            Spacer()
            Button(inSession ? "Done" : "Continue") {
                check.stop()
                if inSession { app.checkingAccess = false }
                else { app.finishPermissions() }
            }.keyboardShortcut(.defaultAction)
        }
        .task {
            while !Task.isCancelled {
                check.verifyWhenReady(in:app.panel)
                try? await Task.sleep(for:.milliseconds(450))
            }
        }
        .onDisappear { check.stop() }
    }
}
