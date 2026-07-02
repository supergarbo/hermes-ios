import Foundation

extension ISO8601DateFormatter {
    // Ported verbatim from desktop (called as a func at the model layer).
    static func fractionalSecondsFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

extension JSONDecoder {
    // The one decoder every RPC response should be parsed with. Its ISO-8601
    // (fractional + plain) date strategy matches the Hermes wire format, so any
    // service that later gains a `Date` field decodes correctly instead of
    // silently mis-parsing under the default `.deferredToDate` (review L1).
    static func hermesDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = ISO8601DateFormatter.fractionalSecondsFormatter().date(from: value) {
                return date
            }
            if let date = ISO8601DateFormatter().date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(value)"
            )
        }
        return decoder
    }
}

enum DateFormatters {
    static func relativeFormatter() -> RelativeDateTimeFormatter {
        let cacheKey = "Hermes.relativeFormatter"
        if let formatter = Thread.current.threadDictionary[cacheKey] as? RelativeDateTimeFormatter {
            return formatter
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        Thread.current.threadDictionary[cacheKey] = formatter
        return formatter
    }

    static func shortDateTimeFormatter() -> DateFormatter {
        let cacheKey = "Hermes.shortDateTimeFormatter"
        if let formatter = Thread.current.threadDictionary[cacheKey] as? DateFormatter {
            return formatter
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        Thread.current.threadDictionary[cacheKey] = formatter
        return formatter
    }

    static func shortDateTimeString(from date: Date) -> String {
        shortDateTimeFormatter().string(from: date)
    }

    static func relativeString(from date: Date, to now: Date = Date()) -> String {
        relativeFormatter().localizedString(for: date, relativeTo: now)
    }
}
