import Foundation
import CoreFoundation
import Darwin
import ThimletCore

enum SystemTweak: String, CaseIterable {
    case hiddenFiles, dockDelay, screenshotMarkup, hideMessages
    var title: String {
        switch self {
        case .hiddenFiles: return "Show hidden files in Finder"
        case .dockDelay: return "Remove hidden Dock reveal delay"
        case .screenshotMarkup: return "Show screenshot markup tools"
        case .hideMessages: return "Exclude Messages from Share menu"
        }
    }
}

struct SystemTweakState {
    let tweak: SystemTweak
    let isEnabled: Bool?
    let isAvailable: Bool
    let unavailableReason: String?
    let detail: String
}

enum SystemPreferenceError: LocalizedError {
    case unavailable(String)
    case operationFailed(String)
    var errorDescription: String? {
        switch self {
        case .unavailable(let message), .operationFailed(let message): return message
        }
    }
}

/// Reading or constructing this object never writes preferences or restarts an
/// app. Only apply/restore write: two allowlisted Apple keys and the exact
/// Messages Share-extension election documented by Apple's pluginkit(8).
@MainActor
final class SystemPreferences {
    private struct Key {
        let domain: String
        let name: String
    }
    private let ownershipDomain = "local.allen.PersonalBoost"
    // Foundation rejects init(suiteName:) when it equals the running app's
    // bundle identifier. Command-line checks have a different main bundle.
    private let ownDefaults: UserDefaults? = Bundle.main.bundleIdentifier == "local.allen.PersonalBoost"
        ? UserDefaults.standard : UserDefaults(suiteName: "local.allen.PersonalBoost")
    private let ownershipKey = "systemPreferenceOwnership.v1"
    private let messagesShareID = "com.apple.share.Messages.window"
    private var cachedMessagesElection: (value: PlugInKitElection, at: TimeInterval)?
    private(set) var lastRestoreReport = "No restoration has been requested."

    func invalidateCache() { cachedMessagesElection = nil }

    var states: [SystemTweakState] { SystemTweak.allCases.map(currentState(for:)) }

    func currentState(for tweak: SystemTweak) -> SystemTweakState {
        if tweak == .hideMessages {
            do {
                let election = try messagesElection(allowCache: true)
                return SystemTweakState(tweak: tweak, isEnabled: election == .ignore, isAvailable: true, unavailableReason: nil,
                    detail: "Messages Share extension election: \(election.rawValue). Uses Apple’s pluginkit for this exact extension only; AirDrop and Mail are unchanged. Disabling returns Messages to its system default election.")
            } catch {
                return SystemTweakState(tweak: tweak, isEnabled: nil, isAvailable: false, unavailableReason: error.localizedDescription, detail: error.localizedDescription)
            }
        }
        guard let key = descriptor(tweak) else {
            let reason = "Managed by background screenshot feature"
            return SystemTweakState(tweak: tweak, isEnabled: nil, isAvailable: false, unavailableReason: reason, detail: reason)
        }
        do {
            let value = try read(key, effective: true)
            let enabled = try enabledState(tweak, value: value)
            let reason = restriction(key)
            let explanation: String
            if tweak == .dockDelay {
                explanation = "\(key.domain) / \(key.name). Zero removes the reveal delay; Dock auto-hide is unchanged. Disabling removes the delay override. Dock may need to be relaunched."
            } else {
                explanation = "\(key.domain) / \(key.name). Existing Finder windows may need to be reopened or Finder relaunched."
            }
            return SystemTweakState(tweak: tweak, isEnabled: enabled, isAvailable: reason == nil, unavailableReason: reason, detail: reason ?? explanation)
        } catch {
            return SystemTweakState(tweak: tweak, isEnabled: nil, isAvailable: false, unavailableReason: error.localizedDescription, detail: error.localizedDescription)
        }
    }

    /// Applies a deliberate UI request. A no-op does not acquire ownership of
    /// an existing setting. Finder/Dock are never relaunched automatically.
    func apply(key tweak: SystemTweak, enabled: Bool) throws {
        if tweak == .hideMessages {
            try applyMessagesExclusion(enabled: enabled)
            return
        }
        let state = currentState(for: tweak)
        guard state.isAvailable, let key = descriptor(tweak) else {
            throw SystemPreferenceError.unavailable(state.unavailableReason ?? "This control is unavailable.")
        }
        let current = try freshValue(key)
        _ = try enabledState(tweak, value: current)
        let desired: PrefValue? = tweak == .hiddenFiles ? .bool(enabled) : (enabled ? .real(0) : nil)
        // Numeric zero encoded as an integer already has the requested effect.
        if enabled && tweak == .dockDelay && current?.numericValue == 0 { return }
        if tweak == .hiddenFiles && (current?.booleanValue ?? false) == enabled { return }
        var ledger = try loadOwnership()
        let previousLedger = ledger
        guard ledger.recordWrite(id: tweak.rawValue, current: current, desired: desired) else { return }
        // Persist recovery information before touching the target preference.
        try saveOwnership(ledger)
        guard try freshValue(key) == current else {
            try saveOwnership(previousLedger)
            throw SystemPreferenceError.operationFailed("\(tweak.title) changed outside Thimlet. Refresh Settings and try again.")
        }
        try write(desired, to: key)
    }

