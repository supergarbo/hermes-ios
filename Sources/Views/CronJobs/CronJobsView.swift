import SwiftUI

// Read-only cron jobs browser for the connected host. Matches the Sessions
// pattern: MainActor store, load phase, searchable cards, pull-to-refresh.
@MainActor
final class CronJobsStore: ObservableObject {
    @Published var phase: LoadPhase<[CronJob]> = .idle
    @Published var query = ""

    func load(session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let jobs = try await session.cron.listJobs(connection: session.connection)
            phase = .loaded(jobs)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }

    func filteredJobs(from jobs: [CronJob]) -> [CronJob] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return jobs }
        return jobs.filter { $0.matchesSearch(trimmed) }
    }
}

struct CronJobsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = CronJobsStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Cron Jobs") { HermesLoading(label: "Loading cron jobs") }
            case .failed(let msg):
                HermesScreen(title: "Cron Jobs") {
                    HermesErrorState(message: msg) { Task { await store.load(session: appState.session) } }
                }
            case .loaded(let jobs):
                loadedList(jobs)
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.load(session: appState.session)
        }
    }

    @ViewBuilder
    private func loadedList(_ jobs: [CronJob]) -> some View {
        let filtered = store.filteredJobs(from: jobs)
        HermesScreen(title: "Cron Jobs") {
            if filtered.isEmpty {
                HermesEmpty(
                    systemImage: "clock.badge",
                    title: store.query.isEmpty ? "No cron jobs" : "No matches",
                    message: store.query.isEmpty ? "Scheduled jobs on this host will show up here." : nil
                )
            } else {
                HermesSectionHeader("Cron Jobs", count: filtered.count)
                ForEach(filtered) { job in
                    CronJobCard(job: job)
                }
            }
        }
        .searchable(text: $store.query, prompt: "Search cron jobs")
        .refreshable { await store.load(session: appState.session) }
    }
}

private struct CronJobCard: View {
    let job: CronJob

    var body: some View {
        HermesCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(job.resolvedName)
                        .font(.headline)
                        .foregroundStyle(HermesTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    StatusPill(text: job.displayState, color: statusColor)
                }

                Text(job.resolvedScheduleDisplay)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textSecondary)
                    .lineLimit(2)

                Text(job.previewPrompt)
                    .font(.caption)
                    .foregroundStyle(HermesTheme.textTertiary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let model = job.displayModel {
                        Text(model)
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.accent)
                            .lineLimit(1)
                    }
                    if let nextRun = job.nextRunAt {
                        Text("Next \(DateFormatters.relativeString(from: nextRun))")
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.textTertiary)
                            .lineLimit(1)
                    }
                    if let lastRun = job.lastRunAt {
                        Text("Last \(DateFormatters.relativeString(from: lastRun))")
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.textTertiary)
                            .lineLimit(1)
                    }
                    if let lastStatus = job.lastStatus, !lastStatus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(lastStatus)
                            .font(.caption2)
                            .foregroundStyle(HermesTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var statusColor: Color {
        if !job.enabled || job.state == .paused { return HermesTheme.warning }
        switch job.state {
        case .scheduled:
            return HermesTheme.success
        case .running:
            return HermesTheme.accent
        case .failed, .error:
            return HermesTheme.danger
        case .paused:
            return HermesTheme.warning
        case .other:
            return job.enabled ? HermesTheme.accent : HermesTheme.warning
        }
    }
}
