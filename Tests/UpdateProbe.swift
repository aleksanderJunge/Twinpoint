// Built only for Tools/verify-updates.py. The probe never uses Twinpoint's
// production signing key, bundle identity, preferences, URLs or live app.
import AppKit
import CryptoKit

@main @MainActor final class UpdateProbe:NSObject, NSApplicationDelegate {
    let updates=UpdateChecker()
    var quitting=false

    static func main() {
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--test-key" {
            let key=Curve25519.Signing.PrivateKey()
            let file=URL(fileURLWithPath:CommandLine.arguments[2])
            try! key.rawRepresentation.base64EncodedData().write(to:file,options:.withoutOverwriting)
            print(key.publicKey.rawRepresentation.base64EncodedString())
            return
        }
        setbuf(stdout,nil)
        let app=NSApplication.shared
        let probe=UpdateProbe()
        app.setActivationPolicy(.accessory)
        app.delegate=probe
        withExtendedLifetime(probe) { app.run() }
    }

    func applicationDidFinishLaunching(_ note:Notification) {
        guard Bundle.main.bundleIdentifier?.hasPrefix("local.twinpoint.updateprobe.") == true,
              Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String == "1" else {
            print("UNEXPECTED RELAUNCH")
            exit(20)
        }
        updates.onChange = { [weak self] in self?.changed() }
        print("START")
        updates.start()
        DispatchQueue.main.asyncAfter(deadline:.now()+50) {
            print("TIMEOUT")
            NSApp.terminate(nil)
        }
    }
    func changed() {
        guard !quitting else { return }
        if let reason=updates.failure {
            print("REJECTED",reason)
            quitting = true
            DispatchQueue.main.async { NSApp.terminate(nil) }
        } else if updates.staged {
            quitting = true
            print("STAGED")
            DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
                let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
                let info = try? PropertyListSerialization.propertyList(from:Data(contentsOf:url),format:nil) as? [String:Any]
                guard info?["CFBundleVersion"] as? String == "1" else { print("EARLY REPLACE"); exit(21) }
                print("QUITTING OLD BUILD")
                NSApp.terminate(nil)
            }
        } else if let available=updates.available { print("FOUND",available) }
    }
}
