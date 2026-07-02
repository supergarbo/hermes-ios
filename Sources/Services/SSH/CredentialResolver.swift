import Foundation

// Turns a ConnectionProfile's Keychain-stored auth reference into an SSHCredential
// the transport can use. Key material and passwords live in the Keychain under
// `authRef`; an optional key passphrase lives under a sibling `<authRef>.pass`
// item so it's never held in the profile plist.
enum CredentialResolver {
    static func passphraseAccount(for authRef: String) -> String { authRef + ".pass" }

    static func resolve(_ profile: ConnectionProfile) throws -> SSHCredential {
        guard let ref = profile.authRef, !ref.isEmpty else {
            throw SSHCredentialError.missingCredential
        }
        switch profile.authKind {
        case .password:
            guard let pw = KeychainStore.string(for: ref) else {
                throw SSHCredentialError.missingCredential
            }
            return SSHCredential(material: .password(pw))
        case .key, .agent:
            // .agent isn't supported on iOS; fall back to key material if present.
            guard let pem = KeychainStore.string(for: ref) else {
                throw SSHCredentialError.missingCredential
            }
            let passphrase = KeychainStore.string(for: passphraseAccount(for: ref))
            return SSHCredential(material: .privateKeyPEM(pem, passphrase: passphrase))
        }
    }
}
