import AppKit
import CryptoKit
import Sparkle

// Disposable test app only. It never references the installed app or production defaults.
@MainActor final class FixtureDriver: NSObject, SPUUserDriver {
    let result: URL
    let mode: String
    init(result: URL, mode: String) { self.result = result; self.mode = mode }
    func finish(_ text: String) {
        try! text.write(to: result, atomically: true, encoding: .utf8)
        exit(0)
    }
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) { finish("unexpected permission prompt") }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if mode == "cancel" { reply(.dismiss); finish("cancelled") }
        else { reply(.install) }
    }
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) { acknowledgement(); finish("no update") }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let e = error as NSError
        acknowledgement(); finish("rejected: \(e.domain):\(e.code) \(e.localizedDescription)")
    }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() {}
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { reply(.install) }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func dismissUpdateInstallation() {}
}

@MainActor final class FixtureApp: NSObject, NSApplicationDelegate {
    var updater: SPUUpdater!
    var driver: FixtureDriver!
    let gate = UpdateController(isBusy: { false }, changed: {})
    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundle = Bundle.main
        let result = URL(fileURLWithPath: bundle.object(forInfoDictionaryKey: "FixtureResult") as! String)
        if let version = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           version == bundle.object(forInfoDictionaryKey: "FixtureTargetBuild") as? String {
            try! "installed and relaunched \(version)".write(to: result, atomically: true, encoding: .utf8)
            exit(0)
        }
        driver = FixtureDriver(result: result, mode: bundle.object(forInfoDictionaryKey: "FixtureMode") as! String)
        updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: driver, delegate: gate)
        do { try updater.start(); updater.checkForUpdates() }
        catch { driver.finish("startup error: \(error)") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { self.driver.finish("timeout") }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard gate.isPreparingToInstall else { driver.finish("installation bypassed restart gate") ; return .terminateCancel }
        return .terminateNow
    }
}

@main struct UpdateFixture {
    @MainActor static func main() throws {
        if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--make-test-key" {
            let key = Curve25519.Signing.PrivateKey()
            let file = URL(fileURLWithPath: CommandLine.arguments[2])
            try key.rawRepresentation.base64EncodedString().write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            try key.publicKey.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[3], atomically: true, encoding: .utf8)
            return
        }
        let app = NSApplication.shared
        let delegate = FixtureApp()
        app.setActivationPolicy(.accessory); app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}
