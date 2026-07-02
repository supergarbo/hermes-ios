import SwiftUI

// Usage dashboard for the connected host. Loads aggregate token/cost metadata
// through the Usage service and renders compact Hermes cards.
@MainActor
final class UsageStore: ObservableObject {
    @Published var phase: LoadPhase<UsageSummary> = .idle

    func load(session: ConnectionSession?, hintedSessionStore: RemoteSessionStore?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let summary = try await session.usage.loadUsage(
                connection: session.connection,
                hintedSessionStore: hintedSessionStore
            )
            phase = .loaded(summary)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}

struct UsageView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = UsageStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Usage") { HermesLoading(label: "Loading usage") }
            case .failed(let msg):
                HermesScreen(title: "Usage") {
                    HermesErrorState(message: msg) {
                        Task { await store.load(session: appState.session, hintedSessionStore: appState.discovery?.sessionStore) }
                    }
                }
            case .loaded(let summary):
                loadedSummary(summary)
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.load(session: appState.session, hintedSessionStore: appState.discovery?.sessionStore)
        }
    }

    @ViewBuilder
    private func loadedSummary(_ summary: UsageSummary) -> some View {
        HermesScreen(title: "Usage") {
            if summary.state == .unavailable {
                HermesEmpty(
                    systemImage: "chart.bar",
                    title: "Usage unavailable",
                    message: summary.message ?? "No readable usage store was found on this host."
                )
            } else {
                HermesSectionHeader("Totals")
                UsageTotalsCard(summary: summary)

                if !summary.topModels.isEmpty {
                    HermesSectionHeader("Top Models", count: summary.topModels.count)
                    ForEach(summary.topModels) { model in
                        UsageModelCard(model: model)
                    }
                }

                if !summary.topSessions.isEmpty {
                    HermesSectionHeader("Top Sessions", count: summary.topSessions.count)
                    ForEach(summary.topSessions) { session in
                        UsageSessionCard(session: session)
                    }
                }
            }
        }
        .refreshable { await store.load(session: appState.session, hintedSessionStore: appState.discovery?.sessionStore) }
    }
}

private struct UsageTotalsCard: View {
    let summary: UsageSummary

    var body: some View {
        HermesCard {
            VStack(alignment: .leading, spacing: 12) {
                HermesField(label: "Sessions", value: summary.sessionCount.formatted())
                Divider().overlay(HermesTheme.hairline)
                HermesField(label: "Input Tokens", value: summary.inputTokens.tokenString)
                HermesField(label: "Output Tokens", value: summary.outputTokens.tokenString)
                HermesField(label: "Input + Output", value: summary.totalTokens.tokenString)
                HermesField(label: "Cache Tokens", value: summary.cacheTokensTotal.tokenString)
                HermesField(label: "Reasoning Tokens", value: summary.reasoningTokens.tokenString)
                HermesField(label: "All Tokens", value: summary.allTokenCategoriesTotal.tokenString)
                HermesField(label: "Avg / Session", value: summary.averageTokensPerSession.tokenString)
                if let databasePath = summary.databasePath, !databasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HermesField(label: "Database", value: databasePath, mono: true)
                }
                if let sessionTable = summary.sessionTable, !sessionTable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HermesField(label: "Session Table", value: sessionTable, mono: true)
                }
                if !summary.missingColumns.isEmpty {
                    HermesField(label: "Missing Columns", value: summary.missingColumns.joined(separator: ", "))
                }
            }
        }
    }
}

private struct UsageModelCard: View {
    let model: UsageTopModel

    var body: some View {
        HermesCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(model.model)
                        .font(.headline)
                        .foregroundStyle(HermesTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(model.estimatedCostUSD.usdString)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HermesTheme.accent)
                }

                if let provider = model.billingProvider, !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(provider)
                        .font(.caption)
                        .foregroundStyle(HermesTheme.textSecondary)
                }

                HStack(spacing: 12) {
                    HermesField(label: "Sessions", value: model.sessionCount.formatted())
                    HermesField(label: "Tokens", value: model.totalTokens.tokenString)
                }
                HermesField(label: "Cache + Reasoning", value: model.cacheAndReasoningTokens.tokenString)
            }
        }
    }
}

private struct UsageSessionCard: View {
    let session: UsageSessionMetric

    var body: some View {
        HermesCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(session.resolvedTitle)
                    .font(.headline)
                    .foregroundStyle(HermesTheme.textPrimary)
                    .lineLimit(2)

                HStack(spacing: 12) {
                    HermesField(label: "Input", value: session.inputTokens.tokenString)
                    HermesField(label: "Output", value: session.outputTokens.tokenString)
                }
                HermesField(label: "Total", value: session.totalTokens.tokenString)
            }
        }
    }
}

private extension Int64 {
    var tokenString: String {
        formatted(.number)
    }
}

private extension Double {
    var usdString: String {
        formatted(.currency(code: "USD"))
    }
}
