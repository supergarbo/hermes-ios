import XCTest
@testable import HermesiOS

// End-to-end test against a REAL Hermes host reached over loopback SSH. Gated on
// HERMES_LIVE_TEST=1 so CI/normal runs skip it. Setup (host side):
//   * a user sshd on 127.0.0.1:2222 with pubkey auth
//   * a real ~/.hermes on that account
//   * env: HERMES_LIVE_KEY_PATH (OpenSSH private key), HERMES_LIVE_USER
// It drives the app's actual SSHTransport + RemoteHermesService (not the spike),
// proving the full Phase 1/2 stack works against live Hermes.
final class LiveHermesTests: XCTestCase {
    private func env(_ k: String) -> String? {
        let v = ProcessInfo.processInfo.environment[k]
        return (v?.isEmpty == false) ? v : nil
    }

    func testLiveDiscoveryOverLoopback() async throws {
        guard env("HERMES_LIVE_TEST") == "1" else {
            throw XCTSkip("Set HERMES_LIVE_TEST=1 (+ loopback sshd) to run the live test.")
        }
        let user = env("HERMES_LIVE_USER") ?? NSUserName()
        let keyPath = try XCTUnwrap(env("HERMES_LIVE_KEY_PATH"), "HERMES_LIVE_KEY_PATH required")
        let pem = try String(contentsOfFile: keyPath, encoding: .utf8)

        let profile = ConnectionProfile(
            label: "Loopback Hermes",
            sshHost: "127.0.0.1",
            sshPort: 2222,
            sshUser: user,
            authKind: .key,
            authRef: "live-test"
        )
        let credential = SSHCredential(material: .privateKeyPEM(pem, passphrase: nil))

        // Isolated host-key store so the test never touches app state.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("live-hostkeys-\(UUID().uuidString).json")
        let hostKeys = HostKeyStore(url: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let transport = SSHTransport(connection: profile, credential: credential, hostKeyStore: hostKeys)
        let hermes = RemoteHermesService(sshTransport: transport)

        // Probe a trivial exec first to isolate transport vs payload issues.
        let probe = try await transport.execute(remoteCommand: "echo probe-ok")
        XCTAssertEqual(probe.exitCode, 0, "probe stderr=\(probe.stderr)")
        XCTAssertTrue(probe.stdout.contains("probe-ok"), "probe stdout=\(probe.stdout)")

        let discovery = try await hermes.discover(connection: profile)

        // Real Hermes v0.17.0 resolves a home under ~/.hermes and reports paths.
        XCTAssertTrue(discovery.remoteHome.contains("~") || discovery.remoteHome.hasPrefix("/"),
                      "Expected a resolved remote home, got \(discovery.remoteHome)")
        XCTAssertTrue(discovery.hermesHome.contains(".hermes"),
                      "Expected a .hermes home, got \(discovery.hermesHome)")

        // Also exercise a raw exec round-trip through the real transport.
        let echo = try await transport.execute(remoteCommand: "echo hermes-live-ok")
        XCTAssertEqual(echo.exitCode, 0)
        XCTAssertTrue(echo.stdout.contains("hermes-live-ok"))

        // And confirm non-zero exit is now surfaced (regression guard for the
        // review finding), not silently mapped to success.
        let failing = try await transport.execute(remoteCommand: "exit 7")
        XCTAssertEqual(failing.exitCode, 7, "Non-zero remote exit must propagate.")

        await transport.disconnect()
    }
}
