import Foundation

private struct PreferenceCheckFailure: Error, CustomStringConvertible { let description: String }
private func requirePreference(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    if try value() == false { throw PreferenceCheckFailure(description: message) }
}

func runPreferenceChecks() throws {
    var ownership = PrefOwnership()
    try requirePreference(!ownership.recordWrite(id: "unchanged", current: .bool(true), desired: .bool(true)), "An unchanged value acquired ownership")
    try requirePreference(ownership.records.isEmpty, "An unchanged preference left a restoration record")

    try requirePreference(ownership.recordWrite(id: "absent", current: nil, desired: .bool(true)), "An absent preference could not be set")
    try requirePreference(ownership.restoration(id: "absent", current: .bool(true)) == .restore(nil), "Restoration must remove a key that was originally absent")
    try requirePreference(ownership.restoration(id: "absent", current: .bool(false)) == .preserveExternal, "Restoration overwrote an externally changed value")
    try requirePreference(ownership.restoration(id: "absent", current: nil) == .preserveExternal, "Restoration overwrote an externally deleted key")

    _ = ownership.recordWrite(id: "delay", current: .real(0.7), desired: .real(0))
    _ = ownership.recordWrite(id: "delay", current: .real(0), desired: nil)
    try requirePreference(ownership.restoration(id: "delay", current: nil) == .restore(.real(0.7)), "A second app write discarded the first original value")

    _ = ownership.recordWrite(id: "delay", current: .real(0.3), desired: .real(0))
    try requirePreference(ownership.restoration(id: "delay", current: .real(0)) == .restore(.real(0.3)), "Explicit reapplication did not preserve the intervening external value")
    ownership.relinquish(id: "delay")
    try requirePreference(ownership.restoration(id: "delay", current: .real(0)) == .unowned, "A relinquished preference still claimed ownership")

    let persisted = try PropertyListEncoder().encode(ownership)
    let reopened = try PropertyListDecoder().decode(PrefOwnership.self, from: persisted)
    try requirePreference(reopened.restoration(id: "absent", current: .bool(true)) == .restore(nil), "Ownership did not survive persistence")
    try requirePreference(reopened.restoration(id: "absent", current: .integer(1)) == .preserveExternal, "A different preference type was treated as the owned value")
    try requirePreference(reopened.restoration(id: "unknown", current: nil) == .unowned, "An unowned key could be restored")
    let messageID = "com.apple.share.Messages.window"
    try requirePreference(try PlugInKitElection.parseListing("-    com.apple.share.Messages.window(871)\n", identifier: messageID) == .ignore, "An ignored Messages extension was not recognized")
    try requirePreference(try PlugInKitElection.parseListing("+    com.apple.share.Messages.window(871)\n", identifier: messageID) == .use, "An explicitly enabled Messages extension was not recognized")
    try requirePreference(try PlugInKitElection.parseListing("     com.apple.share.Messages.window(871)\n", identifier: messageID) == .systemDefault, "An unmarked default election was not preserved")
    for listing in [
        "- com.apple.share.Mail.compose(871)\n",
        "- com.apple.share.Messages.window.evil(871)\n",
        "? com.apple.share.Messages.window(871)\n",
        "! com.apple.share.Messages.window(871)\n",
        "= com.apple.share.Messages.window(871)\n",
        "- com.apple.share.Messages.window(871)\n+ com.apple.share.Messages.window(872)\n",
        "match: Connection invalid\n", ""] {
        var rejected = false
        do { _ = try PlugInKitElection.parseListing(listing, identifier: messageID) }
        catch { rejected = true }
        try requirePreference(rejected, "An ambiguous, unsupported, or unrelated PlugInKit result was accepted: \(listing)")
    }
    var shareOwnership = PrefOwnership()
    try requirePreference(!shareOwnership.recordWrite(id: "hideMessages", current: .string("ignore"), desired: .string("ignore")), "An existing Messages exclusion acquired ownership")
    _ = shareOwnership.recordWrite(id: "hideMessages", current: .string("default"), desired: .string("ignore"))
    try requirePreference(shareOwnership.restoration(id: "hideMessages", current: .string("ignore")) == .restore(.string("default")), "The original default Share election was lost")
    try requirePreference(shareOwnership.restoration(id: "hideMessages", current: .string("use")) == .preserveExternal, "An external Share election was overwritten")
    print("PASS: preference no-op ownership, absent-key restoration, external edits/deletion, repeated writes, reapplication, persistence, exact value types")
}