    /// Restores only keys whose current exact value still equals our last
    /// write. External edits/deletions relinquish ownership without a write.
    @discardableResult
    func restoreOwnedChanges() throws -> [SystemTweak] {
        var ledger = try loadOwnership()
        var restored: [SystemTweak] = []
        var preserved: [String] = []
        var failures: [String] = []
        for tweak in SystemTweak.allCases {
            guard ledger.records[tweak.rawValue] != nil, descriptor(tweak) != nil || tweak == .hideMessages else { continue }
            do {
                let current = try restorableValue(for: tweak)
                switch ledger.restoration(id: tweak.rawValue, current: current) {
                case .unowned: continue
                case .preserveExternal:
                    ledger.relinquish(id: tweak.rawValue)
                    try saveOwnership(ledger)
                    preserved.append(tweak.title)
                case .restore(let original):
                    guard try restorableValue(for: tweak) == current else {
                        throw SystemPreferenceError.operationFailed("The value changed during restoration; it was left alone.")
                    }
                    try restoreOriginal(original, for: tweak)
                    ledger.relinquish(id: tweak.rawValue)
                    try saveOwnership(ledger)
                    restored.append(tweak)
                }
            } catch { failures.append("\(tweak.title): \(error.localizedDescription)") }
        }
        lastRestoreReport = "Restored \(restored.count) owned setting(s). Preserved \(preserved.count) external change(s)."
        if !failures.isEmpty {
            lastRestoreReport += " " + failures.joined(separator: " ")
            throw SystemPreferenceError.operationFailed(lastRestoreReport)
        }
        return restored
    }

    private func descriptor(_ tweak: SystemTweak) -> Key? {
        switch tweak {
        case .hiddenFiles: return Key(domain: "com.apple.finder", name: "AppleShowAllFiles")
        case .dockDelay: return Key(domain: "com.apple.dock", name: "autohide-delay")
        case .screenshotMarkup, .hideMessages: return nil
        }
    }

    private func restorableValue(for tweak: SystemTweak) throws -> PrefValue? {
        if tweak == .hideMessages { return .string(try messagesElection().rawValue) }
        guard let key = descriptor(tweak) else { throw SystemPreferenceError.unavailable("This setting cannot be restored.") }
        if let reason = restriction(key) { throw SystemPreferenceError.unavailable(reason) }
        return try freshValue(key)
    }

    private func restoreOriginal(_ original: PrefValue?, for tweak: SystemTweak) throws {
        if tweak == .hideMessages {
            guard case .string(let raw) = original, let election = PlugInKitElection(rawValue: raw) else {
                throw SystemPreferenceError.operationFailed("The saved Messages election is invalid. Its settings were left unchanged.")
            }
            try writeMessagesElection(election)
            return
        }
        guard let key = descriptor(tweak) else { throw SystemPreferenceError.unavailable("This setting cannot be restored.") }
        _ = try enabledState(tweak, value: original)
        try write(original, to: key)
    }

    private func applyMessagesExclusion(enabled: Bool) throws {
        let current = try messagesElection()
        // An already ignored extension is a pre-existing setting, not ours.
        if (current == .ignore) == enabled { return }
        let desired: PlugInKitElection = enabled ? .ignore : .systemDefault
        var ledger = try loadOwnership()
        let previousLedger = ledger
        guard ledger.recordWrite(id: SystemTweak.hideMessages.rawValue, current: .string(current.rawValue), desired: .string(desired.rawValue)) else { return }
        try saveOwnership(ledger)
        guard try messagesElection() == current else {
            try saveOwnership(previousLedger)
            throw SystemPreferenceError.operationFailed("The Messages Share election changed outside Thimlet. Refresh Settings and try again.")
        }
        try writeMessagesElection(desired)
    }

    private func messagesElection(allowCache: Bool = false) throws -> PlugInKitElection {
        let now = ProcessInfo.processInfo.systemUptime
        if allowCache, let cached = cachedMessagesElection, now - cached.at < 10.0 {
            return cached.value
        }
        let listing = try runPlugInKit(["-m", "-i", messagesShareID])
        let parsed = try PlugInKitElection.parseListing(listing, identifier: messagesShareID)
        cachedMessagesElection = (parsed, now)
        return parsed
    }

    private func writeMessagesElection(_ election: PlugInKitElection) throws {
        cachedMessagesElection = nil
        _ = try runPlugInKit(["-e", election.rawValue, "-i", messagesShareID])
        guard try messagesElection() == election else {
            throw SystemPreferenceError.operationFailed("macOS did not confirm the Messages Share election. Recovery information was retained.")
        }
    }

