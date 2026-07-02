import SwiftUI

// Interactive terminal screen. Hosts a SwiftTerm-backed PTY over the active SSH
// connection. Requires a live session; otherwise prompts to connect. The keyboard
// accessory (arrows, ctrl, tab, esc) comes from SwiftTerm's iOS input view.
struct TerminalScreen: View {
    @EnvironmentObject private var appState: AppState
    @State private var title = "Terminal"
    @State private var isClosed = false
    @State private var closedExitCode: Int32?
    @State private var sessionToken = UUID()
    // Captured once when the screen appears so a workflow launch runs, then the
    // pending command is cleared so reopening the terminal starts a plain shell.
    @State private var startupCommandLine: String?

    var body: some View {
        Group {
            if let session = appState.session {
                terminal(for: session)
            } else {
                notConnected
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // First materialization: consume a command that was set before the
            // tab existed (launch-straight-into-terminal path).
            consumePendingCommand()
        }
        .onChange(of: appState.pendingTerminalCommand) { _, _ in
            // A repeat workflow launch sets the command while the Terminal tab is
            // already materialized — onAppear won't re-fire, so react to the change
            // directly and restart the PTY with the new command (review M4).
            consumePendingCommand()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    restart()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(appState.session == nil)
            }
        }
    }

    @ViewBuilder
    private func terminal(for session: ConnectionSession) -> some View {
        ZStack(alignment: .bottom) {
            SwiftTermView(
                transport: session.transport,
                connection: session.connection,
                startupCommandLine: startupCommandLine,
                onTitleChange: { title = $0 },
                onClosed: { code in
                    closedExitCode = code
                    isClosed = true
                }
            )
            .id(sessionToken)
            .ignoresSafeArea(.container, edges: .bottom)

            if isClosed {
                sessionEndedBanner(code: closedExitCode)
            }
        }
        .background(HermesTheme.bg.ignoresSafeArea())
    }

    private func sessionEndedBanner(code: Int32?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "power")
                .foregroundStyle(HermesTheme.textSecondary)
            Text(code == nil ? "Session ended" : "Session ended (exit \(code!))")
                .font(.subheadline)
                .foregroundStyle(HermesTheme.textSecondary)
            Spacer()
            Button("Restart") { restart() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HermesTheme.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(16)
    }

    private func consumePendingCommand() {
        guard let pending = appState.pendingTerminalCommand else { return }
        startupCommandLine = pending
        appState.pendingTerminalCommand = nil
        // New token rebuilds the SwiftTermView so the PTY starts with this command.
        sessionToken = UUID()
        isClosed = false
        closedExitCode = nil
    }

    private func restart() {
        sessionToken = UUID()
        isClosed = false
        closedExitCode = nil
    }

    private var notConnected: some View {
        HermesScreen(title: "Terminal") {
            HermesEmpty(
                systemImage: "terminal",
                title: "Not connected",
                message: "Connect to a host on the Connections tab to open a terminal."
            )
            Button {
                appState.selectedSection = .connections
            } label: {
                Label("Go to Connections", systemImage: "server.rack")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(HermesButtonStyle())
        }
    }
}
