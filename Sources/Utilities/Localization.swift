import Foundation

// Localization lookup. Strings resources (en/zh-Hans/ru) are ported in Phase 7;
// until then this falls back to the key itself, which for this app is written as
// human-readable English, so the UI reads correctly even before catalogs land.
enum L10n {
    static func string(_ key: String) -> String {
        let value = NSLocalizedString(key, bundle: .main, value: key, comment: "")
        return value.isEmpty ? key : value
    }

    static func string(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: string(key), arguments: arguments)
    }
}
