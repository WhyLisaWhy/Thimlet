import AppKit
import Sparkle

/// Sparkle owns verification, downloads, replacement and relaunch. No GitHub credentials.
@MainActor
final class UpdateController: NSObject, SPUUpdaterDelegate {
    private var sparkle: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?
    private let isBusy: () -> Bool
    private let changed: () -> Void
    private var installationTimer: Timer?
    private(set) var isPreparingToInstall = false
    private(set) var status = "Check when you’re ready. Updates ask before installing."
    var canCheck: Bool { sparkle?.updater.canCheckForUpdates == true && !isPreparingToInstall }
    var automaticChecks: Bool { sparkle?.updater.automaticallyChecksForUpdates ?? false }
    var isConfigured: Bool { sparkle != nil }

    init(isBusy: @escaping () -> Bool, changed: @escaping () -> Void) {
        self.isBusy = isBusy
        self.changed = changed
        super.init()
    }

    func start() {
        guard sparkle == nil else { return }
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else {
            status = "Updates aren’t configured for this development build."
            changed()
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        sparkle = controller
        do {
            try controller.updater.start()
            observation = controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.changed() }
            }
        } catch {
            sparkle = nil
            status = "Updates couldn’t start: \(error.localizedDescription)"
        }
        changed()
    }

    func checkForUpdates() {
        guard canCheck else { return }
        status = "Checking for updates…"; changed()
        sparkle?.checkForUpdates(nil)
    }

    func setAutomaticChecks(_ enabled: Bool) {
        sparkle?.updater.automaticallyChecksForUpdates = enabled
        changed()
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        status = "Version \(item.displayVersionString) is available."; changed()
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if !isPreparingToInstall {
            if let error = error as NSError? {
                if error.domain == SUSparkleErrorDomain && error.code == SUError.noUpdateError.rawValue {
                    status = "You’re up to date."
                } else {
                    status = "Thimlet couldn’t complete the update check or installation. Try again later or choose View releases on GitHub… for a manual download."
                }
            } else {
                status = "Update check finished."
            }
        }
        changed()
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        postponeInstallation(installHandler)
    }

    /// Freeze new Services before draining existing work; never quit halfway through a write.
    func postponeInstallation(_ install: @escaping () -> Void) -> Bool {
        isPreparingToInstall = true
        guard isBusy() else { return false }
        status = "Finishing your current file actions before restarting…"; changed()
        installationTimer?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                guard !self.isBusy() else { return }
                timer.invalidate(); self.installationTimer = nil
                install()
            }
        }
        installationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        installationTimer?.invalidate(); installationTimer = nil
        isPreparingToInstall = false
        changed()
    }
}
