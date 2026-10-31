import AppKit
import PersonalBoostCore
if CommandLine.arguments.contains("--list-services") {
    let records = ServiceAction.allCases.map { ["id": $0.rawValue, "title": $0.title] }
    let data = try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: data, as: UTF8.self))
} else if CommandLine.arguments.contains("--check-preferences") {
    MainActor.assumeIsolated {
        let preferences = SystemPreferences()
        let states = preferences.states.map { state -> [String: Any] in
            ["id": state.tweak.rawValue, "available": state.isAvailable, "enabled": state.isEnabled as Any? ?? NSNull()]
        }
        let result: [String: Any] = ["bundleIdentifier": Bundle.main.bundleIdentifier ?? "", "initialized": true, "states": states]
        let data = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let controller = AppController()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        app.run()
    }
}
