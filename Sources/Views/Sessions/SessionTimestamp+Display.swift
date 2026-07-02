import Foundation

// UI-side formatting for a SessionTimestamp. The model stores either a unix
// double or free text; we prefer a relative string ("2h ago") when we can parse a
// date, otherwise fall back to the raw text.
extension SessionTimestamp {
    var display: String? {
        if let date = dateValue {
            return DateFormatters.relativeString(from: date)
        }
        if case .text(let value) = self {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }
}
