import Foundation

// Local app storage locations. iOS sandbox: Application Support for durable app
// state (connections, host keys, workflows, pins, bookmarks), all device-local.
struct AppPaths {
    let baseDirectory: URL

    init() {
        let fm = FileManager.default
        let support = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let base = support.appendingPathComponent("Hermes", isDirectory: true)
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        self.baseDirectory = base
    }

    var connectionsFile: URL { baseDirectory.appendingPathComponent("connections.json") }
    var hostKeysFile: URL { baseDirectory.appendingPathComponent("host-keys.json") }
    var workflowsFile: URL { baseDirectory.appendingPathComponent("workflows.json") }
    var pinnedSessionsFile: URL { baseDirectory.appendingPathComponent("pinned-sessions.json") }
    var bookmarkedFilesFile: URL { baseDirectory.appendingPathComponent("bookmarked-files.json") }
    var preferencesFile: URL { baseDirectory.appendingPathComponent("preferences.json") }
}
