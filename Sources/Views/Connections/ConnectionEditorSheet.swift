import SwiftUI

// Add / edit a connection. Native iOS Form. Secrets (key / password / passphrase)
// are written to the Keychain under the profile's authRef; only the reference is
// stored in the profile plist.
struct ConnectionEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let existing: ConnectionProfile?

    @State private var label = ""
    @State private var host = ""
    @State private var port = ""
    @State private var user = ""
    @State private var authKind: SSHAuthKind = .key
    @State private var secret = ""          // key PEM or password
    @State private var passphrase = ""      // optional key passphrase
    @State private var customHermesHome = ""
    @State private var hermesProfile = ""

    private var isEditing: Bool { existing != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    labeledField("Name", text: $label, placeholder: "My Hermes Host")
                    labeledField("Host", text: $host, placeholder: "example.com or 100.x.y.z", autocaps: false)
                    labeledField("User", text: $user, placeholder: "root", autocaps: false)
                    labeledField("Port", text: $port, placeholder: "22", keyboard: .numberPad)
                }

                Section("Authentication") {
                    Picker("Method", selection: $authKind) {
                        ForEach([SSHAuthKind.key, .password], id: \.self) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch authKind {
                    case .key, .agent:
                        VStack(alignment: .leading, spacing: 6) {
                            Text(hasStoredSecret && secret.isEmpty ? "Private key saved. Paste a new one to replace." : "Private Key (OpenSSH)")
                                .font(.caption).foregroundStyle(.secondary)
                            TextEditor(text: $secret)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(minHeight: 120)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        SecureField("Key passphrase (optional)", text: $passphrase)
                    case .password:
                        SecureField(hasStoredSecret && secret.isEmpty ? "Password saved (leave blank to keep)" : "Password", text: $secret)
                    }
                }

                Section("Hermes (optional)") {
                    labeledField("Custom HERMES_HOME", text: $customHermesHome, placeholder: "~/.hermes", autocaps: false)
                    labeledField("Profile name", text: $hermesProfile, placeholder: "default", autocaps: false)
                }

                if isEditing {
                    Section {
                        Button(role: .destructive) {
                            if let existing { appState.deleteConnection(existing) }
                            dismiss()
                        } label: {
                            Label("Delete Connection", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Connection" : "New Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: loadExisting)
        }
    }

    private var hasStoredSecret: Bool { existing?.authRef != nil }

    private var canSave: Bool {
        guard !host.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        // For a new profile we need a secret; when editing we can keep the stored one.
        if hasStoredSecret { return true }
        return !secret.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private func labeledField(_ title: String, text: Binding<String>, placeholder: String = "", keyboard: UIKeyboardType = .default, autocaps: Bool = true) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            TextField(placeholder, text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(autocaps ? .sentences : .never)
        }
    }

    private func loadExisting() {
        guard let p = existing else { return }
        label = p.label
        host = p.sshHost
        port = p.sshPort.map(String.init) ?? ""
        user = p.sshUser
        authKind = p.authKind == .agent ? .key : p.authKind
        customHermesHome = p.customHermesHomePath ?? ""
        hermesProfile = p.hermesProfile ?? ""
    }

    private func save() {
        var profile = existing ?? ConnectionProfile(label: label, sshHost: host, sshUser: user)
        profile.label = label
        profile.sshHost = host.trimmingCharacters(in: .whitespaces)
        profile.sshUser = user.trimmingCharacters(in: .whitespaces)
        profile.sshPort = Int(port.trimmingCharacters(in: .whitespaces))
        profile.authKind = authKind
        profile.customHermesHomePath = customHermesHome.isEmpty ? nil : customHermesHome
        profile.hermesProfile = hermesProfile.isEmpty ? nil : hermesProfile

        // Persist secrets to Keychain if the user entered anything new.
        let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSecret.isEmpty {
            let ref = profile.authRef ?? KeychainStore.newAccountID(kind: authKind.rawValue)
            try? _ = KeychainStore.set(secret, for: ref)
            if authKind == .key {
                let passAccount = CredentialResolver.passphraseAccount(for: ref)
                if passphrase.isEmpty {
                    KeychainStore.delete(account: passAccount)
                } else {
                    try? _ = KeychainStore.set(passphrase, for: passAccount)
                }
            }
            profile.authRef = ref
        } else if authKind == .key, let ref = profile.authRef {
            // Allow updating just the passphrase on an existing key.
            let passAccount = CredentialResolver.passphraseAccount(for: ref)
            if passphrase.isEmpty {
                KeychainStore.delete(account: passAccount)
            } else {
                try? _ = KeychainStore.set(passphrase, for: passAccount)
            }
        }

        // Switching an existing profile to password auth must not leave a stale
        // key passphrase behind in the Keychain (review F-3).
        if authKind != .key, let ref = profile.authRef {
            KeychainStore.delete(account: CredentialResolver.passphraseAccount(for: ref))
        }

        appState.saveConnection(profile)
        dismiss()
    }
}
