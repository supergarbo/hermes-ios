import Foundation

// Persists connection profiles to a JSON file in Application Support. Credentials
// are NOT stored here (only a Keychain reference id lives on the profile).
struct ConnectionStore {
    let url: URL

    func load() -> [ConnectionProfile] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ConnectionProfile].self, from: data)) ?? []
    }

    func save(_ connections: [ConnectionProfile]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(connections) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
