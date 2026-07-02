import SwiftUI

// One board's tasks, grouped by status. iPhone-first: a horizontal status filter
// chip row over a vertical task list (reads better than tiny side-by-side columns
// on a phone). Tap a task for its detail.
@MainActor
final class KanbanBoardStore: ObservableObject {
    @Published var phase: LoadPhase<KanbanBoard> = .idle

    func load(slug: String, session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let board = try await session.kanban.loadBoard(connection: session.connection, boardSlug: slug, includeArchived: false)
            phase = .loaded(board)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}

struct KanbanBoardView: View {
    @EnvironmentObject private var appState: AppState
    let board: KanbanProject
    @StateObject private var store = KanbanBoardStore()
    @State private var selectedStatus: KanbanTaskStatus = .todo

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: board.resolvedName) { HermesLoading(label: "Loading board") }
            case .failed(let msg):
                HermesScreen(title: board.resolvedName) {
                    HermesErrorState(message: msg) { Task { await store.load(slug: board.slug, session: appState.session) } }
                }
            case .loaded(let loaded):
                content(loaded)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load(slug: board.slug, session: appState.session) }
    }

    @ViewBuilder
    private func content(_ loaded: KanbanBoard) -> some View {
        let grouped = Dictionary(grouping: loaded.tasks, by: { $0.status })
        let orderedStatuses = Self.statusOrder.filter { grouped[$0] != nil }
        let tasksForSelected = grouped[selectedStatus] ?? []

        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(orderedStatuses, id: \.self) { status in
                        StatusChip(
                            title: status.displayTitle,
                            count: grouped[status]?.count ?? 0,
                            selected: status == selectedStatus,
                            color: Self.color(for: status)
                        ) { selectedStatus = status }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(HermesTheme.bg)

            ScrollView {
                LazyVStack(spacing: 10) {
                    if tasksForSelected.isEmpty {
                        HermesEmpty(systemImage: "tray", title: "Nothing here", message: "No \(selectedStatus.displayTitle.lowercased()) tasks.")
                    } else {
                        ForEach(tasksForSelected) { task in
                            NavigationLink {
                                KanbanTaskDetailView(board: board, task: task).environmentObject(appState)
                            } label: {
                                TaskCard(task: task, color: Self.color(for: task.status))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(HermesTheme.bg.ignoresSafeArea())
        .onAppear {
            // Land on the first non-empty status.
            if grouped[selectedStatus] == nil, let first = orderedStatuses.first {
                selectedStatus = first
            }
        }
    }

    static let statusOrder: [KanbanTaskStatus] = [.triage, .todo, .ready, .running, .blocked, .done, .archived]

    static func color(for status: KanbanTaskStatus) -> Color {
        switch status {
        case .triage: return HermesTheme.textSecondary
        case .todo: return HermesTheme.accent
        case .ready: return HermesTheme.accent
        case .running: return HermesTheme.warning
        case .blocked: return HermesTheme.danger
        case .done: return HermesTheme.success
        case .archived: return HermesTheme.textTertiary
        case .other: return HermesTheme.textSecondary
        }
    }
}

private struct StatusChip: View {
    let title: String
    let count: Int
    let selected: Bool
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.subheadline.weight(.medium))
                Text("\(count)").font(.caption.weight(.semibold)).opacity(0.7)
            }
            .foregroundStyle(selected ? Color.black.opacity(0.85) : color)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? color : color.opacity(0.14))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct TaskCard: View {
    let task: KanbanTask
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(task.resolvedTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HermesTheme.textPrimary)
                    .lineLimit(2)
                Spacer()
                if task.priority > 0 {
                    Image(systemName: "flag.fill").font(.caption2).foregroundStyle(HermesTheme.warning)
                }
            }
            if let body = task.body, !body.isEmpty {
                Text(body).font(.footnote).foregroundStyle(HermesTheme.textSecondary).lineLimit(2)
            }
            HStack(spacing: 8) {
                if let assignee = task.assignee, !assignee.isEmpty {
                    Label(assignee, systemImage: "person.fill").font(.caption2).foregroundStyle(HermesTheme.textTertiary)
                }
                if !task.skills.isEmpty {
                    Label("\(task.skills.count)", systemImage: "sparkles").font(.caption2).foregroundStyle(HermesTheme.textTertiary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HermesTheme.hairline, lineWidth: 1))
    }
}
