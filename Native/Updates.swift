import AppKit
import Foundation

// An in-memory implementation lets tests exercise relaunch without writing
// to the app's preferences or scheduling a network request.
protocol UpdatePreferences: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}
extension UserDefaults: UpdatePreferences {}

private final class NoReleaseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class UpdateChecker {
    private static let enabledKey = "updates.automatic"
    private static let dateKey = "updates.lastCheck"
    private static let pendingKey = "updates.pendingVersion"
    private static let day: TimeInterval = 24 * 60 * 60
    private let preferences: UpdatePreferences
    private let installed: String
    private var started = false
    private var manual = false
    private var timer: Timer?
    private var wake: NSObjectProtocol?
    private var request: Task<Void,Never>?

    var onChange: () -> Void = {}
    var onManualResult: (String) -> Void = { _ in }
    var checking: Bool { request != nil }
    private(set) var available: String?
    var automatic: Bool {
        get { preferences.object(forKey:Self.enabledKey) as? Bool ?? true }
        set {
            guard newValue != automatic else { return }
            preferences.set(newValue,forKey:Self.enabledKey)
            if !newValue && !manual { cancelRequest() }
            schedule()
            onChange()
        }
    }

    convenience init() {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        self.init(installed:version,preferences:UserDefaults.standard)
    }

    init(installed: String, preferences: UpdatePreferences) {
        self.installed = installed
        self.preferences = preferences
        if let cached = preferences.object(forKey:Self.pendingKey) as? String,
           Self.newer(cached,than:installed) { available = cached }
    }

    func start() {
        guard !started else { return }
        started = true
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,
                                                                 object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.schedule() }
        }
        schedule()
    }

    func stop() {
        started = false
        timer?.invalidate()
        timer = nil
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        wake = nil
        cancelRequest()
    }

    private func cancelRequest() {
        request?.cancel()
        request = nil
        manual = false
    }

    func checkNow() {
        manual = true
        check()
    }

    func openRelease() {
        guard let available, Self.newer(available,than:installed),
              let url = Self.releaseURL(available) else { return }
        NSWorkspace.shared.open(url)
    }

    // One-shot timers plus an absolute persisted date cover sleep, quit,
    // launch and a clock correction into the past without repeated polls.
    func nextCheck(after now: Date) -> Date {
        guard let last = preferences.object(forKey:Self.dateKey) as? Date, last <= now else { return now }
        return max(now,last.addingTimeInterval(Self.day))
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard started, automatic, !checking else { return }
        let now = Date()
        let next = nextCheck(after:now)
        guard next > now else { check(); return }
        let pending = Timer(fire:next,interval:0,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.schedule() }
        }
        timer = pending
        RunLoop.main.add(pending,forMode:.common)
    }

    private func check() {
        // A manual check arriving during a scheduled one joins that request.
        guard !checking else { return }
        timer?.invalidate()
        timer = nil
        request = Task { [weak self] in
            let version = try? await Self.fetchLatest()
            guard !Task.isCancelled, let self else { return }
            let notify = self.manual
            self.manual = false
            self.request = nil
            let message = self.record(version,at:Date())
            self.schedule()
            self.onChange()
            if notify { self.onManualResult(message) }
        }
        onChange()
    }

    // Retain the last known update when offline. Store only the date, an
    // opt-out preference and a validated version. Never store response URLs.
    @discardableResult
    func record(_ version: String?, at date: Date) -> String {
        preferences.set(date,forKey:Self.dateKey)
        guard let version, Self.components(version) != nil, Self.components(installed) != nil else {
            return "Couldn’t check GitHub for a stable Mac release. Please try again later."
        }
        available = Self.newer(version,than:installed) ? version : nil
        preferences.set(available,forKey:Self.pendingKey)
        if let available { return "Twinpoint \(available) is available. Open the release from the Twinpoint menu." }
        return "Twinpoint \(installed) is up to date."
    }

    private nonisolated static func components(_ version: String) -> [Int]? {
        guard version.utf8.count <= 59 else { return nil }
        let fields = version.split(separator:".",omittingEmptySubsequences:false)
        guard fields.count == 3 else { return nil }
        var numbers = [Int]()
        for field in fields {
            guard field.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(field), String(value) == field else { return nil }
            numbers.append(value)
        }
        return numbers
    }

    nonisolated static func newer(_ version: String, than installed: String) -> Bool {
        guard let latest = components(version), let current = components(installed) else { return false }
        return current.lexicographicallyPrecedes(latest)
    }

    private nonisolated static let releases = "https://github.com/aleksanderJunge/Twinpoint/releases"
    nonisolated static func releaseURL(_ version: String) -> URL? {
        guard components(version) != nil else { return nil }
        return URL(string:"\(releases)/tag/v\(version)")
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let state: String?
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    nonisolated static func validatedVersion(_ data: Data) -> String? {
        guard let info = try? JSONDecoder().decode(Release.self,from:data),
              !info.draft, !info.prerelease, info.tag_name.hasPrefix("v") else { return nil }
        let version = String(info.tag_name.dropFirst())
        let name = "Twinpoint-Mac.zip"
        let expected = "\(releases)/download/\(info.tag_name)/\(name)"
        guard components(version) != nil, info.assets.contains(where: {
            $0.name == name && $0.browser_download_url == expected && ($0.state == nil || $0.state == "uploaded")
        }) else { return nil }
        return version
    }

    // Read public release metadata only. Never follow redirects, download
    // an asset, replace the app or open a browser as a side effect.
    nonisolated static func fetchLatest() async throws -> String {
        let url = URL(string:"https://api.github.com/repos/aleksanderJunge/Twinpoint/releases/latest")!
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        let session = URLSession(configuration:config,delegate:NoReleaseRedirects(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var query = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
        query.httpMethod = "GET"
        query.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        query.setValue("Twinpoint-UpdateChecker",forHTTPHeaderField:"User-Agent")
        let (stream,response) = try await session.bytes(for:query)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else {
            throw URLError(.badServerResponse)
        }
        let limit = 1_048_576
        guard http.expectedContentLength <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let value = validatedVersion(data) else { throw URLError(.cannotParseResponse) }
        return value
    }
}
