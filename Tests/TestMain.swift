import Foundation
@main struct CoreChecks {
    static func main() {
        do {
            try runBehaviorChecks()
            #if FILE_CHECKS
            try runFileOperationChecks()
            #endif
            #if PREFERENCE_CHECKS
            try runPreferenceChecks()
            #endif
            print("ALL CHECKS PASSED")
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
}
