import Foundation

private final class MemoryUpdates: UpdatePreferences {
    var values = [String:Any]()
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

@MainActor func updateChecks() {
    let releases = "https://github.com/aleksanderJunge/Twinpoint/releases"
    func release(_ tag: String = "v0.4.2", draft: Bool = false, prerelease: Bool = false,
                 asset: String = "Twinpoint-Mac.zip", url: String? = nil, state: String = "uploaded") -> String? {
        let file = ["name":asset,"state":state,
                    "browser_download_url":url ?? "\(releases)/download/\(tag)/\(asset)"]
        let json: [String:Any] = ["tag_name":tag,"draft":draft,"prerelease":prerelease,"assets":[file]]
        return UpdateChecker.validatedVersion(try! JSONSerialization.data(withJSONObject:json))
    }

    require(release() == "0.4.2" && UpdateChecker.releaseURL("0.4.2")?.absoluteString == "\(releases)/tag/v0.4.2",
            "A stable Mac release links only to its Twinpoint tag")
    require(release(draft:true) == nil && release(prerelease:true) == nil && release("0.4.2") == nil &&
            UpdateChecker.validatedVersion(Data("{}".utf8)) == nil,"Unpublished or incomplete releases are ignored")
    require(release(asset:"Twinpoint-Linux.zip") == nil && release(state:"starter") == nil &&
            release(url:"\(releases)/download/v0.4.1/Twinpoint-Mac.zip") == nil &&
            release(url:"https://example.org/Twinpoint-Mac.zip") == nil,"Only the Mac asset for this exact tag qualifies")
    let invalid = ["", "1.2", "1.2.", "1.2.3.4", "01.2.3", "+1.2.3", "-1.2.3", "1.2.3-beta", "1.2.3?x",
                   "1.2.3/../", "1.2.3\n", "１.2.3", "99999999999999999999.2.3"]
    require(invalid.allSatisfy { release("v" + $0) == nil && UpdateChecker.releaseURL($0) == nil },
            "Malformed versions cannot supply release links")
    require(UpdateChecker.newer("0.10.0",than:"0.9.9") && UpdateChecker.newer("1.0.0",than:"0.10.11") &&
            !UpdateChecker.newer("0.9.9",than:"0.10.0") && !UpdateChecker.newer("1.2.3",than:"1.2.3") &&
            !UpdateChecker.newer("1.2.3",than:""),"Numeric version comparison never offers a downgrade")

    let store = MemoryUpdates()
    let first = UpdateChecker(installed:"0.4.1",preferences:store)
    let now = Date(timeIntervalSince1970:1_000_000_000)
    require(first.automatic && !first.checking && first.available == nil && first.nextCheck(after:now) == now &&
            store.values.isEmpty,"Initial check is due without starting work in the initializer")
    var changes = 0
    first.onChange = { changes += 1 }
    first.automatic = false
    first.automatic = false
    require(changes == 1 && !first.checking,"Disabling checks updates the menu once")
    first.record("0.4.2",at:now)
    first.stop()
    let next = UpdateChecker(installed:"0.4.1",preferences:store)
    require(!next.automatic && !next.checking && next.available == "0.4.2",
            "The opt-out and the available update survive relaunch")
    let due = now.addingTimeInterval(86_400)
    let late = due.addingTimeInterval(600)
    let past = now.addingTimeInterval(-60)
    require(next.nextCheck(after:now.addingTimeInterval(60)) == due && next.nextCheck(after:late) == late &&
            next.nextCheck(after:past) == past,"Daily checks cover relaunch, missed wakeups and clock changes")
    next.record(nil,at:due)
    require(next.available == "0.4.2" && next.nextCheck(after:late) == due.addingTimeInterval(86_400),
            "A failed check keeps the last update without repeated requests")
    require(UpdateChecker(installed:"0.4.2",preferences:store).available == nil,
            "Installing the pending version clears its badge")
    next.record("0.4.1",at:late)
    require(next.available == nil && UpdateChecker(installed:"0.4.1",preferences:store).available == nil,
            "An up-to-date response clears a withdrawn release")
    store.values["updates.pendingVersion"] = "1.2.3?redirect"
    require(UpdateChecker(installed:"0.4.1",preferences:store).available == nil,
            "A corrupted cached version cannot produce a link")
}
