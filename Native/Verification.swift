import AppKit
import ApplicationServices

struct HostAccess: Equatable {
    let accessibility: Bool
    let pointer: Bool
    var ready: Bool { accessibility && pointer }

    static func current() -> HostAccess {
        let trusted = AXIsProcessTrusted()
        return HostAccess(accessibility:trusted,pointer:ControlPermission.pointerAllowed(trusted:trusted))
    }

    func shouldPromptOnLaunch(reviewed:Bool,hadControl:Bool,changedBuild:Bool) -> Bool {
        // A new ad-hoc signature can invalidate prior access while the
        // Settings switch still looks enabled. Prompt once for that build.
        // A person who only views windows never gets an upgrade prompt.
        !ready && (!reviewed || (hadControl && changedBuild))
    }

    // Invoked by first-run onboarding or a local control action. Both calls
    // can return before Settings applies a decision.
    func request() {
        if !accessibility {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        } else if !pointer {
            _ = CGRequestPostEventAccess()
        }
    }
}

// Verify the two authorizations separately. A real local event receipt
// is stronger than a green permissions switch, but is not evidence that
// every third-party view implements Accessibility.
@MainActor final class HostVerification: ObservableObject {
    enum Result: Equatable {
        case idle, needsControl, needsPointer, checking, passed, noReceipt, unsupported
    }

    @Published private(set) var access: HostAccess?
    @Published private(set) var result: Result = .idle
    private var monitor: Any?
    private var timer: Timer?
    private weak var target: NSWindow?
    private var previousMotion = false
    private var expected: Int64?
    private var pendingVerification = true
    private let read: () -> HostAccess
    private let deliver:(CGEvent) -> Void
    private let prompt:(HostAccess) -> Void
    @Published private var askedControl = false
    @Published private var askedPointer = false
    private var followingGrant = false

    init(deliver:@escaping (CGEvent) -> Void = { $0.postToPid(getpid()) },
         prompt:@escaping (HostAccess) -> Void = { $0.request() },
         read:@escaping () -> HostAccess = HostAccess.current) {
        self.prompt = prompt
        self.read = read
        self.deliver = deliver
    }

    func refresh() {
        let next = read()
        if access != next {
            stop()
            access = next
            result = .idle
            pendingVerification = true
        }
    }

    // Settings can return focus before TCC has propagated a grant or the
    // permissions sheet has become key. Wait for both. Test once per change.
    func returnedFromSettings() { pendingVerification = true }
    func verifyWhenReady(in panel:NSWindow?) {
        refresh()
        guard pendingVerification, access?.ready == true, result != .checking,
              let window = panel?.attachedSheet ?? panel, window.isVisible,
              !window.isMiniaturized, window.isKeyWindow, NSApp.isActive else { return }
        verify(in:panel)
    }

    // Each system prompt is allowed at most once per launch. If a request
    // has already been made, the local UI links straight to the settings.
    var needsSettings:Bool {
        guard let access,!access.ready else { return false }
        return access.accessibility ? askedPointer : askedControl
    }

    func request() {
        refresh()
        guard let access, !access.ready, !needsSettings else { return }
        pendingVerification = true
        followingGrant = true
        if !access.accessibility { askedControl = true }
        else { askedPointer = true }
        prompt(access)
        refresh()
    }

    func followGrant() {
        guard followingGrant, let access, access.accessibility else { return }
        followingGrant = false
        if !access.pointer && !askedPointer {
            request()
            followingGrant = false
        }
    }

    func cancelRequest() {
        followingGrant = false
        stop()
        pendingVerification = true
    }

    func verify(in panel:NSWindow?) {
        stop()
        refresh()
        pendingVerification = false
        guard let access, access.accessibility else { result = .needsControl; return }
        guard access.pointer else { result = .needsPointer; return }
        guard WindowPointer.supported else { result = .unsupported; return }
        let window = panel?.attachedSheet ?? panel
        guard let window, window.isVisible, !window.isMiniaturized, window.windowNumber > 0,
              NSApp.isActive, window.isKeyWindow,
              let top = NSScreen.screens.first?.frame.maxY else {
            result = .noReceipt
            return
        }
        let point = CGPoint(x:window.frame.midX,y:top-window.frame.midY)
        let frame = CGRect(x:window.frame.minX,y:top-window.frame.maxY,width:window.frame.width,height:window.frame.height)
        let destination = WindowTarget(pid:getpid(),id:CGWindowID(window.windowNumber),app:"Twinpoint",
                                       bundle:Bundle.main.bundleIdentifier ?? "",bounds:frame)
        guard let motion = WindowPointer.mouse(.mouseMoved,at:point,target:destination,number:1,clicks:1) else {
            result = .noReceipt
            return
        }
        let token = Int64.random(in:1...Int64.max)
        motion.setIntegerValueField(.eventSourceUserData,value:token)
        beginReceipt(in:window,token:token)
        // No clicks, cursor warps or global event taps. The destination
        // is always this process, never a shared app or a peer-supplied ID.
        if expected == token && read().ready { deliver(motion) }
        else { finish(received:false) }
    }

    private func beginReceipt(in window:NSWindow,token:Int64) {
        target = window
        previousMotion = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        expected = token
        result = .checking
        let number = window.windowNumber
        monitor = NSEvent.addLocalMonitorForEvents(matching:.mouseMoved) { [weak self] event in
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) == token else { return event }
            let correct = event.windowNumber == number
            // Don't remove the AppKit monitor from its own handler.
            DispatchQueue.main.async {
                if self?.expected == token { self?.finish(received:correct) }
            }
            return nil
        }
        let deadline = Timer(timeInterval:1.5,repeats:false) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.expected == token { self?.finish(received:false) }
            }
        }
        timer = deadline
        RunLoop.main.add(deadline,forMode:.common)
    }

    private func finish(received:Bool) {
        stop()
        refresh()
        if access?.accessibility != true { result = .needsControl }
        else if access?.pointer != true { result = .needsPointer }
        else { result = received ? .passed : .noReceipt }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        if let target { target.acceptsMouseMovedEvents = previousMotion }
        target = nil
        expected = nil
        if result == .checking { result = .idle }
    }

    #if NATIVE_TEST
    func listenForTest(in window:NSWindow,token:Int64) { beginReceipt(in:window,token:token) }
    #endif
}
