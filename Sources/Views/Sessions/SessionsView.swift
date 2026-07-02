import SwiftUI

// Sessions browser: paged list of agent sessions on the connected host, with
// search and tap-through to a transcript. iPhone-first: search bar on top, cards,
// pull-to-refresh, infinite scroll.
@MainActor
final class SessionsStore: ObservableObject {
    @Published var phase: LoadPhase<[SessionSummary]> = .idle
    @Published var query = ""
    @Published var isLoadingMore = false
    private(set) var totalCount = 0
    private var offset = 0
    private let pageSize = 30

    func load(reset: Bool, session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        if reset { offset = 0; phase = .loading }
        do {
            let page = try await session.sessions.listSessions(
                connection: session.connection, offset: offset, limit: pageSize, query: query
            )
            totalCount = page.totalCount
            let existing: [SessionSummary] = {
                if reset { return [] }
                if case .loaded(let items) = phase { return items }
                return []
            }()
            let merged = existing + page.items
            offset = merged.count
            phase = .loaded(merged)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }

    func loadMoreIfNeeded(current: SessionSummary, session: ConnectionSession?) async {
        guard case .loaded(let items) = phase,
              let last = items.last, last.id == current.id,
              items.count < totalCount, !isLoadingMore else { return }
        isLoadingMore = true
        await load(reset: false, session: session)
        isLoadingMore = false
    }
}

struct SessionsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = SessionsStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Sessions") { HermesLoading(label: "Loading sessions") }
            case .failed(let msg):
                HermesScreen(title: "Sessions") {
                    HermesErrorState(message: msg) { Task { await store.load(reset: true, session: appState.session) } }
                }
            case .loaded(let items):
                loadedList(items)
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.load(reset: true, session: appState.session)
        }
    }

    @ViewBuilder
    private func loadedList(_ items: [SessionSummary]) -> some View {
        HermesScreen(title: "Sessions") {
            if items.isEmpty {
                HermesEmpty(systemImage: "bubble.left.and.bubble.right", title: store.query.isEmpty ? "No sessions" : "No matches",
                            message: store.query.isEmpty ? "Agent sessions on this host will show up here." : nil)
            } else {
                HermesSectionHeader("Sessions", count: store.totalCount)
                ForEach(items) { summary in
                    NavigationLink {
                        SessionDetailView(summary: summary)
                            .environmentObject(appState)
                    } label: {
                        SessionSummaryCard(summary: summary)
                    }
                    .buttonStyle(.plain)
                    .task { await store.loadMoreIfNeeded(current: summary, session: appState.session) }
                }
                if store.isLoadingMore {
                    ProgressView().tint(HermesTheme.accent).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
            }
        }
        .searchable(text: $store.query, prompt: "Search sessions")
        .onSubmit(of: .search) { Task { await store.load(reset: true, session: appState.session) } }
        .refreshable { await store.load(reset: true, session: appState.session) }
    }
}

private struct SessionSummaryCard: View {
    let summary: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(summary.resolvedTitle)
                    .font(.headline)
                    .foregroundStyle(HermesTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                if let count = summary.messageCount {
                    Text("\(count)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HermesTheme.textTertiary)
                }
            }
            if let preview = summary.preview, !preview.isEmpty {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textSecondary)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                if let model = summary.model {
                    Text(model).font(.caption2).foregroundStyle(HermesTheme.accent)
                }
                if let ts = summary.lastActive?.display {
                    Text(ts).font(.caption2).foregroundStyle(HermesTheme.textTertiary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous).stroke(HermesTheme.hairline, lineWidth: 1))
    }
}
