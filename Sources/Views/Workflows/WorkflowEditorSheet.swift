import SwiftUI

// Create/edit a workflow preset: name, prompt, and an optional set of skills to
// pass to `hermes chat`. Skills come from the connected host's launchable skill
// library (loaded lazily); if we can't load them, the name+prompt still work.
struct WorkflowEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let state: EditorState
    let onSave: (WorkflowDraft) -> Bool

    @State private var draft: WorkflowDraft
    @State private var skillCatalog: [SkillSummary] = []
    @State private var skillsPhase: LoadPhase<Void> = .idle
    @State private var showSkillPicker = false

    init(state: EditorState, onSave: @escaping (WorkflowDraft) -> Bool) {
        self.state = state
        self.onSave = onSave
        _draft = State(initialValue: state.draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Morning standup", text: $draft.name)
                        .textInputAutocapitalization(.sentences)
                }

                Section("Prompt") {
                    TextField("What should the agent do?", text: $draft.prompt, axis: .vertical)
                        .lineLimit(4...10)
                }

                Section {
                    skillsSectionContent
                } header: {
                    Text("Skills")
                } footer: {
                    Text("Optional. Assigned skills are passed to hermes chat when this workflow runs.")
                }
            }
            .navigationTitle(state.mode.editingPreset == nil ? "New Workflow" : "Edit Workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if onSave(draft) { dismiss() }
                    }
                    .disabled(draft.validationError != nil)
                }
            }
            .sheet(isPresented: $showSkillPicker) {
                WorkflowSkillPicker(catalog: skillCatalog, draft: $draft)
            }
            .task { await loadSkillsIfNeeded() }
        }
    }

    @ViewBuilder
    private var skillsSectionContent: some View {
        if !draft.selectedSkills.isEmpty {
            ForEach(draft.normalizedSelectedSkills) { ref in
                HStack {
                    Text(ref.resolvedName)
                    Spacer()
                    Button {
                        draft.removeSkill(relativePath: ref.relativePath)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(HermesTheme.danger)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        switch skillsPhase {
        case .loading:
            HStack { ProgressView().controlSize(.small); Text("Loading skills").foregroundStyle(HermesTheme.textSecondary) }
        case .failed(let msg):
            Text(msg).font(.caption).foregroundStyle(HermesTheme.textTertiary)
        default:
            if !skillCatalog.isEmpty {
                Button {
                    showSkillPicker = true
                } label: {
                    Label("Add skills", systemImage: "plus.circle")
                }
            }
        }
    }

    private func loadSkillsIfNeeded() async {
        guard case .idle = skillsPhase else { return }
        guard let session = appState.session else { skillsPhase = .failed("Connect to load skills."); return }
        skillsPhase = .loading
        do {
            let items = try await session.skills.listSkills(connection: session.connection)
            skillCatalog = items
            // Refresh selected refs against the live catalog (names/slugs may update).
            draft.refreshSelectedSkills(using: items)
            skillsPhase = .loaded(())
        } catch {
            skillsPhase = .failed(AppState.describe(error))
        }
    }
}

// Multi-select list of launchable skills for a workflow.
private struct WorkflowSkillPicker: View {
    @Environment(\.dismiss) private var dismiss
    let catalog: [SkillSummary]
    @Binding var draft: WorkflowDraft
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { skill in
                    Button {
                        let selected = draft.containsSkill(relativePath: skill.relativePath)
                        draft.setSkillSelected(!selected, skill: skill)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(skill.resolvedName).foregroundStyle(HermesTheme.textPrimary)
                                Text(skill.relativePath).font(.caption).foregroundStyle(HermesTheme.textTertiary)
                            }
                            Spacer()
                            if draft.containsSkill(relativePath: skill.relativePath) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(HermesTheme.accent)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search skills")
            .navigationTitle("Add Skills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var filtered: [SkillSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return catalog }
        return catalog.filter { $0.matchesSearch(trimmed) }
    }
}

// Simple wrapping chip row for skill labels on a workflow card.
struct WorkflowSkillChips: View {
    let labels: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(HermesTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(HermesTheme.accent.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
    }
}

// Minimal flow layout so chips wrap onto multiple lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth, rowWidth > 0 {
                totalWidth = max(totalWidth, rowWidth - spacing)
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalWidth = max(totalWidth, rowWidth - spacing)
        totalHeight += rowHeight
        return CGSize(width: min(totalWidth, maxWidth), height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
