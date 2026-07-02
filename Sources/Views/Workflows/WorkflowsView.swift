import SwiftUI

// Workflows: reusable prompt presets scoped to the active connection. Each launches
// a fresh Terminal running `hermes chat` (with the profile + any assigned skills)
// and the prompt queued as the opening message. Presets persist locally per
// connection scope; they are not remote state.
struct WorkflowsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var query = ""
    @State private var editor: EditorState?
    @State private var workflowToDelete: WorkflowPreset?

    var body: some View {
        HermesScreen(title: "Workflows") {
            if appState.selectedConnection == nil {
                HermesEmpty(
                    systemImage: "flowchart",
                    title: "No connection",
                    message: "Select a connection to create workflow presets for it."
                )
            } else {
                content
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editor = EditorState(mode: .create, draft: WorkflowDraft())
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(appState.selectedConnection == nil)
            }
        }
        .searchable(text: $query, prompt: "Search workflows")
        .sheet(item: $editor) { state in
            WorkflowEditorSheet(state: state) { draft in
                appState.saveWorkflow(draft, editing: state.mode.editingPreset)
            }
        }
        .confirmationDialog(
            "Remove workflow?",
            isPresented: Binding(get: { workflowToDelete != nil }, set: { if !$0 { workflowToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let workflowToDelete { appState.deleteWorkflow(workflowToDelete) }
                workflowToDelete = nil
            }
            Button("Cancel", role: .cancel) { workflowToDelete = nil }
        } message: {
            if let workflowToDelete {
                Text("\"\(workflowToDelete.name)\" will be removed from this connection.")
            }
        }
        .onAppear { appState.reloadWorkflows() }
    }

    @ViewBuilder
    private var content: some View {
        let items = filtered
        if appState.workflows.isEmpty {
            HermesEmpty(
                systemImage: "flowchart",
                title: "No workflows yet",
                message: "Create a preset prompt to launch in a fresh terminal on this host."
            )
            Button {
                editor = EditorState(mode: .create, draft: WorkflowDraft())
            } label: {
                Label("New workflow", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(HermesButtonStyle())
        } else {
            if items.isEmpty {
                HermesEmpty(systemImage: "magnifyingglass", title: "No matches", message: nil)
            } else {
                ForEach(items) { workflow in
                    WorkflowCard(
                        workflow: workflow,
                        onRun: { appState.runWorkflow(workflow) },
                        onEdit: { editor = EditorState(mode: .edit(workflow), draft: .from(workflow: workflow)) },
                        onDelete: { workflowToDelete = workflow }
                    )
                }
            }
        }
    }

    private var filtered: [WorkflowPreset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return appState.workflows }
        return appState.workflows.filter { $0.matchesSearch(trimmed) }
    }
}

// One preset card: name, prompt preview, skill badges, and actions.
private struct WorkflowCard: View {
    let workflow: WorkflowPreset
    let onRun: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(workflow.name)
                    .font(.headline)
                    .foregroundStyle(HermesTheme.textPrimary)
                Spacer()
                Menu {
                    Button { onEdit() } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) { onDelete() } label: { Label("Remove", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(HermesTheme.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
            }

            if !workflow.promptPreview.isEmpty {
                Text(workflow.promptPreview)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textSecondary)
                    .lineLimit(3)
            }

            if !workflow.assignedSkills.isEmpty {
                WorkflowSkillChips(labels: workflow.assignedSkills.map(\.resolvedName))
            }

            Button(action: onRun) {
                Label("Run in Terminal", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(HermesButtonStyle())
        }
        .padding(16)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous)
                .stroke(HermesTheme.hairline, lineWidth: 1)
        )
    }
}

// Editor identity + mode. `EditorState` is Identifiable so it drives `.sheet(item:)`.
struct EditorState: Identifiable {
    enum Mode {
        case create
        case edit(WorkflowPreset)

        var editingPreset: WorkflowPreset? {
            if case .edit(let p) = self { return p }
            return nil
        }
    }

    let id = UUID()
    let mode: Mode
    var draft: WorkflowDraft
}
