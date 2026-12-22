import AppKit

private final class Choice: NSObject {
    let perform: () -> Void
    init(_ perform: @escaping () -> Void) { self.perform = perform }
}

extension NativeApp: NSMenuDelegate {
    @objc private func reopenPanel(_ sender: NSMenuItem) { showPanel() }

    func installMenus() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let menu = NSMenu(title:title)
            main.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = menu
            return menu
        }
        let app = submenu("Twinpoint")
        app.addItem(withTitle:"About Twinpoint",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"Hide Twinpoint",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit Twinpoint",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = submenu("Edit")
        for (name,key,action) in [("Undo","z","undo:"),("Cut","x","cut:"),("Copy","c","copy:"),
                                   ("Paste","v","paste:"),("Select All","a","selectAll:")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        let windows = submenu("Window")
        windows.addItem(withTitle:"Show Twinpoint",action:#selector(reopenPanel(_:)),keyEquivalent:"0").target = self
        windows.addItem(.separator())
        windows.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"Zoom",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        windows.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        windows.addItem(withTitle:"Toggle Original Title Bar",action:#selector(RemoteView.toggleHeader(_:)),keyEquivalent:"")
        windows.addItem(.separator())
        windows.addItem(withTitle:"Bring All to Front",action:#selector(NSApplication.arrangeInFront(_:)),keyEquivalent:"")
        NSApp.mainMenu = main
        NSApp.windowsMenu = windows

        let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let menu = NSMenu(title:"Twinpoint")
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatus()
    }

    func updateStatus() {
        // Session membership and local window visibility live outside the
        // SwiftUI model. Redraw the panel in place, even when it is closed.
        objectWillChange.send()
        guard let button = statusItem?.button else { return }
        let count = demo ? sendingCount : sendingCount + incomingCount
        let control = publisher?.members.keys.contains { hub?.controls($0) == true } ?? false
        let title = request != nil ? "Join request" :
            control ? "Interaction enabled" : guestCount > 0 || (room == nil && step == .connected) ? "Connected" :
            room != nil ? "Hosting" : active ? "Connecting" : "Twinpoint"
        button.image = NSImage(systemSymbolName:request != nil ? "person.badge.plus" :
            control ? "cursorarrow.click.2" : "cursorarrow.rays",accessibilityDescription:"Twinpoint")
            ?? NSImage(systemSymbolName:"rectangle.on.rectangle",accessibilityDescription:"Twinpoint")
        button.imagePosition = .imageLeading
        let indicator = updateVersion == nil ? "" : " ↑"
        button.title = (active ? (request != nil ? " •" : count > 0 ? " \(count)" : " ·") : "") + indicator
        let updateText = updates.staged ? "installs on quit" : "available"
        button.toolTip = "Twinpoint — \(title)" + (updateVersion.map { " · Update \($0) \(updateText)" } ?? "")
        button.setAccessibilityLabel("Twinpoint")
    }

    @objc private func invokeChoice(_ sender: NSMenuItem) {
        (sender.representedObject as? Choice)?.perform()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        menu.removeAllItems()
        let current = session
        func action(_ title: String, _ icon: String = "", at parent: NSMenu? = nil,
                    _ perform: @escaping (NativeApp) -> Void) {
            let item = (parent ?? menu).addItem(withTitle:title,action:#selector(invokeChoice(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = Choice { [weak self] in
                guard let self, self.session == current else { return }
                perform(self)
            }
            if !icon.isEmpty { item.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil) }
        }
        func heading(_ text: String) {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title:text))
        }

        // Reopen is independent of the session that was current when the
        // menu opened, including when that session has just ended.
        let show = menu.addItem(withTitle:"Show Twinpoint",action:#selector(reopenPanel(_:)),keyEquivalent:"")
        show.target = self
        show.image = NSImage(systemSymbolName:"macwindow",accessibilityDescription:nil)
        if !active {
            action("Permissions…","hand.raised") { $0.reviewPermissions() }
            action("Share Windows…","rectangle.on.rectangle") { $0.startPage(join:false) }
            action("Join…","person.badge.plus") { $0.startPage(join:true) }
            action("Try on This Mac…","macwindow.on.rectangle") { owner in
                owner.startPage(join:false)
                owner.beginDemo()
            }
        } else {
            action("Interaction Report…","waveform.path.ecg") { $0.showDiagnostics() }
            if let host = publisher, let hub {
                action("Permissions…","hand.raised") { $0.showAccessCheck() }
                if request != nil { action("Review Join Request…","person.badge.plus") { $0.showPanel() } }
                if room != nil && !demo && host.members.count < 6 && request == nil {
                    action("Invite Someone…","person.badge.plus") { $0.showInvite() }
                }
                if canAddWindow {
                    action(hub.surfaces.isEmpty ? "Share Window…" : "Share Another Window…","plus.rectangle") { $0.choose() }
                }
                if demo && hub.surfaces.isEmpty { action("Open Examples","rectangle.on.rectangle") { $0.examples() } }
                let people = host.members.values.filter { $0.id > 0 }.sorted { $0.id < $1.id }
                if !people.isEmpty && (returnRoom == nil || !hub.surfaces.isEmpty) {
                    heading(demo ? "On this Mac" : returnRoom != nil ? "Access to your windows" : "People")
                    for p in people {
                        let active = hub.controls(p.id)
                        let label = "\(p.name) · \(active ? "Can interact" : "View only")"
                        let sub = NSMenu(title:label)
                        let row = menu.addItem(withTitle:label,action:nil,keyEquivalent:"")
                        row.image = NSImage(systemSymbolName:active ? "cursorarrow.click.2" : "eye",accessibilityDescription:nil)
                        row.submenu = sub
                        action(active ? "Revoke Interaction" : "Allow Interaction…", at:sub) { owner in
                            guard owner.hub?.controls(p.id) == active else { return }
                            owner.confirmControl(p.id)
                        }
                        if room != nil && !demo { action("Remove from Session",at:sub) { $0.room?.remove(p.id) } }
                        if let state = hub.status(p.id) {
                            sub.addItem(.separator())
                            let counts = "\(state.pointers) points · \(state.accepted) of \(state.actions) events passed host checks"
                            sub.addItem(withTitle:counts,action:nil,keyEquivalent:"")
                            if let reason = state.lastRejection {
                                sub.addItem(.sectionHeader(title:"Last refusal"))
                                // Two or three short lines keep the submenu inside the screen.
                                var line = ""
                                for word in reason.split(separator:" ") {
                                    if !line.isEmpty && line.count+word.count > 46 {
                                        sub.addItem(withTitle:line,action:nil,keyEquivalent:"")
                                        line = ""
                                    }
                                    if !line.isEmpty { line += " " }
                                    line += word
                                }
                                if !line.isEmpty { sub.addItem(withTitle:line,action:nil,keyEquivalent:"") }
                            }
                        }
                    }
                    if people.contains(where:{hub.controls($0.id)}) {
                        action("Revoke All Interaction","hand.raised") { $0.hub?.revokeAll() }
                    }
                }
                if !hub.surfaces.isEmpty {
                    heading("Stop sharing")
                    for surface in hub.surfaces.values.sorted(by:{ $0.id < $1.id }) {
                        action(surface.title,"stop.circle") { $0.sharing?.stop(surface.id) }
                    }
                    if hub.surfaces.count > 1 {
                        action("Stop Sharing All Windows","rectangle.stack.badge.minus") { $0.sharing?.stopAll() }
                    }
                }
            }
            if let windows, !windows.entries.isEmpty {
                heading("Open windows")
                for remote in windows.entries.sorted(by:{ $0.info.id < $1.info.id }) {
                    let id = remote.info.id
                    action(remote.info.title, remote.hidden ? "macwindow.badge.plus" : "macwindow") { owner in
                        owner.windows?.present(id)
                    }
                }
            }
            for id in received.keys.sorted() {
                guard let incoming=received[id], !incoming.entries.isEmpty,
                      let member=room?.members[id] else { continue }
                heading("From \(member.name)")
                for entry in incoming.entries.sorted(by:{ $0.info.id < $1.info.id }) {
                    let surface = entry.info.id
                    action(entry.info.title, entry.hidden ? "macwindow.badge.plus" : "macwindow") { owner in
                        owner.received[id]?.present(surface)
                    }
                }
            }
            menu.addItem(.separator())
            action(room != nil ? "End Session" : "Leave Session","xmark.circle") { $0.end() }
        }
        menu.addItem(.separator())
        if let version = updateVersion {
            action("View Twinpoint \(version) on GitHub…","arrow.up.circle.fill") { $0.updates.openRelease() }
        }
        if updates.staged {
            menu.addItem(withTitle:"Verified · Installs on Quit",action:nil,keyEquivalent:"")
        } else if updates.checking {
            menu.addItem(withTitle:"Checking for Updates…",action:nil,keyEquivalent:"")
        } else {
            action("Check for Updates…","arrow.triangle.2.circlepath") { $0.updates.checkNow() }
        }
        action("Install Updates on Quit") { owner in
            owner.updates.automatic.toggle()
        }
        menu.items.last?.state = updates.automatic ? .on : .off
        menu.items.last?.toolTip = updates.staged ? "Changes apply to future updates. This update is ready to install." :
            "Check GitHub automatically, verify signed updates, then install when you quit Twinpoint."
        menu.addItem(.separator())
        menu.addItem(withTitle:"Quit Twinpoint",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    }
}
