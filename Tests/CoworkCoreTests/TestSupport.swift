import Foundation

func date(_ value: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let parsed = formatter.date(from: value) {
        return parsed
    }

    formatter.formatOptions = [.withInternetDateTime]
    guard let parsed = formatter.date(from: value) else {
        preconditionFailure("Invalid ISO-8601 date literal: \(value)")
    }
    return parsed
}
