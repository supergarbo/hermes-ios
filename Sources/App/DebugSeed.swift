import Foundation

// DEBUG-only test seeder. When the app is launched with HERMES_SEED_LOOPBACK=1
// and a key path in HERMES_SEED_KEY_PATH, it creates a single connection pointing
// at a loopback Hermes host (127.0.0.1:2222) and stores the key in the Keychain.
// Used to drive the real UI against real Hermes for verification screenshots.
// Never compiled into release builds.
enum DebugSeed {
    static func seedIfRequested(into store: ConnectionStore) -> [ConnectionProfile]? {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        guard env["HERMES_SEED_LOOPBACK"] == "1" else { return nil }
        guard let keyPath = env["HERMES_SEED_KEY_PATH"],
              let pem = try? String(contentsOfFile: keyPath, encoding: .utf8) else { return nil }
        let user = env["HERMES_SEED_USER"] ?? NSUserName()

        // Reuse a stable account id so repeated launches don't pile up Keychain items.
        let ref = "seed-loopback"
        _ = try? KeychainStore.set(pem, for: ref)

        let profile = ConnectionProfile(
            label: "Loopback Hermes",
            sshHost: "127.0.0.1",
            sshPort: 2222,
            sshUser: user,
            authKind: .key,
            authRef: ref
        )
        store.save([profile])
        return [profile]
        #else
        return nil
        #endif
    }
}
