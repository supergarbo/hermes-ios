import SwiftUI

// Kanban boards list. Tap a board to open its columns. Read-only browsing this
// pass (create/mutate lives in the service layer for a later pass).
@MainActor
final class KanbanStore: ObservableObject {
    @Published var phase: LoadPhase<[KanbanProject]> = .idle

    func load(session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let response = try await session.kanban.loadBoards(connection: session.connection)
            phase = .loaded(response.boards)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}

struct KanbanView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = KanbanStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Kanban") { HermesLoading(label: "Loading boards") }
            case .failed(let msg):
                HermesScreen(title: "Kanban") {
                    HermesErrorState(message: msg) { Task { await store.load(session: appState.session) } }
                }
            case .loaded(let boards):
                HermesScreen(title: "Kanban") {
                    if boards.isEmpty {
                        HermesEmpty(systemImage: "rectangle.3.group", title: "No boards",
                                    message: "Kanban boards on this host will appear here.")
                    } else {
                        HermesSectionHeader("Boards", count: boards.count)
                        ForEach(boards) { board in
                            NavigationLink {
                                KanbanBoardView(board: board).environmentObject(appState)
                            } label: {
                                BoardCard(board: board)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .refreshable { await store.load(session: appState.session) }
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.load(session: appState.session)
        }
    }
}

private struct BoardCard: View {
    let board: KanbanProject

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: board.isCurrent ? "star.fill" : "rectangle.3.group")
                    .foregroundStyle(board.isCurrent ? HermesTheme.warning : HermesTheme.accent)
                Text(board.resolvedName)
                    .font(.headline)
                    .foregroundStyle(HermesTheme.textPrimary)
                Spacer()
                if let total = board.total {
                    Text("\(total)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HermesTheme.textTertiary)
                }
            }
            if let desc = board.description, !desc.isEmpty {
                Text(desc)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textSecondary)
                    .lineLimit(2)
            }
            if !board.counts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(board.counts.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                        StatusPill(text: "\(key) \(value)", color: HermesTheme.accent)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(board.isCurrent ? HermesTheme.surfaceElevated : HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous)
            .stroke(board.isCurrent ? HermesTheme.accent.opacity(0.4) : HermesTheme.hairline, lineWidth: 1))
    }
}
