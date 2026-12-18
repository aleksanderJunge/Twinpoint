import SwiftUI
import AppKit

enum PanelStep { case permissions, start, invite, joining, approval, connected }

struct Request {
    let id: Int
    let name: String
    let code: String
}

// This is the entire setup UI. After pairing, the menu bar owns the session.
struct Setup: View {
    @ObservedObject var app: NativeApp
    @FocusState private var focus: Field?
    private enum Field { case invite, reply }

    private var headline: String {
        switch app.step {
        case .permissions: return "Set up Twinpoint"
        case .start: return "Twinpoint"
        case .invite: return "Invite someone"
        case .joining: return app.code.isEmpty ? "Connecting" : "Check the code"
        case .approval: return "\(app.request?.name ?? "Someone") wants to join"
        case .connected: return "Connected"
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                Image(nsImage:NSApp.applicationIconImage)
                    .resizable().frame(width:54,height:54)
                VStack(alignment:.leading,spacing:3) {
                    Text(headline).font(.system(size:20,weight:.semibold)).lineLimit(2)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
            }
            switch app.step {
            case .permissions: PermissionSetup(app:app)
            case .start: launch
            case .invite: invitation
            case .joining: joining
            case .approval: approval
            case .connected: connected
            }
            if !app.message.isEmpty {
                Label(app.message,systemImage:app.problem ? "exclamationmark.circle" : "checkmark.circle")
                    .font(.callout).foregroundStyle(app.problem ? Color.orange : .secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
        .padding(.horizontal,24).padding(.top,12).padding(.bottom,22)
        .frame(width:412).fixedSize(horizontal:true,vertical:true)
        .controlSize(.large)
        .onChange(of:app.joinMode) { _,joining in
            if app.step == .start { app.report("") }
            if joining { focus = .invite }
        }
    }

    private var subtitle: String {
        switch app.step {
        case .permissions: return "Choose the access you need on this Mac. You can revisit Permissions in the menu bar."
        case .start: return app.joinMode ? "Open someone’s windows on this Mac." : "Share selected windows. Keep working as usual."
        case .invite: return app.online ? "Send a single-use invite privately. It lasts five minutes." : "Send a private invitation to someone on this network."
        case .joining:
            if !app.code.isEmpty { return "Compare these digits with your host before they admit you." }
            return app.hasReply ? "Send the reply to the host. Keep Twinpoint open." : "Waiting for a direct connection…"
        case .approval: return "Compare these digits with the person you invited."
        case .connected: return app.demo ? "Try both sides on this Mac." : "Each shared window opens on your desktop."
        }
    }

    @ViewBuilder private var launch: some View {
        if let version = app.updateVersion {
            Button("Twinpoint \(version) is available on GitHub ↗") { app.updates.openRelease() }
                .buttonStyle(.link).controlSize(.regular)
        }
        Picker("Session",selection:$app.joinMode) {
            Text("Share").tag(false)
            Text("Join").tag(true)
        }.labelsHidden().pickerStyle(.segmented).controlSize(.regular)
        VStack(alignment:.leading,spacing:10) {
            TextField(app.joinMode ? "Guest name" : "Host name",text:$app.name)
                .accessibilityLabel("Display name").textFieldStyle(.roundedBorder)
            if app.joinMode {
                TextField("Paste a private invite",text:$app.invite)
                    .textFieldStyle(.roundedBorder).focused($focus,equals:.invite)
                    .autocorrectionDisabled()
            } else {
                HStack {
                    Text("Connection").foregroundStyle(.secondary)
                    Spacer()
                    Picker("Network",selection:$app.route) {
                        Text("Internet").tag("internet")
                        Text("Internet · IPv6 only").tag("ipv6")
                        ForEach(app.networks,id:\.self) { ip in Text(app.networkName(ip)).tag(ip) }
                    }.labelsHidden()
                }
                Text(app.route == "internet" ? "Cloudflare STUN finds your public address. Window data goes directly to your guest." :
                    app.route == "ipv6" ? "Both Macs need public IPv6. No address lookup service is used." :
                    "For Macs on the same network. No public address lookup.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
        HStack {
            if !app.joinMode {
                Button("Try on this Mac") { app.beginDemo() }.buttonStyle(.link).controlSize(.regular)
            }
            Spacer()
            Button(app.joinMode ? "Join" : "Create Invite") {
                if app.joinMode { app.join() } else { app.beginHost() }
            }.keyboardShortcut(.defaultAction).disabled(app.joinMode && app.invite.isEmpty)
        }
    }

    @ViewBuilder private var invitation: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                if app.busy {
                    ProgressView().controlSize(.small)
                    Text(app.busyText).foregroundStyle(.secondary).font(.callout)
                } else if app.canCopy {
                    Button { app.copyInvitation() } label: {
                        Label("Copy Invite",systemImage:"doc.on.doc").frame(maxWidth:.infinity)
                    }.buttonStyle(.borderedProminent)
                    Button { app.refreshInvite() } label: {
                        Image(systemName:"arrow.clockwise").frame(height:16)
                    }.help("Replace this invitation").accessibilityLabel("Replace invite")
                } else {
                    Button("Create New Invite") { app.refreshInvite() }.keyboardShortcut(.defaultAction)
                }
            }
            if app.online && app.canCopy {
                Text("If your guest gets a reply code, paste it here.").font(.callout).foregroundStyle(.secondary)
                HStack {
                    TextField("Guest reply",text:$app.reply).autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder).focused($focus,equals:.reply)
                    Button("Connect") { app.answer() }.disabled(app.reply.isEmpty)
                }
            }
        }
        Divider()
        HStack {
            Button("End Session") { app.end() }.controlSize(.regular)
            Spacer()
            Button("Share Window…") { app.choose() }.disabled(app.room?.running != true)
        }
    }

    private func digits(_ text: String) -> some View {
        Text(String(text.prefix(3)) + " " + String(text.suffix(3)))
            .font(.system(size:34,weight:.medium,design:.monospaced)).tracking(3)
            .frame(maxWidth:.infinity).padding(.vertical,12)
            .background(.quaternary,in:RoundedRectangle(cornerRadius:12))
    }

    @ViewBuilder private var joining: some View {
        if !app.code.isEmpty { digits(app.code) }
        HStack {
            Button("Cancel") { app.end() }.keyboardShortcut(.cancelAction)
            Spacer()
            if app.hasReply {
                Button("Copy Reply") { app.copyReply() }.keyboardShortcut(.defaultAction)
            } else { ProgressView().controlSize(.small) }
        }
    }

    @ViewBuilder private var approval: some View {
        if let request = app.request {
            digits(request.code)
            Text("Interaction lets this person edit and copy text or activate controls in any window you share during this session. They could send information or make purchases. Only allow someone you trust.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button("Decline") { app.decide(request.id,allow:nil) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("View Only") { app.decide(request.id,allow:false) }
                Button("Allow Interaction") { app.decide(request.id,allow:true) }
            }.controlSize(.regular)
        }
    }

    @ViewBuilder private var connected: some View {
        Text(app.demo ? "Open two example windows and their live copies, or choose a window from another app. Only other apps require Accessibility for interaction." :
             "Waiting for the host to share a window. You can close this panel and use the Twinpoint menu to leave.")
            .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
        HStack {
            Button("Leave") { app.end() }
            Spacer()
            if app.demo {
                Button("Share Window…") { app.choose() }
                Button("Open Examples") { app.examples() }.keyboardShortcut(.defaultAction)
            } else {
                Button("Done") { app.hidePanel() }.keyboardShortcut(.defaultAction)
            }
        }.controlSize(.regular)
    }
}
