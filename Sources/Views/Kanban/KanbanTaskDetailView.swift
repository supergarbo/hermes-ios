import SwiftUI

// Read-only detail for one kanban task: metadata, body, comments, recent events.
struct KanbanTaskDetailView: View {
    @EnvironmentObject private var appState: AppState
    let board: KanbanProject
    let task: KanbanTask

    @State private var phase: LoadPhase<KanbanTaskDetail> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                HermesScreen(title: task.resolvedTitle) { HermesLoading(label: "Loading task") }
            case .failed(let msg):
                HermesScreen(title: task.resolvedTitle) {
                    HermesErrorState(message: msg) { Task { await load() } }
                }
            case .loaded(let detail):
                HermesScreen(title: task.resolvedTitle) { body(for: detail) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @ViewBuilder
    private func body(for detail: KanbanTaskDetail) -> some View {
        let t = detail.task
        HermesCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    StatusPill(text: t.status.displayTitle, color: KanbanBoardView.color(for: t.status))
                    if t.priority > 0 {
                        StatusPill(text: "P\(t.priority)", color: HermesTheme.warning)
                    }
                    Spacer()
                }
                if let assignee = t.assignee, !assignee.isEmpty {
                    HermesField(label: "Assignee", value: assignee)
                }
                if let tenant = t.tenant, !tenant.isEmpty {
                    HermesField(label: "Tenant", value: tenant)
                }
                if !t.skills.isEmpty {
                    HermesField(label: "Skills", value: t.skills.joined(separator: ", "))
                }
            }
        }

        if let bodyText = t.body, !bodyText.isEmpty {
            HermesSectionHeader("Description")
            HermesCard {
                Text(bodyText).font(.callout).foregroundStyle(HermesTheme.textPrimary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        if let result = t.result, !result.isEmpty {
            HermesSectionHeader("Result")
            HermesCard {
                Text(result).font(.callout).foregroundStyle(HermesTheme.textPrimary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        if !detail.comments.isEmpty {
            HermesSectionHeader("Comments", count: detail.comments.count)
            ForEach(detail.comments) { comment in
                HermesCard {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(comment.author)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HermesTheme.accent)
                        Text(comment.body)
                            .font(.footnote)
                            .foregroundStyle(HermesTheme.textPrimary)
                    }
                }
            }
        }

        if let log = detail.workerLog, !log.isEmpty {
            HermesSectionHeader("Worker Log")
            HermesCard {
                Text(log)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(HermesTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func load() async {
        guard let session = appState.session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let detail = try await session.kanban.loadTaskDetail(connection: session.connection, boardSlug: board.slug, taskID: task.id)
            phase = .loaded(detail)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}
