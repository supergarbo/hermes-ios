import Foundation

// iOS-adapted from hermes-desktop's ConnectionProfile.
// Differences from desktop:
//  - remote SSH only (no `.local`/"This Mac" mode)
//  - no ~/.ssh/config alias source-of-truth (iOS has no ssh config); explicit
//    host/user/port + an auth credential reference instead
//  - adds `authRef` (Keychain item id) + `authKind` so the transport knows how
//    to authenticate
// The remote command builders (remoteServiceCommand, remoteShellBootstrapCommand,
// remoteHermesCommandLine, path/home expressions) are ported verbatim because
// they ARE the RPC/TUI contract with the Hermes host.

enum SSHAuthKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case key        // imported or in-app-generated private key (Keychain)
    case password   // password (Keychain)
    case agent      // reserved; not used on iOS but kept for parity/serialization

    var id: String { rawValue }
    var label: String {
        switch self {
        case .key: return "SSH Key"
        case .password: return "Password"
        case .agent: return "SSH Agent"
        }
    }
}

struct ConnectionProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: UUID
    var label: String
    var sshHost: String
    var sshPort: Int?
    var sshUser: String
    var authKind: SSHAuthKind
    var authRef: String?            // Keychain reference id for key/password material
    var hermesProfile: String?
    var customHermesHomePath: String?
    var createdAt: Date
    var updatedAt: Date
    var lastConnectedAt: Date?

    init(
        id: UUID = UUID(),
        label: String = "",
        sshHost: String = "",
        sshPort: Int? = nil,
        sshUser: String = "",
        authKind: SSHAuthKind = .key,
        authRef: String? = nil,
        hermesProfile: String? = nil,
        customHermesHomePath: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.label = label
        self.sshHost = sshHost
        self.sshPort = sshPort
        self.sshUser = sshUser
        self.authKind = authKind
        self.authRef = authRef
        self.hermesProfile = hermesProfile
        self.customHermesHomePath = customHermesHomePath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastConnectedAt = lastConnectedAt
    }

    // MARK: Trimmed accessors

    var trimmedHost: String? {
        let value = sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var trimmedUser: String? {
        let value = sshUser.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var trimmedHermesProfile: String? {
        guard let hermesProfile else { return nil }
        let value = hermesProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard value.caseInsensitiveCompare("default") != .orderedSame else { return nil }
        return value
    }

    var trimmedCustomHermesHomePath: String? {
        guard let customHermesHomePath else { return nil }
        let value = customHermesHomePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        return value.normalizedCustomHermesHomePath
    }

    var usesCustomHermesHome: Bool { trimmedCustomHermesHomePath != nil }

    var resolvedHermesProfileName: String {
        if let trimmedCustomHermesHomePath {
            return trimmedCustomHermesHomePath.displayNameForCustomHermesHomePath
        }
        return trimmedHermesProfile ?? "default"
    }

    var usesDefaultHermesProfile: Bool {
        !usesCustomHermesHome && trimmedHermesProfile == nil
    }

    var cliHermesProfileName: String? {
        guard !usesCustomHermesHome else { return nil }
        return trimmedHermesProfile
    }

    var effectiveTarget: String { trimmedHost ?? "" }

    var resolvedPort: Int? {
        guard let sshPort, sshPort > 0 else { return nil }
        return sshPort
    }

    var displayDestination: String {
        guard let user = trimmedUser else { return effectiveTarget }
        return "\(user)@\(effectiveTarget)"
    }

    // MARK: Remote path model (ported verbatim from desktop)

    var remoteHermesHomePath: String {
        if let trimmedCustomHermesHomePath { return trimmedCustomHermesHomePath }
        if let trimmedHermesProfile { return "~/.hermes/profiles/\(trimmedHermesProfile)" }
        return "~/.hermes"
    }

    var remoteSkillsPath: String { "\(remoteHermesHomePath)/skills" }
    var remoteCronJobsPath: String { "\(remoteHermesHomePath)/cron/jobs.json" }
    var remoteKanbanHomePath: String { "~/.hermes" }
    var remoteKanbanDatabasePath: String { "\(remoteKanbanHomePath)/kanban.db" }

    var remoteHermesHomeShellExpression: String {
        if let trimmedCustomHermesHomePath {
            return trimmedCustomHermesHomePath.customHermesHomeShellExpression
        }
        if let trimmedHermesProfile {
            let escapedProfile = trimmedHermesProfile.escapedForDoubleQuotedShellArgument
            return "$HOME/.hermes/profiles/\(escapedProfile)"
        }
        return "$HOME/.hermes"
    }

    var remoteHermesSearchPathShellExpression: String {
        let entries = [
            "\(remoteHermesHomeShellExpression)/hermes-agent/venv/bin",
            "$HOME/.local/bin",
            "$HOME/.hermes/hermes-agent/venv/bin",
            "$HOME/.cargo/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "$PATH"
        ]
        var orderedEntries = [String]()
        var seen = Set<String>()
        for entry in entries where seen.insert(entry).inserted {
            orderedEntries.append(entry)
        }
        return orderedEntries.joined(separator: ":")
    }

    var remoteHermesCommandPrefix: String {
        """
        if [ -x "$HERMES_HOME/hermes-agent/venv/bin/hermes" ]; then HERMES_BIN="$HERMES_HOME/hermes-agent/venv/bin/hermes"; elif [ -x "$HOME/.local/bin/hermes" ]; then HERMES_BIN="$HOME/.local/bin/hermes"; elif [ -x "$HOME/.hermes/hermes-agent/venv/bin/hermes" ]; then HERMES_BIN="$HOME/.hermes/hermes-agent/venv/bin/hermes"; elif command -v hermes >/dev/null 2>&1; then HERMES_BIN="$(command -v hermes)"; else printf 'Hermes CLI not found.\\n' >&2; exit 127; fi; "$HERMES_BIN"
        """
    }

    func remoteHermesCommandLine(arguments: [String]) -> String {
        let quotedArguments = arguments.map(\.shellQuotedForTerminalCommand).joined(separator: " ")
        guard !quotedArguments.isEmpty else { return remoteHermesCommandPrefix }
        return "\(remoteHermesCommandPrefix) \(quotedArguments)"
    }

    // Wrap a command so it runs with HERMES_HOME/PATH exported, matching desktop.
    func remoteServiceCommand(_ commandLine: String) -> String {
        let exportCommand = "export HERMES_HOME=\"\(remoteHermesHomeShellExpression)\""
        let pathCommand = "export PATH=\"\(remoteHermesSearchPathShellExpression)\""
        let escapedCommand = commandLine.escapedForDoubleQuotedShellArgument
        let innerCommand = "\(exportCommand); \(pathCommand); exec /bin/sh -c \"\(escapedCommand)\""
        return "exec /bin/sh -c \"\(innerCommand.escapedForOuterDoubleQuotedShellCommand)\""
    }

    func remoteShellBootstrapCommand(startupCommandLine: String? = nil) -> String {
        let exportCommand = "export HERMES_HOME=\"\(remoteHermesHomeShellExpression)\""
        let pathCommand = "export PATH=\"\(remoteHermesSearchPathShellExpression)\""

        let innerCommand: String
        if let startupCommandLine,
           !startupCommandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let startupSequence = """
\(startupCommandLine); hermes_bootstrap_exit_code=$?; if [ "$hermes_bootstrap_exit_code" -ne 0 ]; then printf '\\n[Hermes] Startup command exited with status %s.\\n' "$hermes_bootstrap_exit_code"; fi; exec "${SHELL:-/bin/zsh}" -l
"""
            let escapedStartupCommand = startupSequence.escapedForDoubleQuotedShellArgument
            innerCommand = "\(exportCommand); \(pathCommand); exec \"${SHELL:-/bin/zsh}\" -lc \"\(escapedStartupCommand)\""
        } else {
            innerCommand = "\(exportCommand); \(pathCommand); exec \"${SHELL:-/bin/zsh}\" -l"
        }
        return "exec /bin/sh -c \"\(innerCommand.escapedForOuterDoubleQuotedShellCommand)\""
    }

    func remotePath(for relativePathFromHermesHome: String) -> String {
        "\(remoteHermesHomePath)/\(relativePathFromHermesHome)"
    }

    var workspaceScopeFingerprint: String {
        [effectiveTarget, trimmedUser ?? "", resolvedPort.map(String.init) ?? "", remoteHermesHomePath]
            .joined(separator: "|")
    }

    var hostConnectionFingerprint: String {
        [effectiveTarget, trimmedUser ?? "", resolvedPort.map(String.init) ?? ""].joined(separator: "|")
    }

    // MARK: Validation

    var isValid: Bool { validationError == nil }

    var validationError: String? {
        if label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Name is required."
        }
        if effectiveTarget.isEmpty { return "Host is required." }
        if trimmedUser == nil { return "SSH user is required." }
        if let error = validateSSHArgument(trimmedHost, fieldName: "Host") { return error }
        if let error = validateSSHArgument(trimmedUser, fieldName: "SSH user") { return error }
        if authKind == .key && authRef == nil { return "Select or import an SSH key." }
        return hermesWorkspaceValidationError
    }

    private var hermesWorkspaceValidationError: String? {
        if trimmedHermesProfile != nil && trimmedCustomHermesHomePath != nil {
            return "Choose either a Hermes profile or a custom Hermes home path."
        }
        if let trimmedHermesProfile {
            if trimmedHermesProfile.contains("/") || trimmedHermesProfile == "." || trimmedHermesProfile == ".." {
                return "Hermes profile must be a profile name, not a path."
            }
            if trimmedHermesProfile.containsControlCharacter {
                return "Hermes profile contains unsupported control characters."
            }
        }
        if let trimmedCustomHermesHomePath {
            if trimmedCustomHermesHomePath.containsControlCharacter {
                return "Custom Hermes home contains unsupported control characters."
            }
            if !trimmedCustomHermesHomePath.isValidCustomHermesHomePath {
                return "Custom Hermes home must start with `~/` or `/`."
            }
        }
        return nil
    }

    func updated() -> ConnectionProfile {
        var copy = self
        copy.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.sshHost = sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.sshUser = sshUser.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.hermesProfile = trimmedHermesProfile
        copy.customHermesHomePath = trimmedCustomHermesHomePath
        if let sshPort = sshPort, sshPort <= 0 { copy.sshPort = nil }
        copy.updatedAt = Date()
        return copy
    }
}

private extension String {
    var normalizedCustomHermesHomePath: String {
        if self == "/" || self == "~" { return self }
        if self == "~/" { return "~" }
        var trimmed = self
        while trimmed.count > 1, trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }

    var isValidCustomHermesHomePath: Bool {
        self == "~" || hasPrefix("~/") || hasPrefix("/")
    }

    var customHermesHomeShellExpression: String {
        if self == "~" { return "$HOME" }
        if hasPrefix("~/") {
            let suffix = String(dropFirst(2)).escapedForDoubleQuotedShellArgument
            return "$HOME/\(suffix)"
        }
        return escapedForDoubleQuotedShellArgument
    }

    var displayNameForCustomHermesHomePath: String {
        let trimmed = normalizedCustomHermesHomePath
        if trimmed == "~" || trimmed == "/" { return trimmed }
        return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    }
}

private func validateSSHArgument(_ value: String?, fieldName: String) -> String? {
    guard let value else { return nil }
    if value.hasPrefix("-") { return "\(fieldName) cannot start with a dash." }
    if value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) {
        return "\(fieldName) cannot contain whitespace or control characters."
    }
    return nil
}
