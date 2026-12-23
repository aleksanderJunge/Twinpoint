import SwiftUI
import AppKit

// Let macOS present the system sharing picker and Local Network alert in
// context. Ask for window control only when the owner chooses it.
@MainActor struct ControlStatus: View {
    @ObservedObject var check:HostVerification
    let previouslyEnabled:Bool
    var detailed=false

    private var enabled:Bool { check.access?.accessibility == true }
    private var partial:Bool { enabled && (check.access?.pointer == false || check.result == .unsupported || check.result == .noReceipt) }
    private var title:String {
        guard check.access != nil else { return "Checking window control…" }
        if !enabled { return detailed ? "Window control is off" : "Window control is optional" }
        if partial { return "Standard controls only" }
        return check.result == .passed ? "Window control verified" : "Window control allowed"
    }

    private var detail:String {
        if !enabled {
            if check.needsSettings || previouslyEnabled && detailed {
                return "Enable Twinpoint in Privacy & Security → \(ControlPermission.pane), then come back."
            }
            if previouslyEnabled {
                return "macOS needs approval for this copy of Twinpoint. Viewing still works."
            }
            if detailed { return "Allow control here or wait until you choose Allow Interaction for a guest." }
            return "Choose Allow Interaction to let a guest use your windows. Joining and view-only sharing need no control access."
        }
        if partial {
            switch check.result {
            case .unsupported: return "This Mac can’t address pointer gestures to a single window. Buttons and text fields can still work."
            case .noReceipt: return "The pointer test timed out. Some drags and scrolling may be unavailable."
            default: return "Some drags and scrolling need pointer access. If it’s already on, reopen Twinpoint between sessions."
            }
        }
        if check.result == .checking { return "Checking pointer delivery…" }
        return "Only people you allow can interact. Individual apps may limit what they can change."
    }

    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                if check.result == .checking { ProgressView().controlSize(.small) }
                else {
                    Image(systemName:partial ? "exclamationmark.circle.fill" : enabled ? "checkmark.circle.fill" : "cursorarrow.click")
                        .foregroundStyle(partial ? Color.orange : enabled ? Color.green : Color.secondary)
                }
                Text(title).font(.callout.weight(.medium))
                Spacer(minLength:0)
                if let access=check.access, !access.ready, detailed {
                    if check.needsSettings || (previouslyEnabled && !enabled) {
                        Button("Open Settings…") {
                            check.returnedFromSettings()
                            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        Button(enabled ? "Allow Pointer…" : "Allow…") { check.request(pointer:enabled) }
                    }
                }
            }
            if detailed || !enabled || partial {
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if detailed && !enabled && (previouslyEnabled || check.needsSettings) {
                DisclosureGroup("The switch is on but access is still off") {
                    VStack(alignment:.leading,spacing:8) {
                        Text("After an update, macOS may still list the old copy. Remove just that entry with −, then add this Twinpoint app and enable it.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        Button("Show Twinpoint in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }.buttonStyle(.link)
                    }.padding(.top,6)
                }.font(.callout)
            }
        }.controlSize(.regular)
    }
}

struct PermissionSetup: View {
    @ObservedObject var app: NativeApp
    var inSession=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            ControlStatus(check:app.verification,previouslyEnabled:app.previouslyEnabled,detailed:true)
            Label("Only Twinpoint needs control access. You can leave Twinpoint Typing Check off.",systemImage:"checkmark.shield")
                .foregroundStyle(.secondary)
            if !app.waitingForControl {
                ControlTestRow(check:app.verification)
                Divider()
                Label("Choose each window in the macOS picker when you share.",systemImage:"macwindow.on.rectangle")
                Label(app.hasLocalConnection ? "Local Network is working." :
                    "macOS asks for Local Network when you use the same Wi-Fi or Ethernet.",systemImage:"wifi")
                if app.hasLocalConnection == false && (app.route != "internet" && app.route != "ipv6" || app.joinMode) {
                    Button("Local Network Settings…") {
                        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                            NSWorkspace.shared.open(url)
                        }
                    }.buttonStyle(.link).controlSize(.regular)
                }
            }
            if app.waitingForControl {
                Text("Return within 90 seconds to finish allowing this guest. Cancel to keep access unchanged.")
                    .foregroundStyle(.secondary)
            }
        }.font(.callout).fixedSize(horizontal:false,vertical:true)
        HStack {
            Spacer()
            if app.waitingForControl {
                Button("Cancel") { app.checkingAccess=false }.keyboardShortcut(.cancelAction)
            } else {
                Button("Done") {
                    if inSession { app.checkingAccess=false }
                    else { app.finishPermissions() }
                }.keyboardShortcut(.defaultAction)
            }
        }
    }
}
