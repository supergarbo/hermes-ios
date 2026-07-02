import SwiftUI

// Read-only transcript for one session. Loads messages via the browser service and
// renders them as role-tinted bubbles. iPhone-first vertical scroll.
struct SessionDetailView: View {
    @EnvironmentObject private var appState: AppState
    let summary: SessionSummary

    @State private var phase: LoadPhase<[SessionMessage]> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                HermesScreen(title: summary.resolvedTitle) { HermesLoading(label: "Loading transcript") }
            case .failed(let msg):
                HermesScreen(title: summary.resolvedTitle) {
                    HermesErrorState(message: msg) { Task { await load() } }
                }
            case .loaded(let messages):
                HermesScreen(title: summary.resolvedTitle) {
                    if messages.isEmpty {
                        HermesEmpty(systemImage: "text.bubble", title: "Empty transcript")
                    } else {
                        ForEach(messages) { message in
                            MessageBubble(message: message)
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let session = appState.session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let messages = try await session.sessions.loadTranscript(connection: session.connection, sessionID: summary.id)
            phase = .loaded(messages)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}

private struct MessageBubble: View {
    let message: SessionMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(roleColor).frame(width: 7, height: 7)
                Text(message.role.displayTitle.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(roleColor)
                Spacer()
                if let ts = message.timestamp?.display {
                    Text(ts).font(.caption2).foregroundStyle(HermesTheme.textTertiary)
                }
            }
            Text(message.content ?? "")
                .font(.callout)
                .foregroundStyle(HermesTheme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(roleColor.opacity(0.18), lineWidth: 1))
    }

    private var roleColor: Color {
        switch message.role {
        case .assistant: return HermesTheme.accent
        case .user: return HermesTheme.success
        case .system: return HermesTheme.warning
        case .event: return HermesTheme.textTertiary
        case .custom: return HermesTheme.textSecondary
        }
    }
}
