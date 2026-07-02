import Foundation

// iOS navigation sections. iPhone-first: the primary sections live in a TabView,
// the rest surface under a "More" tab. No keyboard shortcuts (that was macOS).
enum AppSection: String, CaseIterable, Codable, Identifiable, Sendable {
    case sessions
    case terminal
    case kanban
    case cronjobs
    case skills
    case files
    case workflows
    case usage
    case connections

    var id: String { rawValue }

    // Tabs shown directly in the iPhone tab bar; the rest go under "More".
    static var primaryTabs: [AppSection] {
        [.connections, .sessions, .terminal, .kanban]
    }

    static var moreSections: [AppSection] {
        [.cronjobs, .skills, .files, .workflows, .usage]
    }

    // Full ordering used by the iPad sidebar (parity with desktop layout).
    static var sidebarOrder: [AppSection] {
        [.sessions, .terminal, .kanban, .cronjobs, .skills, .files, .workflows, .usage, .connections]
    }

    var title: String {
        switch self {
        case .connections: return "Connections"
        case .files: return "Files"
        case .sessions: return "Sessions"
        case .workflows: return "Workflows"
        case .cronjobs: return "Cron Jobs"
        case .kanban: return "Kanban"
        case .usage: return "Usage"
        case .skills: return "Skills"
        case .terminal: return "Terminal"
        }
    }

    var systemImage: String {
        switch self {
        case .connections: return "server.rack"
        case .files: return "doc.text"
        case .sessions: return "bubble.left.and.bubble.right"
        case .workflows: return "bookmark.square"
        case .cronjobs: return "calendar.badge.clock"
        case .kanban: return "rectangle.3.group"
        case .usage: return "chart.bar.xaxis"
        case .skills: return "book.closed"
        case .terminal: return "terminal"
        }
    }
}