    /// Constant executable and argument vectors, no shell. Each operation has
    /// a two-second deadline and at most 4 KiB accepted output per stream.
    private func runPlugInKit(_ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe(), errors = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + 2) != .success {
            process.terminate()
            if finished.wait(timeout: .now() + 0.3) != .success {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 0.3)
            }
            throw SystemPreferenceError.operationFailed("The Messages Share registry did not respond in time. Its state could not be confirmed.")
        }
        let stdout = output.fileHandleForReading.readData(ofLength: 4097)
        let stderr = errors.fileHandleForReading.readData(ofLength: 4097)
        guard stdout.count <= 4096, stderr.count <= 4096,
              let text = String(data: stdout, encoding: .utf8) else {
            throw SystemPreferenceError.operationFailed("The Messages Share registry returned an unsupported response. Its state could not be confirmed.")
        }
        guard process.terminationStatus == 0 else {
            let detail = String(data: stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown error"
            throw SystemPreferenceError.operationFailed("Could not query or update the Messages Share election: \(detail)")
        }
        return text
    }

    private func restriction(_ key: Key) -> String? {
        if CFPreferencesAppValueIsForced(key.name as CFString, key.domain as CFString) {
            return "This preference is managed by macOS or an administrator."
        }
        if CFPreferencesCopyValue(key.name as CFString, key.domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) != nil {
            return "A host-specific override controls this preference. Thimlet leaves that override unchanged."
        }
        return nil
    }

    private func enabledState(_ tweak: SystemTweak, value: PrefValue?) throws -> Bool {
        if value == nil { return false } // No explicit override: system default.
        if tweak == .hiddenFiles, let enabled = value?.booleanValue { return enabled }
        if tweak == .dockDelay, let delay = value?.numericValue, delay.isFinite, delay >= 0 { return delay == 0 }
        throw SystemPreferenceError.unavailable("\(tweak.title) has an unrecognized preference value. It was left unchanged.")
    }

    private func read(_ key: Key, effective: Bool = false) throws -> PrefValue? {
        let value = effective
            ? CFPreferencesCopyAppValue(key.name as CFString, key.domain as CFString)
            : CFPreferencesCopyValue(key.name as CFString, key.domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let value else { return nil }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            let type = String(cString: number.objCType)
            if type == "f" || type == "d" { return .real(number.doubleValue) }
            return .integer(number.int64Value)
        }
        if let string = value as? String { return .string(string) }
        throw SystemPreferenceError.unavailable("\(key.domain) / \(key.name) has an unsupported value type. It was left unchanged.")
    }

    private func freshValue(_ key: Key) throws -> PrefValue? {
        guard CFPreferencesSynchronize(key.domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw SystemPreferenceError.operationFailed("Could not refresh \(key.domain) preferences.")
        }
        return try read(key)
    }

    private func write(_ value: PrefValue?, to key: Key) throws {
        CFPreferencesSetValue(key.name as CFString, value?.foundationValue as CFPropertyList?, key.domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(key.domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost), try read(key) == value else {
            throw SystemPreferenceError.operationFailed("macOS did not confirm the write to \(key.domain) / \(key.name). Recovery information was retained.")
        }
    }

    private func loadOwnership() throws -> PrefOwnership {
        guard let ownDefaults else { throw SystemPreferenceError.operationFailed("Thimlet's settings store is unavailable. No system setting was changed.") }
        guard let stored = ownDefaults.persistentDomain(forName: ownershipDomain)?[ownershipKey] else { return PrefOwnership() }
        guard let data = stored as? Data else {
            throw SystemPreferenceError.operationFailed("Thimlet’s preference recovery record has an invalid type. No system setting was changed.")
        }
        do { return try PropertyListDecoder().decode(PrefOwnership.self, from: data) }
        catch { throw SystemPreferenceError.operationFailed("Thimlet’s preference recovery record could not be read. No system setting was changed.") }
    }

    private func saveOwnership(_ ledger: PrefOwnership) throws {
        guard let ownDefaults else { throw SystemPreferenceError.operationFailed("Thimlet's settings store is unavailable. No system setting was changed.") }
        let data = try PropertyListEncoder().encode(ledger)
        ownDefaults.set(data, forKey: ownershipKey)
        guard ownDefaults.synchronize(), ownDefaults.persistentDomain(forName: ownershipDomain)?[ownershipKey] as? Data == data else {
            throw SystemPreferenceError.operationFailed("Could not save Thimlet’s preference recovery record. Recovery information may be incomplete.")
        }
    }
}

private extension PrefValue {
    var foundationValue: Any {
        switch self {
        case .bool(let value): return NSNumber(value: value)
        case .integer(let value): return NSNumber(value: value)
        case .real(let value): return NSNumber(value: value)
        case .string(let value): return value
        }
    }
    var booleanValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .integer(0), .real(0): return false
        case .integer(1), .real(1): return true
        case .string(let value):
            switch value.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        default: return nil
        }
    }
    var numericValue: Double? {
        switch self {
        case .integer(let value): return Double(value)
        case .real(let value): return value
        case .string(let value): return Double(value)
        case .bool: return nil
        }
    }
}
