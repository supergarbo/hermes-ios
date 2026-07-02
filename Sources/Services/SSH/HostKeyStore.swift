import Foundation
import NIOCore
import NIOSSH
import Crypto

// Trust-on-first-use host key store. iOS has no ~/.ssh/known_hosts, so we persist
// accepted host key fingerprints ourselves and hard-fail on a changed key (the
// classic MITM guard the desktop app deferred to OpenSSH for).
actor HostKeyStore {
    struct Entry: Codable, Sendable {
        var host: String
        var port: Int
        var fingerprintSHA256: String   // "SHA256:base64" like OpenSSH
        var acceptedAt: Date
    }

    enum Decision: Sendable {
        case trusted                      // matches a stored fingerprint
        case unknown(fingerprint: String) // first time seeing this host
        case changed(old: String, new: String) // MISMATCH — refuse
    }

    private let url: URL
    private var entries: [String: Entry] = [:]   // key = "host:port"
    private var loaded = false

    init(url: URL) {
        self.url = url
    }

    private func key(_ host: String, _ port: Int) -> String { "\(host):\(port)" }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return }
        for e in list { entries[key(e.host, e.port)] = e }
    }

    private func persist() {
        let list = Array(entries.values)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func fingerprint(for key: NIOSSHPublicKey) -> String {
        var buffer = ByteBuffer()
        _ = buffer.writeSSHHostKeyBytes(key)
        let bytes = buffer.readableBytesView
        let digest = SHA256.hash(data: Data(bytes))
        // OpenSSH prints SHA256 fingerprints as unpadded base64.
        let b64 = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "SHA256:\(b64)"
    }

    func evaluate(host: String, port: Int, key: NIOSSHPublicKey) -> Decision {
        evaluateFingerprint(host: host, port: port, fingerprint: Self.fingerprint(for: key))
    }

    func evaluateFingerprint(host: String, port: Int, fingerprint fp: String) -> Decision {
        loadIfNeeded()
        guard let existing = entries[self.key(host, port)] else {
            return .unknown(fingerprint: fp)
        }
        if existing.fingerprintSHA256 == fp { return .trusted }
        return .changed(old: existing.fingerprintSHA256, new: fp)
    }

    func trust(host: String, port: Int, fingerprint: String) {
        loadIfNeeded()
        entries[key(host, port)] = Entry(host: host, port: port, fingerprintSHA256: fingerprint, acceptedAt: Date())
        persist()
    }

    // Atomic TOFU decision: evaluate and, if the host is unknown and autoTrust is
    // on, pin it in the same actor-isolated step. This closes the first-connect
    // race where two simultaneous unknown connections could both pass and the
    // loser's fingerprint would overwrite the winner's. A changed key is always
    // refused; an unknown key with autoTrust off is refused (surface to UI).
    func evaluateAndTrustIfUnknown(host: String, port: Int, fingerprint fp: String, autoTrust: Bool) -> Decision {
        loadIfNeeded()
        guard let existing = entries[self.key(host, port)] else {
            if autoTrust {
                entries[key(host, port)] = Entry(host: host, port: port, fingerprintSHA256: fp, acceptedAt: Date())
                persist()
                return .trusted
            }
            return .unknown(fingerprint: fp)
        }
        if existing.fingerprintSHA256 == fp { return .trusted }
        return .changed(old: existing.fingerprintSHA256, new: fp)
    }

    func forget(host: String, port: Int) {
        loadIfNeeded()
        entries.removeValue(forKey: key(host, port))
        persist()
    }

    func storedFingerprint(host: String, port: Int) -> String? {
        loadIfNeeded()
        return entries[key(host, port)]?.fingerprintSHA256
    }
}

// Helper to serialize a NIOSSHPublicKey to its wire bytes for hashing.
private extension ByteBuffer {
    mutating func writeSSHHostKeyBytes(_ key: NIOSSHPublicKey) -> Int {
        var k = key
        return k.write(to: &self)
    }
}

// Citadel custom validator. On the SSH handshake it consults the store. First-use
// keys are accepted and recorded (TOFU); a changed key fails the handshake. The UI
// layer can pre-seed trust by calling `store.trust(...)` after prompting the user.
final class TOFUHostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    let host: String
    let port: Int
    let store: HostKeyStore
    // When true, unknown keys are auto-trusted on first use (default TOFU).
    let autoTrustUnknown: Bool

    init(host: String, port: Int, store: HostKeyStore, autoTrustUnknown: Bool = true) {
        self.host = host
        self.port = port
        self.store = store
        self.autoTrustUnknown = autoTrustUnknown
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        // NIOSSHPublicKey isn't Sendable, so hash it to a fingerprint synchronously
        // here and only send the String across the actor boundary.
        let fingerprint = HostKeyStore.fingerprint(for: hostKey)
        let host = self.host, port = self.port, store = self.store, auto = self.autoTrustUnknown
        Task {
            // Single atomic actor call (evaluate + pin-if-unknown) closes the
            // first-connect TOFU race.
            let decision = await store.evaluateAndTrustIfUnknown(host: host, port: port, fingerprint: fingerprint, autoTrust: auto)
            switch decision {
            case .trusted:
                validationCompletePromise.succeed(())
            case .unknown(let fp):
                validationCompletePromise.fail(SSHTransportError.hostKeyMismatch("Unknown host key for \(host). Fingerprint \(fp). Review and trust it in Settings, then reconnect."))
            case .changed(let old, let new):
                validationCompletePromise.fail(SSHTransportError.hostKeyMismatch(
                    "HOST KEY CHANGED for \(host). Stored \(old), now \(new). Refusing to connect. If you trust this change, remove the host in Settings and reconnect."
                ))
            }
        }
    }
}
