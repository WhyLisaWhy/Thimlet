import Foundation
public struct ScreenshotMarkupGate {
    public enum Decision { case wait, open, alreadyOpen }
    private var collapsedSince: TimeInterval?
    public init() {}
    public mutating func observe(buttonValue: Double?, visibleToolCount: Int?, now: TimeInterval) -> Decision {
        if buttonValue == 1 || (visibleToolCount ?? 0) >= 2 { return .alreadyOpen }
        if buttonValue == 0 { return .open }
        guard buttonValue == nil, visibleToolCount == 0 else { collapsedSince = nil; return .wait }
        guard let collapsedSince else { self.collapsedSince = now; return .wait }
        return now - collapsedSince >= 0.12 ? .open : .wait
    }
}
import CoreGraphics

public struct ClipboardExpiry {
    private var generation: Int
    private var copiedAt: TimeInterval
    private var expired = false
    public init(changeCount: Int, now: TimeInterval) {
        generation = changeCount; copiedAt = now
    }
    public mutating func shouldClear(changeCount: Int, now: TimeInterval) -> Bool {
        if changeCount != generation {
            generation = changeCount; copiedAt = now; expired = false
            return false
        }
        guard !expired, now - copiedAt >= 60 else { return false }
        expired = true
        return true
    }
}

public enum WindowGeometry {
    public static func bestScreen(for window: CGRect, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let areas = screens.map { screen -> CGFloat in
            let r = screen.intersection(window)
            return r.isNull ? 0 : r.width * r.height
        }
        if let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 { return best }
        return screens.indices.min {
            let a = screens[$0], b = screens[$1]
            return hypot(a.midX - window.midX, a.midY - window.midY) < hypot(b.midX - window.midX, b.midY - window.midY)
        }
    }
    public static func accessibilityFrame(cocoaFrame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: cocoaFrame.minX, y: primaryTop - cocoaFrame.maxY, width: cocoaFrame.width, height: cocoaFrame.height)
    }
    public static func visibleRestore(_ saved: CGRect, screens: [CGRect]) -> CGRect {
        guard let index = bestScreen(for: saved, screens: screens) else { return saved }
        let screen = screens[index]
        let width = min(saved.width, screen.width), height = min(saved.height, screen.height)
        return CGRect(x: min(max(saved.minX, screen.minX), screen.maxX - width),
                      y: min(max(saved.minY, screen.minY), screen.maxY - height), width: width, height: height)
    }
}

public enum AppleScriptLiteral {
    public static func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n") + "\""
    }
}

public enum InputPolicy {
    public static func allowFinderNewFile(bundle: String?, focusedRole: String?, focusedSubrole: String?, valueIsSettable: Bool) -> Bool {
        guard bundle == "com.apple.finder", let role = focusedRole, !valueIsSettable else { return false }
        let editable = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXSecureTextField"]
        return !editable.contains(role) && !editable.contains(focusedSubrole ?? "")
    }
}

public struct RuntimeConflictPolicy {
    public private(set) var isActive = false
    public init() {}
    public mutating func start(conflictRunning: Bool) -> Bool { isActive = !conflictRunning; return isActive }
    public mutating func stop() { isActive = false }
    public mutating func applicationLaunched(bundle: String?) -> Bool {
        guard isActive, bundle == "com.sindresorhus.Supercharge" else { return false }
        isActive = false
        return true
    }
}
