import Foundation

// Persists workflow presets locally, keyed by a connection's workspace-scope
// fingerprint (matches the desktop model: workflows are client-side prompt
// presets, not remote state). One flat JSON file holds every connection's
// presets; we filter by fingerprint on read.
struct WorkflowStore {
    let url: URL

    private func loadAll() -> [WorkflowPreset] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WorkflowPreset].self, from: data)) ?? []
    }

    private func saveAll(_ presets: [WorkflowPreset]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(presets) {
            try? data.write(to: url, options: .atomic)
        }
    }

    // Presets for one connection scope, newest-updated first.
    func workflows(for fingerprint: String) -> [WorkflowPreset] {
        loadAll()
            .filter { $0.workspaceScopeFingerprint == fingerprint }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func upsert(_ workflow: WorkflowPreset) {
        var all = loadAll()
        if let idx = all.firstIndex(where: { $0.id == workflow.id }) {
            all[idx] = workflow
        } else {
            all.append(workflow)
        }
        saveAll(all)
    }

    func remove(id: UUID) {
        var all = loadAll()
        all.removeAll { $0.id == id }
        saveAll(all)
    }
}
