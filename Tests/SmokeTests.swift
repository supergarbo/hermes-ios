import XCTest
@testable import HermesiOS

final class SmokeTests: XCTestCase {
    func testConnectionProfileValidation() {
        var p = ConnectionProfile(label: "", sshHost: "", sshUser: "")
        XCTAssertNotNil(p.validationError)
        p = ConnectionProfile(label: "Box", sshHost: "example.com", sshUser: "alex", authKind: .password, authRef: "x")
        XCTAssertNil(p.validationError)
    }

    func testRemoteServiceCommandWrapsHermesHome() {
        let p = ConnectionProfile(label: "Box", sshHost: "h", sshUser: "u")
        let cmd = p.remoteServiceCommand("echo hi")
        XCTAssertTrue(cmd.contains("HERMES_HOME"))
        XCTAssertTrue(cmd.contains(".hermes"))
    }
}
