import SwiftUI

// Skills browser: the launchable skill library on the connected host. Read-only.
// iPhone-first: search on top, cards, pull-to-refresh, tap-through to detail.
// The service already filters to enabled/launchable skills, so every card here
// is launchable; we surface source + feature badges and filter by name locally.
@MainActor
final class SkillsStore: ObservableObject {
    @Published var phase: LoadPhase<[SkillSummary]> = .idle
    @Published var query = ""

    func load(session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let items = try await session.skills.listSkills(connection: session.connection)
            phase = .loaded(items)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }

    func filtered(_ items: [SkillSummary]) -> [SkillSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { $0.matchesSearch(trimmed) }
    }
}

struct SkillsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = SkillsStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Skills") { HermesLoading(label: "Loading skills") }
            case .failed(let msg):
                HermesScreen(title: "Skills") {
                    HermesErrorState(message: msg) { Task { await store.load(session: appState.session) } }
                }
            case .loaded(let items):
                loadedList(items)
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.load(session: appState.session)
        }
    }

    @ViewBuilder
    private func loadedList(_ items: [SkillSummary]) -> some View {
        let filtered = store.filtered(items)
        HermesScreen(title: "Skills") {
            if filtered.isEmpty {
                HermesEmpty(systemImage: "book.closed",
                            title: store.query.isEmpty ? "No skills" : "No matches",
                            message: store.query.isEmpty ? "Launchable skills on this host will show up here." : nil)
            } else {
                HermesSectionHeader("Skills", count: filtered.count)
                ForEach(filtered) { summary in
                    NavigationLink {
                        SkillDetailView(summary: summary)
                            .environmentObject(appState)
                    } label: {
                        SkillSummaryCard(summary: summary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $store.query, prompt: "Search skills")
        .refreshable { await store.load(session: appState.session) }
    }
}

private struct SkillSummaryCard: View {
    let summary: SkillSummary

    var body: some View {
        HermesCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(summary.resolvedName)
                        .font(.headline)
                        .foregroundStyle(HermesTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    StatusPill(text: summary.sourceLabel, color: sourceColor)
                }

                if let description = summary.trimmedDescription {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(HermesTheme.textSecondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    StatusPill(text: "Launchable", color: HermesTheme.success)
                    if summary.category != nil {
                        Text(summary.resolvedCategory)
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    ForEach(summary.featureBadges) { badge in
                        Text(badge.title)
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.accent)
                    }
                }
            }
        }
    }

    private var sourceColor: Color {
        summary.source.isLocal ? HermesTheme.accent : HermesTheme.warning
    }
}
