import SwiftUI

// Entry-point section: pick / add / connect to a Hermes host. On connect we run
// discovery and reflect status inline. iPhone-first: a stack of connection cards,
// a full-screen editor sheet, tap-to-connect.
struct ConnectionsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var editing: ConnectionProfile?
    @State private var showingEditor = false

    var body: some View {
        HermesScreen(title: "Connections") {
            if appState.connections.isEmpty {
                VStack(spacing: 18) {
                    HermesEmpty(
                        systemImage: "server.rack",
                        title: "No connections yet",
                        message: "Add a Hermes host to get started. You'll need its SSH address and a key or password."
                    )
                    Button {
                        editing = nil
                        showingEditor = true
                    } label: {
                        Label("Add Connection", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(HermesButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
            } else {
                HermesSectionHeader("Hosts", count: appState.connections.count, accessory: AnyView(
                    Button {
                        editing = nil
                        showingEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(HermesTheme.accent)
                    }
                ))
                ForEach(appState.connections) { profile in
                    ConnectionCard(
                        profile: profile,
                        isSelected: profile.id == appState.selectedConnectionID,
                        state: profile.id == appState.selectedConnectionID ? appState.connectionState : .idle,
                        onTap: { Task { await select(profile) } },
                        onEdit: {
                            editing = profile
                            showingEditor = true
                        }
                    )
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            ConnectionEditorSheet(existing: editing)
                .environmentObject(appState)
        }
        .refreshable { await appState.connectSelected() }
    }

    private func select(_ profile: ConnectionProfile) async {
        appState.selectConnection(profile.id)
        await appState.connectSelected()
    }
}

private struct ConnectionCard: View {
    let profile: ConnectionProfile
    let isSelected: Bool
    let state: AppState.ConnectionState
    let onTap: () -> Void
    let onEdit: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    statusDot
                    Text(profile.label.isEmpty ? profile.sshHost : profile.label)
                        .font(.headline)
                        .foregroundStyle(HermesTheme.textPrimary)
                    Spacer()
                    Button(action: onEdit) {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(HermesTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textSecondary)
                    .lineLimit(1)
                if let status = statusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(statusColor)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? HermesTheme.surfaceElevated : HermesTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous)
                    .stroke(isSelected ? HermesTheme.accent.opacity(0.5) : HermesTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var subtitle: String {
        let user = profile.sshUser.isEmpty ? "" : "\(profile.sshUser)@"
        let port = profile.sshPort.map { ":\($0)" } ?? ""
        return "\(user)\(profile.sshHost)\(port)  ·  \(profile.authKind.label)"
    }

    private var statusDot: some View {
        Circle()
            .fill(statusColor)
            .frame(width: 9, height: 9)
    }

    private var statusColor: Color {
        switch state {
        case .connected: return HermesTheme.success
        case .connecting: return HermesTheme.warning
        case .failed: return HermesTheme.danger
        case .idle: return HermesTheme.textTertiary
        }
    }

    private var statusText: String? {
        switch state {
        case .idle: return isSelected ? "Tap to connect" : nil
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .failed(let msg): return msg
        }
    }
}
