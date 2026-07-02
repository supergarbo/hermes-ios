import Foundation

// One live SSH-backed session for a single connection: a persistent transport
// plus the stateless RPC services that ride on it. AppState creates one of these
// when a connection is selected/connected and tears it down on switch/disconnect.
// Services take `connection:` per call (desktop contract), so we hold the profile
// and pass it through, keeping call sites identical to desktop.
@MainActor
final class ConnectionSession {
    let connection: ConnectionProfile
    let transport: SSHTransport

    let hermes: RemoteHermesService
    let sessions: SessionBrowserService
    let cron: CronBrowserService
    let skills: SkillBrowserService
    let usage: UsageBrowserService
    let kanban: KanbanBrowserService
    let files: FileEditorService

    init(connection: ConnectionProfile, credential: SSHCredential, hostKeyStore: HostKeyStore) {
        self.connection = connection
        let transport = SSHTransport(connection: connection, credential: credential, hostKeyStore: hostKeyStore)
        self.transport = transport
        self.hermes = RemoteHermesService(sshTransport: transport)
        self.sessions = SessionBrowserService(sshTransport: transport)
        self.cron = CronBrowserService(sshTransport: transport)
        self.skills = SkillBrowserService(sshTransport: transport)
        self.usage = UsageBrowserService(sshTransport: transport)
        self.kanban = KanbanBrowserService(sshTransport: transport)
        self.files = FileEditorService(sshTransport: transport)
    }

    func disconnect() async {
        await transport.disconnect()
    }
}
