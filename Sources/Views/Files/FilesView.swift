import SwiftUI

// Files browser: a read-only remote file explorer rooted at the connected host's
// home directory. iPhone-first: a current-path header with an "Up" control, a
// list of dir/file rows, pull-to-refresh, and tap-through to a mono file viewer.
// The store keeps a path stack (requested paths, last = current) so navigating in
// and out is just reloading the top of the stack.
@MainActor
final class FilesStore: ObservableObject {
    @Published var phase: LoadPhase<RemoteDirectoryListing> = .idle
    // Requested paths for each level we've descended into; last is the current dir.
    private(set) var stack: [String] = []

    var canGoUp: Bool { stack.count > 1 }

    private var currentPath: String { stack.last ?? "~" }

    func loadRoot(session: ConnectionSession?) async {
        if stack.isEmpty { stack = ["~"] }
        await reload(session: session)
    }

    func reset(session: ConnectionSession?) async {
        stack = ["~"]
        await reload(session: session)
    }

    func enter(_ entry: RemoteDirectoryEntry, session: ConnectionSession?) async {
        stack.append(entry.path)
        await reload(session: session)
    }

    func goUp(session: ConnectionSession?) async {
        guard stack.count > 1 else { return }
        stack.removeLast()
        await reload(session: session)
    }

    func reload(session: ConnectionSession?) async {
        guard let session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let listing = try await session.files.listDirectory(
                remotePath: currentPath,
                hermesHome: session.connection.remoteHermesHomePath,
                connection: session.connection
            )
            phase = .loaded(listing)
        } catch {
            // A failed descent shouldn't strand us; drop the level we couldn't open.
            if stack.count > 1 { stack.removeLast() }
            phase = .failed(AppState.describe(error))
        }
    }
}

struct FilesView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = FilesStore()

    var body: some View {
        Group {
            switch store.phase {
            case .idle, .loading:
                HermesScreen(title: "Files") { HermesLoading(label: "Loading files") }
            case .failed(let msg):
                HermesScreen(title: "Files") {
                    HermesErrorState(message: msg) { Task { await store.reload(session: appState.session) } }
                }
            case .loaded(let listing):
                loadedList(listing)
            }
        }
        .task(id: appState.selectedConnectionID) {
            if appState.session == nil { await appState.connectSelected() }
            await store.reset(session: appState.session)
        }
    }

    @ViewBuilder
    private func loadedList(_ listing: RemoteDirectoryListing) -> some View {
        HermesScreen(title: "Files") {
            PathHeader(displayPath: listing.displayPath, canGoUp: store.canGoUp) {
                Task { await store.goUp(session: appState.session) }
            }

            if listing.entries.isEmpty {
                HermesEmpty(systemImage: "folder", title: "Empty folder",
                            message: "Nothing to show in this directory.")
            } else {
                HermesSectionHeader("Contents", count: listing.totalEntryCount)
                ForEach(listing.entries) { entry in
                    entryRow(entry)
                }
                if listing.isTruncated {
                    Text("Showing first \(listing.entries.count) of \(listing.totalEntryCount) entries.")
                        .font(.caption2)
                        .foregroundStyle(HermesTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .refreshable { await store.reload(session: appState.session) }
    }

    @ViewBuilder
    private func entryRow(_ entry: RemoteDirectoryEntry) -> some View {
        if entry.kind == .directory {
            Button {
                Task { await store.enter(entry, session: appState.session) }
            } label: {
                FileEntryRow(entry: entry)
            }
            .buttonStyle(.plain)
            .disabled(!entry.canOpenDirectory)
        } else if entry.kind == .file || entry.kind == .symlink {
            NavigationLink {
                FileViewerView(entry: entry)
                    .environmentObject(appState)
            } label: {
                FileEntryRow(entry: entry)
            }
            .buttonStyle(.plain)
        } else {
            FileEntryRow(entry: entry)
        }
    }
}

// Current-directory header with an Up affordance, styled like a card.
private struct PathHeader: View {
    let displayPath: String
    let canGoUp: Bool
    let goUp: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("CURRENT PATH")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HermesTheme.textTertiary)
                Text(displayPath)
                    .font(HermesTheme.monoFont)
                    .foregroundStyle(HermesTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: 8)
            if canGoUp {
                Button(action: goUp) {
                    Label("Up", systemImage: "arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(HermesButtonStyle(prominent: false))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous).stroke(HermesTheme.hairline, lineWidth: 1))
    }
}

private struct FileEntryRow: View {
    let entry: RemoteDirectoryEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(iconColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HermesTheme.textPrimary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(HermesTheme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if entry.kind == .directory {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HermesTheme.textTertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous).stroke(HermesTheme.hairline, lineWidth: 1))
    }

    private var iconName: String {
        switch entry.kind {
        case .directory: return "folder.fill"
        case .file: return "doc.text"
        case .symlink: return "arrow.up.forward.circle"
        case .other: return "questionmark.circle"
        }
    }

    private var iconColor: Color {
        switch entry.kind {
        case .directory: return HermesTheme.accent
        case .file: return HermesTheme.textSecondary
        case .symlink: return HermesTheme.warning
        case .other: return HermesTheme.textTertiary
        }
    }

    private var subtitle: String? {
        var parts: [String] = []
        if let size = entry.size, entry.kind != .directory {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let modified = entry.modifiedDate {
            parts.append(DateFormatters.relativeString(from: modified))
        }
        if entry.isSymlink { parts.append("symlink") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// Read-only text viewer for a single remote file. Loads via the file service and
// renders the content in a monospaced, selectable block.
struct FileViewerView: View {
    @EnvironmentObject private var appState: AppState
    let entry: RemoteDirectoryEntry

    @State private var phase: LoadPhase<String> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                HermesScreen(title: entry.name) { HermesLoading(label: "Loading file") }
            case .failed(let msg):
                HermesScreen(title: entry.name) {
                    HermesErrorState(message: msg) { Task { await load() } }
                }
            case .loaded(let content):
                HermesScreen(title: entry.name) {
                    HermesField(label: "Path", value: entry.displayPath, mono: true)
                    if content.isEmpty {
                        HermesEmpty(systemImage: "doc", title: "Empty file")
                    } else {
                        HermesCard {
                            Text(content)
                                .font(HermesTheme.monoFont)
                                .foregroundStyle(HermesTheme.textPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let session = appState.session else { phase = .failed("Not connected."); return }
        phase = .loading
        do {
            let snapshot = try await session.files.read(remotePath: entry.path, connection: session.connection)
            phase = .loaded(snapshot.content)
        } catch {
            phase = .failed(AppState.describe(error))
        }
    }
}
