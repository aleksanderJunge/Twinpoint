import AppKit
import Sparkle

// The Ed25519 signatures authenticate both the feed and the archive. In
// addition, accept only a strictly newer, stable release of this application
// with the expected asset on its own GitHub tag.
enum UpdatePolicy {
    static let releases = "https://github.com/aleksanderJunge/Twinpoint/releases"
    static let feed = releases + "/latest/download/appcast.xml"
    static let interval: TimeInterval = 6 * 60 * 60
    static let preference = "updates.automatic" // Preserve the 0.4 opt-out.

    static func automatic(in defaults:UserDefaults) -> Bool {
        defaults.object(forKey:preference) as? Bool ?? true
    }
    static func due(last:Date?,now:Date) -> Bool {
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= interval
    }

    private static func components(_ version:String) -> [Int]? {
        guard version.utf8.count <= 59 else { return nil }
        let fields = version.split(separator:".",omittingEmptySubsequences:false)
        guard fields.count == 3 else { return nil }
        var result = [Int]()
        for field in fields {
            guard field.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(field), String(number) == field else { return nil }
            result.append(number)
        }
        return result
    }

    static func permits(version:String, build:String, url:URL?, installed:String, currentBuild:String,
                        root:String = releases) -> Bool {
        guard let candidate=components(version), let current=components(installed),
              current.lexicographicallyPrecedes(candidate),
              let number=Int(build), String(number)==build, let existing=Int(currentBuild),
              number > existing, let url else { return false }
        return url.absoluteString == "\(root)/download/v\(version)/Twinpoint-Update.zip"
    }
    static func page(for version:String) -> URL? {
        guard components(version) != nil else { return nil }
        return URL(string:"\(releases)/tag/v\(version)")
    }
}

@MainActor final class UpdateChecker: NSObject, SPUUpdaterDelegate {
    private let defaults:UserDefaults
    private let root:String
    private var started = false
    private var manual = false
    private lazy var controller = SPUStandardUpdaterController(startingUpdater:false,
        updaterDelegate:self,userDriverDelegate:nil)
    private var updater:SPUUpdater { controller.updater }
    var onChange: () -> Void = {}
    var onManualResult: (String) -> Void = { _ in }
    private(set) var available:String?
    private(set) var staged = false
    private(set) var failure:String?
    var checking:Bool { started && !staged && updater.sessionInProgress }
    var automatic:Bool {
        get { UpdatePolicy.automatic(in:defaults) }
        set {
            guard newValue != automatic else { return }
            defaults.set(newValue,forKey:UpdatePolicy.preference)
            if started { configure() }
            onChange()
        }
    }

    init(preferences:UserDefaults = .standard) {
        defaults = preferences
        #if UPDATE_TEST
        root = Bundle.main.object(forInfoDictionaryKey:"TestReleaseRoot") as! String
        #else
        root = UpdatePolicy.releases
        #endif
        super.init()
    }

    private func configure() {
        if updater.automaticallyChecksForUpdates != automatic { updater.automaticallyChecksForUpdates = automatic }
        if updater.automaticallyDownloadsUpdates != automatic { updater.automaticallyDownloadsUpdates = automatic }
    }

    func start() {
        guard !started else { return }
        // Set the existing opt-out before Sparkle can schedule its first check.
        defaults.set(automatic,forKey:"SUEnableAutomaticChecks")
        defaults.set(automatic,forKey:"SUAutomaticallyUpdate")
        do {
            try updater.start()
            started = true
            failure = nil
            configure()
            if automatic && UpdatePolicy.due(last:updater.lastUpdateCheckDate,now:Date()) &&
                !updater.sessionInProgress {
                updater.checkForUpdatesInBackground()
            }
        } catch {
            failure = error.localizedDescription
        }
        onChange()
    }

    func checkNow() {
        if !started { start() }
        guard started else {
            onManualResult(failure ?? "Twinpoint couldn’t start its updater.")
            return
        }
        guard !staged else { onManualResult("The verified update will install when you quit Twinpoint."); return }
        guard !checking else { manual = true; return }
        failure = nil
        if automatic {
            manual = true
            updater.checkForUpdatesInBackground()
        } else if updater.canCheckForUpdates {
            // A user who opted out gets Sparkle's explicit download choice.
            controller.checkForUpdates(nil)
        }
        onChange()
    }

    func openRelease() {
        guard let available, let url=UpdatePolicy.page(for:available) else { return }
        NSWorkspace.shared.open(url)
    }

    func feedURLString(for updater:SPUUpdater) -> String? {
        root + "/latest/download/appcast.xml"
    }

    func updater(_ updater:SPUUpdater,shouldProceedWithUpdate item:SUAppcastItem,
                 updateCheck:SPUUpdateCheck) throws {
        let info=Bundle.main.infoDictionary ?? [:]
        guard let installed=info["CFBundleShortVersionString"] as? String,
              let build=info["CFBundleVersion"] as? String,
              UpdatePolicy.permits(version:item.displayVersionString,build:item.versionString,url:item.fileURL,
                                   installed:installed,currentBuild:build,root:root) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    func updater(_ updater:SPUUpdater,didFindValidUpdate item:SUAppcastItem) {
        available = item.displayVersionString
        failure = nil
        onChange()
    }

    // Sparkle owns the staged, verified installation. Keeping this cycle open
    // suppresses the later "restart now" reminder during a connected session.
    // Deliberately never invoke the immediate-install block or terminate here.
    func updater(_ updater:SPUUpdater,willInstallUpdateOnQuit item:SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler:@escaping () -> Void) -> Bool {
        available = item.displayVersionString
        staged = true
        finish("Twinpoint \(item.displayVersionString) is verified. It will install when you quit.")
        return true
    }

    func updaterDidNotFindUpdate(_ updater:SPUUpdater,error:Error) {
        available = nil
        failure = nil
        finish("You’re up to date.")
    }

    func updater(_ updater:SPUUpdater,didAbortWithError error:Error) {
        guard !staged else { return }
        let problem = error as NSError
        if problem.domain == SUSparkleErrorDomain && problem.code == SUError.noUpdateError.rawValue { return }
        failure = problem.localizedDescription
        finish("The update couldn’t be installed. " + problem.localizedDescription)
    }

    func updater(_ updater:SPUUpdater,didFinishUpdateCycleFor updateCheck:SPUUpdateCheck,error:Error?) {
        onChange()
    }

    private func finish(_ text:String) {
        onChange()
        guard manual else { return }
        manual = false
        DispatchQueue.main.async { [weak self] in self?.onManualResult(text) }
    }
}
