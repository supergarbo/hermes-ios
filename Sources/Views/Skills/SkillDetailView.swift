import SwiftUI

// Read-only detail for one skill. Loads the full SKILL.md via the browser service
// and renders metadata as labeled fields plus the raw markdown body in mono. We
// load the detail so fields like version/tags and the file body are accurate even
// when the summary omitted them.
struct SkillDetailView: View {
    @EnvironmentObject private var appState: AppState
    let summary: SkillSummary

    @State private var phase: LoadPhase<SkillDetail> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                HermesScreen(title: summary.resolvedName) { HermesLoading(label: "Loading skill") }
            case .failed(let msg):
                HermesScreen(title: summary.resolvedName) {
                    HermesErrorState(message: msg) { Task { await load() } }
                }
            case .loaded(let detail):
                HermesScreen(title: detail.resolvedName) {
                    metadataSection(detail)
                    bodySection(detail)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @ViewBuilder
    private func metadataSection(_ detail: SkillDetail) -> some View {
        HermesSectionHeader("Details")
        HermesCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    StatusPill(text: detail.sourceLabel, color: detail.source.isLocal ? HermesTheme.accent : HermesTheme.warning)
                    StatusPill(text: "Launchable", color: HermesTheme.success)
                    if detail.isReadOnly {
                        StatusPill(text: "Read-only", color: HermesTheme.textTertiary)
                    }
                }

                if let description = detail.trimmedDescription {
                    HermesField(label: "Description", value: description)
                }
                HermesField(label: "Category", value: detail.resolvedCategory)
                HermesField(label: "Slug", value: detail.slug, mono: true)
                if let version = detail.version, !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HermesField(label: "Version", value: version)
                }
                if !detail.platforms.isEmpty {
                    HermesField(label: "Platforms", value: detail.platforms.joined(separator: ", "))
                }
                if !detail.tags.isEmpty {
                    HermesField(label: "Tags", value: detail.tags.joined(separator: ", "))
                }
                if !detail.relatedSkills.isEmpty {
                    HermesField(label: "Related Skills", value: detail.relatedSkills.joined(separator: ", "))
                }
                if !detail.featureBadges.isEmpty {
                    HermesField(label: "Includes", value: detail.featureBadges.map(\.title).joined(separator: ", "))
                }
                HermesField(label: "Path", value: detail.skillFilePath, mono: true)
            }
        }
    }

    @ViewBuilder
    private func bodySection(_ detail: SkillDetail) -> some View {
        HermesSectionHeader("SKILL.md")
        HermesCard {
            Text(detail.markdownContent)
                .font(HermesTheme.monoFont)
                .foregroundStyle(HermesTheme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func load() async {
        guard let session = appState.session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let detail = try await session.skills.loadSkillDetail(connection: session.connection, locator: summary.locator)
            phase = .loaded(detail)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}
