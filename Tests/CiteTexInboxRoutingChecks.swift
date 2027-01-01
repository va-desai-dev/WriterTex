import Foundation
@testable import WriterTex

@main
struct CiteTexInboxRoutingChecks {
    static func main() {
        let override = "WRITERTEX_TEST_CITETEX_INBOX"
        let environment = ProcessInfo.processInfo.environment
        guard let home = environment["CFFIXED_USER_HOME"] else {
            fatalError("Run through Tests/run-checks.py with an isolated home")
        }
        var failures = 0
        func check(_ condition: Bool, _ message: String) {
            print("\(condition ? "PASS" : "FAIL"): \(message)")
            if !condition { failures += 1 }
        }

        // Sandboxed production apps also have CFFIXED_USER_HOME. It must never
        // redirect their captures away from the extension's App Group inbox.
        unsetenv(override)
        let shared = CiteTexInbox(appGroup: CiteTexInbox.writerTexAppGroup)?.fileURL
        check(CiteTexInbox.writerTex?.fileURL == shared,
              "A sandbox home alone still selects the shared App Group inbox")

        // Inspect paths only: this test must not write or drain the real inbox.
        let isolated = URL(fileURLWithPath: home).appendingPathComponent("ExplicitCaptureInbox")
        setenv(override, isolated.path, 1)
        check(CiteTexInbox.writerTex?.fileURL == isolated.appendingPathComponent(CiteTexInbox.filename),
              "An explicit test override isolates captures from the user's real inbox")
        exit(failures == 0 ? 0 : 1)
    }
}
