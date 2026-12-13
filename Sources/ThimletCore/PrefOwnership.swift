import Foundation

/// The scalar types used by the supported Apple preference keys. Keeping the
/// original type avoids treating an external integer write as our Boolean.
public enum PrefValue: Codable, Equatable {
    case bool(Bool)
    case integer(Int64)
    case real(Double)
    case string(String)
}

/// Apple pluginkit(8) documents these restorable election values and the
/// corresponding listing markers. Debug, superseded and unknown are rejected.
public enum PlugInKitElection: String, Codable {
    case use, ignore
    case systemDefault = "default"
    public static func parseListing(_ listing: String, identifier: String) throws -> PlugInKitElection {
        let escaped = NSRegularExpression.escapedPattern(for: identifier)
        let pattern = "^[ \\t]*([-+!?=]?)[ \\t]*" + escaped + "\\([^()\\r\\n]+\\)(?:[ \\t]+[^\\r\\n]*)?$"
        let expression = try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        let range = NSRange(listing.startIndex..<listing.endIndex, in: listing)
        let matches = expression.matches(in: listing, range: range)
        guard matches.count == 1, let markerRange = Range(matches[0].range(at: 1), in: listing) else {
            throw PlugInKitElectionError.unavailable
        }
        switch listing[markerRange] {
        case "+": return .use
        case "-": return .ignore
        case "": return .systemDefault
        default: throw PlugInKitElectionError.unavailable
        }
    }
}

public enum PlugInKitElectionError: LocalizedError {
    case unavailable
    public var errorDescription: String? {
        "The exact Messages Share extension is missing, ambiguous, or has an unsupported election state. Its settings were left unchanged."
    }
}

/// Compare-before-restore ownership. It cannot detect an external write that
/// happens to put back the identical value; preferences offer no writer token.
public struct PrefOwnership: Codable {
    public struct Change: Codable, Equatable {
        public let original: PrefValue?
        public let written: PrefValue?
    }
    public enum Restoration: Equatable {
        case unowned
        case preserveExternal
        case restore(PrefValue?)
    }
    public private(set) var records: [String: Change] = [:]
    public init() {}
    @discardableResult
    public mutating func recordWrite(id: String, current: PrefValue?, desired: PrefValue?) -> Bool {
        // A repeated request must not claim an already configured setting.
        guard current != desired else { return false }
        let original: PrefValue?
        if let change = records[id], current == change.written {
            original = change.original
        } else {
            // The caller explicitly reapplied after an outside edit. This
            // outside value is now the one a later restore must preserve.
            original = current
        }
        records[id] = Change(original: original, written: desired)
        return true
    }
    public func restoration(id: String, current: PrefValue?) -> Restoration {
        guard let change = records[id] else { return .unowned }
        guard current == change.written else { return .preserveExternal }
        return .restore(change.original)
    }
    public mutating func relinquish(id: String) { records.removeValue(forKey: id) }
}
