import Foundation
import Citadel
import NIOSSH
import Crypto

// Resolves a ConnectionProfile's stored credential into a Citadel auth method.
// Key material lives in the Keychain (KeychainStore); this type turns the raw
// bytes into the right SSHAuthenticationMethod. Supports the three auth kinds
// Mitch asked for: imported key, in-app generated key, and password.
struct SSHCredential: Sendable {
    enum Material: Sendable {
        case privateKeyPEM(String, passphrase: String?)   // OpenSSH-format private key text (+ optional passphrase)
        case password(String)
    }

    let material: Material

    func authenticationMethod(user: String) throws -> SSHAuthenticationMethod {
        switch material {
        case .password(let pw):
            return .passwordBased(username: user, password: pw)
        case .privateKeyPEM(let pem, let passphrase):
            return try Self.keyAuth(user: user, pem: pem, passphrase: passphrase)
        }
    }

    private static func keyAuth(user: String, pem: String, passphrase: String?) throws -> SSHAuthenticationMethod {
        let decryptionKey = passphrase.flatMap { $0.isEmpty ? nil : Data($0.utf8) }

        // Try ed25519 first (the modern default), then RSA. Citadel parses the
        // OpenSSH private key text directly, decrypting with the passphrase if the
        // key is encrypted.
        if let ed = try? Curve25519.Signing.PrivateKey(sshEd25519: pem, decryptionKey: decryptionKey) {
            return .ed25519(username: user, privateKey: ed)
        }
        if let rsa = try? Insecure.RSA.PrivateKey(sshRsa: pem, decryptionKey: decryptionKey) {
            return .rsa(username: user, privateKey: rsa)
        }

        // Parsing failed. If the key text is an encrypted OpenSSH key and we had no
        // passphrase, ask for one specifically rather than a generic error.
        if decryptionKey == nil && Self.isEncryptedOpenSSHKey(pem) {
            throw SSHCredentialError.passphraseRequired
        }
        throw SSHCredentialError.unsupportedKey
    }

    // An OpenSSH private key is encrypted when its cipher name isn't "none". The
    // header after the magic is the cipher; a cheap base64 sniff avoids a full
    // parse just to detect encryption.
    static func isEncryptedOpenSSHKey(_ pem: String) -> Bool {
        let marker = "-----BEGIN OPENSSH PRIVATE KEY-----"
        guard pem.contains(marker) else { return false }
        let body = pem
            .replacingOccurrences(of: marker, with: "")
            .replacingOccurrences(of: "-----END OPENSSH PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let data = Data(base64Encoded: body) else { return false }
        // Layout: "openssh-key-v1\0" (15 bytes) then a uint32 ciphername length +
        // the cipher name. "none" (len 4) means unencrypted.
        let magic = Array("openssh-key-v1".utf8) + [0]
        guard data.count > magic.count + 4 else { return false }
        let bytes = [UInt8](data)
        guard Array(bytes.prefix(magic.count)) == magic else { return false }
        let lenStart = magic.count
        let cipherLen = (Int(bytes[lenStart]) << 24) | (Int(bytes[lenStart + 1]) << 16) | (Int(bytes[lenStart + 2]) << 8) | Int(bytes[lenStart + 3])
        guard cipherLen > 0, data.count >= lenStart + 4 + cipherLen else { return false }
        let cipher = String(decoding: bytes[(lenStart + 4)..<(lenStart + 4 + cipherLen)], as: UTF8.self)
        return cipher != "none"
    }
}

enum SSHCredentialError: LocalizedError {
    case unsupportedKey
    case passphraseRequired
    case missingCredential

    var errorDescription: String? {
        switch self {
        case .unsupportedKey:
            return "Unsupported or unreadable private key. Use an OpenSSH ed25519 or RSA key."
        case .passphraseRequired:
            return "This key is passphrase-protected. Enter the passphrase to unlock it."
        case .missingCredential:
            return "No saved credential for this connection. Add an SSH key or password."
        }
    }
}
