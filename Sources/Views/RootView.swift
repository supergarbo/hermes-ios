import SwiftUI

// A tab identity that includes the "More" hub, so it never collides with a real
// section tag.
enum RootTab: Hashable {
    case section(AppSection)
    case more
}

// iPhone-first tab layout: primary sections in the tab bar, the rest under "More".
struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selection: RootTab = .section(.connections)

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.primaryTabs) { section in
                NavigationStack {
                    sectionView(for: section)
                }
                .tabItem { Label(section.title, systemImage: section.systemImage) }
                .tag(RootTab.section(section))
            }

            NavigationStack {
                MoreView()
            }
            .tabItem { Label("More", systemImage: "ellipsis") }
            .tag(RootTab.more)
        }
        .tint(HermesTheme.accent)
        .onAppear { selection = tab(for: appState.selectedSection) }
        .onChange(of: selection) { _, newValue in
            if case .section(let s) = newValue { appState.selectedSection = s }
        }
        // Keep the tab bar in sync when a section is selected programmatically
        // (e.g. "Go to Connections" from another screen). A More-only section maps
        // to the More tab, whose NavigationStack then shows it.
        .onChange(of: appState.selectedSection) { _, newValue in
            let target = tab(for: newValue)
            if target != selection { selection = target }
        }
    }

    // Maps a section to the tab that hosts it: its own tab if primary, else More.
    private func tab(for section: AppSection) -> RootTab {
        AppSection.primaryTabs.contains(section) ? .section(section) : .more
    }
}

// Central routing from an AppSection to its screen. Sections still under
// construction fall through to the placeholder.
@ViewBuilder
func sectionView(for section: AppSection) -> some View {
    switch section {
    case .connections: ConnectionsView()
    case .sessions: SessionsView()
    case .cronjobs: CronJobsView()
    case .kanban: KanbanView()
    case .usage: UsageView()
    case .skills: SkillsView()
    case .files: FilesView()
    case .workflows: WorkflowsView()
    case .terminal: TerminalScreen()
    }
}

struct MoreView: View {
    @EnvironmentObject private var appState: AppState
    @State private var pushed: AppSection?

    var body: some View {
        List {
            ForEach(AppSection.moreSections) { section in
                NavigationLink(value: section) {
                    Label(section.title, systemImage: section.systemImage)
                }
            }
        }
        .navigationTitle("More")
        .navigationDestination(for: AppSection.self) { section in
            sectionView(for: section)
        }
        .navigationDestination(item: $pushed) { section in
            sectionView(for: section)
        }
        #if DEBUG
        // screenshot deep-link: HERMES_SEED_SECTION=skills lands on the pushed screen
        .onAppear {
            if let raw = ProcessInfo.processInfo.environment["HERMES_SEED_SECTION"],
               let section = AppSection(rawValue: raw),
               AppSection.moreSections.contains(section),
               pushed == nil {
                pushed = section
            }
        }
        #endif
    }
}
