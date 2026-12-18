import Foundation

@MainActor func updateChecks() {
    let releases = "https://github.com/aleksanderJunge/Twinpoint/releases"
    let link = "\(releases)/download/v0.5.1/Twinpoint-Update.zip"
    func allowed(_ version:String = "0.5.1",build:String = "9",file:String? = nil) -> Bool {
        UpdatePolicy.permits(version:version,build:build,
            url:URL(string:file ?? "\(releases)/download/v\(version)/Twinpoint-Update.zip"),
            installed:"0.5.0",currentBuild:"8")
    }
    let info=Bundle.main.infoDictionary!
    require(info["SUFeedURL"] as? String == UpdatePolicy.feed &&
        info["SURequireSignedFeed"] as? Bool == true &&
        info["SURequireFeedBundleIdentifier"] as? Bool == true &&
        info["SUSignedFeedFailureExpirationInterval"] as? Int == 0 &&
        info["SUVerifyUpdateBeforeExtraction"] as? Bool == true &&
        info["SUAutomaticallyUpdate"] as? Bool == true &&
        info["SUEnableAutomaticChecks"] as? Bool == true &&
        Data(base64Encoded:info["SUPublicEDKey"] as? String ?? "")?.count == 32,
        "The built app requires a signed GitHub feed, matching identity and pre-extraction verification")
    require(allowed() && allowed("0.10.0") && allowed("1.0.0") &&
        UpdatePolicy.page(for:"0.5.1")?.absoluteString == "\(releases)/tag/v0.5.1",
        "Stable forward builds use their exact Twinpoint release")
    let bad = ["", "1.2", "1.2.", "1.2.3.4", "01.2.3", "+1.2.3", "-1.2.3", "1.2.3-beta", "1.2.3?x",
               "1.2.3/../", "1.2.3\n", "１.2.3", "99999999999999999999.2.3"]
    require(bad.allSatisfy { !allowed($0) && UpdatePolicy.page(for:$0) == nil },
            "Malformed versions cannot supply release links")
    require(!allowed("0.4.3") && !allowed("0.5.0") && !allowed(build:"8") && !allowed(build:"7") &&
            !allowed(build:"09") && !allowed(build:"9beta"),"No reinstall or downgrade in either build or marketing version")
    require(!allowed(file:"https://example.org/Twinpoint-Update.zip") && !allowed(file:link+"?redirect") &&
        !allowed("0.6.0",file:link) && !allowed(file:link.replacingOccurrences(of:"Update",with:"Mac")) &&
        !allowed(file:link.replacingOccurrences(of:"https:",with:"http:")),
        "A different origin, version, query, asset or scheme cannot supply code")
    let name="local.twinpoint.test."+UUID().uuidString
    let store=UserDefaults(suiteName:name)!
    defer { store.removePersistentDomain(forName:name) }
    let first=UpdateChecker(preferences:store)
    require(first.automatic && !first.checking && !first.staged && first.available == nil,
            "Constructing a window does not launch an update check")
    var changes=0
    first.onChange = { changes += 1 }
    first.automatic = false
    first.automatic = false
    let next=UpdateChecker(preferences:store)
    require(changes == 1 && !next.automatic && store.object(forKey:"updates.automatic") as? Bool == false,
            "The previous GitHub checker opt-out survives migration and relaunch")
    next.automatic = true
    require(first.automatic,"The automatic-install preference can be restored")
    let now=Date(timeIntervalSince1970:1_000_000_000)
    require(UpdatePolicy.due(last:nil,now:now) && !UpdatePolicy.due(last:now,now:now) &&
        UpdatePolicy.due(last:now.addingTimeInterval(50),now:now) &&
        UpdatePolicy.due(last:now.addingTimeInterval(-21_600),now:now),
        "Launch checks cover a first install, a missed interval and a clock change")
}
