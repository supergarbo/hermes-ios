import Foundation
import SwiftUI

// Central app state. Owns connection selection and the shared service stack for
// the active connection. Views observe this. This is intentionally lean on iOS;
// per-section data is loaded by dedicated stores/services on demand.
@MainActor
final class AppState: ObservableObject {
    @Published var connections: [ConnectionProfile] = []
    @Published var selectedConnectionID: UUID?
    @Published var selectedSection: AppSection = .sessions
    @Published var discovery: RemoteDiscovery?
    @Published var connectionState: ConnectionState = .idle
    @Published var alert: AppAlert?
    @Published var workflows: [WorkflowPreset] = []
    // Set when a workflow is launched; the Terminal screen consumes it on appear
    // and clears it so a manual terminal open doesn't re-run the last workflow.
    @Published var pendingTerminalCommand: String?

    let paths = AppPaths()
    let hostKeyStore: HostKeyStore
    private(set) var connectionStore: ConnectionStore
    private let workflowStore: WorkflowStore

    // The live session (transport + services) for the selected connection, if any.
    private(set) var session: ConnectionSession?

    enum ConnectionState: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    var selectedConnection: ConnectionProfile? {
        guard let id = selectedConnectionID else { return nil }
        return connections.first { $0.id == id }
    }

    init() {
        self.hostKeyStore = HostKeyStore(url: paths.hostKeysFile)
        self.connectionStore = ConnectionStore(url: paths.connectionsFile)
        self.workflowStore = WorkflowStore(url: paths.workflowsFile)
        // DEBUG test seeding (no-op in release / when the env flag is absent).
        let seeded = DebugSeed.seedIfRequested(into: connectionStore)
        self.connections = seeded ?? connectionStore.load()
        self.selectedConnectionID = connections.first?.id
        // First run (no hosts yet) opens on Connections so setup is obvious.
        if connections.isEmpty { selectedSection = .connections } else { selectedSection = .sessions }
        #if DEBUG
        // lets a screenshot pass deep-link straight to a tab without sim tapping
        if let raw = ProcessInfo.processInfo.environment["HERMES_SEED_SECTION"],
           let section = AppSection(rawValue: raw) {
            selectedSection = section
        }
        #endif
        reloadWorkflows()
    }

    // MARK: Workflows (local prompt presets, scoped per connection)

    func reloadWorkflows() {
        guard let profile = selectedConnection else { workflows = []; return }
        workflows = workflowStore.workflows(for: profile.workspaceScopeFingerprint)
    }

    @discardableResult
    func saveWorkflow(_ draft: WorkflowDraft, editing existing: WorkflowPreset? = nil) -> Bool {
        guard let profile = selectedConnection else {
            presentAlert(title: "No connection", message: "Select a connection before saving a workflow.")
            return false
        }
        if let validationError = draft.validationError {
            presentAlert(title: "Unable to save workflow", message: validationError)
            return false
        }
        let preset: WorkflowPreset
        if let existing {
            preset = existing.updated(name: draft.normalizedName, prompt: draft.normalizedPrompt, assignedSkills: draft.normalizedSelectedSkills)
        } else {
            preset = WorkflowPreset(
                workspaceScopeFingerprint: profile.workspaceScopeFingerprint,
                name: draft.normalizedName,
                prompt: draft.normalizedPrompt,
                assignedSkills: draft.normalizedSelectedSkills
            )
        }
        workflowStore.upsert(preset)
        reloadWorkflows()
        return true
    }

    func deleteWorkflow(_ workflow: WorkflowPreset) {
        workflowStore.remove(id: workflow.id)
        reloadWorkflows()
    }

    // Launches a workflow by opening the Terminal with the hermes chat invocation
    // (profile + skills) as its startup command, and the prompt queued as input.
    func runWorkflow(_ workflow: WorkflowPreset) {
        guard let profile = selectedConnection else {
            presentAlert(title: "No active connection", message: "Select a connection before running a workflow.")
            return
        }
        let invocation = WorkflowLaunchInvocation(workflow: workflow, connection: profile)
        pendingTerminalCommand = invocation.startupCommandLine
        selectedSection = .terminal
    }

    // MARK: Connection CRUD

    func saveConnection(_ profile: ConnectionProfile) {
        var updated = profile.updated()
        if let idx = connections.firstIndex(where: { $0.id == updated.id }) {
            connections[idx] = updated
        } else {
            connections.append(updated)
        }
        connectionStore.save(connections)
        if selectedConnectionID == nil { selectedConnectionID = updated.id }
    }

    func deleteConnection(_ profile: ConnectionProfile) {
        connections.removeAll { $0.id == profile.id }
        if let ref = profile.authRef {
            KeychainStore.delete(account: ref)
            // Also drop the sibling key-passphrase item so it isn't orphaned in the
            // Keychain after the user expects the credential gone (review F-3).
            KeychainStore.delete(account: CredentialResolver.passphraseAccount(for: ref))
        }
        connectionStore.save(connections)
        if selectedConnectionID == profile.id {
            selectedConnectionID = connections.first?.id
            discovery = nil
            connectionState = .idle
        }
    }

    func selectConnection(_ id: UUID) {
        guard selectedConnectionID != id else { return }
        selectedConnectionID = id
        discovery = nil
        connectionState = .idle
        let old = session
        session = nil
        if let old { Task { await old.disconnect() } }
        reloadWorkflows()
    }

    func presentAlert(title: String, message: String) {
        alert = AppAlert(title: title, message: message)
    }

    // MARK: Connect / discover

    // Opens (or reuses) the SSH session for the selected connection and runs
    // discovery. Safe to call repeatedly; it dedupes on an already-connected
    // session for the same connection.
    func connectSelected() async {
        guard let profile = selectedConnection else {
            connectionState = .failed("No connection selected.")
            return
        }
        if let session, session.connection.id == profile.id, connectionState == .connected {
            return
        }
        connectionState = .connecting
        do {
            let credential = try CredentialResolver.resolve(profile)
            let session = ConnectionSession(connection: profile, credential: credential, hostKeyStore: hostKeyStore)
            self.session = session
            let discovered = try await session.hermes.discover(connection: profile)
            self.discovery = discovered
            self.connectionState = .connected
        } catch {
            self.session = nil
            self.discovery = nil
            self.connectionState = .failed(Self.describe(error))
        }
    }

    func disconnectCurrent() async {
        if let session { await session.disconnect() }
        session = nil
        discovery = nil
        connectionState = .idle
    }

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
