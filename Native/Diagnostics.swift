import AppKit
import SwiftUI

// Generated on demand from the local session. The only remote inputs used
// here are fixed enum cases, grants and counts. No peer-supplied strings,
// document titles, addresses, keystrokes or pixel positions enter the report.
@MainActor extension NativeApp {
    var controlHints:[ControlHint] {
        let sent=hub?.surfaces.values.compactMap(\.hint) ?? []
        let viewers=[windows].compactMap{$0}+Array(received.values)
        let shown=viewers.flatMap { $0.entries.compactMap(\.info.hint) }
        return ControlHint.allCases.filter { sent.contains($0) || shown.contains($0) }
    }

    func showDiagnostics() {
        guard active, !checkingAccess, sharing?.picking != true else { return }
        showPanel()
        inspectingInput=true
    }

    func interactionReport() -> String {
        let app=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        let os=ProcessInfo.processInfo.operatingSystemVersion
        var lines=["Twinpoint \(app) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"]
        if let hub,let publisher, !hub.surfaces.isEmpty {
            let access=HostAccess.current()
            let device=access.accessibility ? "allowed" : "off"
            let pointer=access.pointer && WindowPointer.supported ? "available" : "unavailable"
            lines.append("Control on this Mac \(device) · Pointer posting \(pointer)")
            let count=hub.surfaces.values.filter { $0.interactive }.count
            lines.append("Shared here · \(count) of \(hub.surfaces.count) windows eligible for control")
            for (index,id) in publisher.members.keys.filter({$0>0}).sorted().enumerated() {
                guard let status=hub.status(id) else { continue }
                let grant=hub.controls(id) ? "Interaction allowed" : "View only"
                lines += ["","Received from viewer \(index+1) · \(grant)",
                          "\(status.pointers) pointer updates · \(status.accepted) of \(status.actions) events passed checks"]
                if let sent=hub.delivery(id) {
                    let size=ByteCountFormatter.string(fromByteCount:Int64(sent.bytes),countStyle:.file)
                    lines.append("Sent \(sent.frames) pictures · \(sent.bands) partial · \(size)")
                }
                if status.coalesced > 0 { lines.append("Intermediate drag samples combined  \(status.coalesced)") }
                lines += status.totals.summary
                if let why=status.lastRejection { lines.append("Last refusal — \(why)") }
            }
        }
        let incoming=[windows].compactMap{$0}+received.keys.sorted().compactMap{received[$0]}
        for (index,viewer) in incoming.enumerated() where !viewer.entries.isEmpty {
            lines += ["","Sent to owner \(index+1) · \(viewer.canInteract ? "Interaction allowed":"View only")"]
            lines += viewer.totals.summary
            if viewer.totals.warnings>0 { lines.append("Warnings received  \(viewer.totals.warnings)") }
            if let why=viewer.totals.lastIssue { lines.append("Last refusal — \(why.summary)") }
        }
        if sendingCount == 0 && incomingCount == 0 { lines += ["","No windows shared yet."] }
        return lines.joined(separator:"\n")
    }
}

struct InteractionReport: View {
    @ObservedObject var app:NativeApp
    @State private var copied=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Window interaction").font(.title2.bold())
            Text("Try a click or edit while this report is open. The counts update as you work.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TimelineView(.periodic(from:.now,by:0.65)) { _ in
                ScrollView {
                    Text(app.interactionReport())
                        .textSelection(.enabled).font(.system(size:12,design:.monospaced))
                        .lineSpacing(3).frame(maxWidth:.infinity,alignment:.leading)
                        .padding(12)
                }.frame(height:202).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            }
            Text("“Sent” means Twinpoint passed an action to macOS. “Verified” means it also checked the result. Older peers may omit results.")
                .font(.callout).fixedSize(horizontal:false,vertical:true)
            ForEach(app.controlHints,id:\.self) { hint in
                Label(hint.advice,systemImage:"info.circle")
                    .font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            DisclosureGroup("When a window doesn’t respond") {
                VStack(alignment:.leading,spacing:6) {
                    Text("• Check Allow Interaction on the Mac sharing the window.")
                    Text("• Uncover the control for drags and scrolling. Close dialogs and try the field again.")
                    Text("• Some browser, Electron and custom editors expose only a picture. Try a standard text field to compare.")
                    Text("• Passwords, system prompts and restricted apps are view only.")
                }.padding(.top,6).font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            Text("Reports omit names, titles, typed text and connection details. Nothing is sent automatically.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(copied ? "Copied" : "Copy Report") {
                    let board=NSPasteboard.general
                    board.clearContents()
                    copied=board.setString(app.interactionReport(),forType:.string)
                    DispatchQueue.main.asyncAfter(deadline:.now()+2) { copied=false }
                }
                Spacer()
                Button("Done") { app.inspectingInput=false }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:460).fixedSize(horizontal:true,vertical:true)
    }
}
