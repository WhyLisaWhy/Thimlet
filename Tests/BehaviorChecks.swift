import Foundation
import CoreGraphics

private struct BehaviorFailure: Error, CustomStringConvertible { let description: String }
private func requireBehavior(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw BehaviorFailure(description: message) }
}
func runBehaviorChecks() throws {
    var expiry = ClipboardExpiry(changeCount: 1, now: 0)
    try requireBehavior(!expiry.shouldClear(changeCount: 1, now: 59), "Clipboard cleared too soon")
    try requireBehavior(!expiry.shouldClear(changeCount: 2, now: 60), "Fresh copy cleared by stale expiry")
    try requireBehavior(!expiry.shouldClear(changeCount: 2, now: 119), "Reset expiry cleared too soon")
    try requireBehavior(expiry.shouldClear(changeCount: 2, now: 120), "Clipboard never expired")
    try requireBehavior(!expiry.shouldClear(changeCount: 2, now: 121), "Expiry repeated without a new copy")
    let screens = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: -100, width: 1440, height: 900)]
    try requireBehavior(WindowGeometry.bestScreen(for: CGRect(x: 2000, y: 20, width: 800, height: 600), screens: screens) == 1, "Wrong display selected")
    try requireBehavior(WindowGeometry.bestScreen(for: CGRect(x: -1000, y: 0, width: 50, height: 50), screens: screens) == 0, "Offscreen window selects distant display")
    try requireBehavior(WindowGeometry.bestScreen(for: .zero, screens: []) == nil, "Empty screen list must not index")
    let frame = WindowGeometry.accessibilityFrame(cocoaFrame: CGRect(x: 1920, y: -100, width: 1440, height: 860), primaryTop: 1080)
    try requireBehavior(frame == CGRect(x: 1920, y: 320, width: 1440, height: 860), "Wrong top-left coordinate conversion")
    try requireBehavior(WindowGeometry.visibleRestore(CGRect(x: 2200, y: 10, width: 800, height: 600), screens: [CGRect(x: 0, y: 25, width: 1920, height: 1055)]) == CGRect(x: 1120, y: 25, width: 800, height: 600), "Removed display strands restored window")
    try requireBehavior(AppleScriptLiteral.quote("a\"b\\c\nd") == "\"a\\\"b\\\\c\\nd\"", "AppleScript string escaping permits injection")
    try requireBehavior(InputPolicy.allowFinderNewFile(bundle: "com.apple.finder", focusedRole: "AXOutline", focusedSubrole: nil, valueIsSettable: false), "Finder file view shortcut lost")
    for role in ["AXTextField", "AXTextArea", "AXComboBox"] {
        try requireBehavior(!InputPolicy.allowFinderNewFile(bundle: "com.apple.finder", focusedRole: role, focusedSubrole: nil, valueIsSettable: false), "Text-entry Option+N swallowed")
    }
    try requireBehavior(!InputPolicy.allowFinderNewFile(bundle: "com.apple.finder", focusedRole: nil, focusedSubrole: nil, valueIsSettable: false), "Unknown focus must pass through")
    try requireBehavior(!InputPolicy.allowFinderNewFile(bundle: "other.app", focusedRole: "AXOutline", focusedSubrole: nil, valueIsSettable: false), "Non-Finder shortcut swallowed")
    var policy = RuntimeConflictPolicy()
    try requireBehavior(!policy.start(conflictRunning: true), "Original-first startup conflict ignored")
    try requireBehavior(policy.start(conflictRunning: false), "Clear startup rejected")
    try requireBehavior(!policy.applicationLaunched(bundle: "other.app"), "Unrelated launch pauses app")
    try requireBehavior(policy.applicationLaunched(bundle: "com.sindresorhus.Supercharge") && !policy.isActive, "Late original launch leaves both running")
    var markup = ScreenshotMarkupGate()
    try requireBehavior(markup.observe(buttonValue: 1, visibleToolCount: nil, now: 0) == .alreadyOpen, "Enabled legacy Markup toggle would be hidden")
    try requireBehavior(markup.observe(buttonValue: 0, visibleToolCount: 0, now: 0) == .open, "Disabled legacy Markup toggle would not open")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: 2, now: 0) == .alreadyOpen, "Visible Markup tools would be toggled closed")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: nil, now: 0) == .wait, "Incomplete preview tree caused a blind press")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: 1, now: 0) == .wait, "Partially loaded toolbar caused a blind press")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: 0, now: 1) == .wait, "New preview was pressed before its toolbar settled")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: 0, now: 1.05) == .wait, "Preview settling interval was skipped")
    try requireBehavior(markup.observe(buttonValue: nil, visibleToolCount: 0, now: 1.2) == .open, "macOS 27's stateless Markup button never opened after a stable collapsed preview")
    print("PASS: clipboard expiry/reset, one-shot clearing, display selection, AX coordinates, script escaping")
}
