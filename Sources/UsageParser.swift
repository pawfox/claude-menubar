import Foundation

struct UsageWindow {
    let name: String
    let percent: Double
    let resetText: String?
    let resetDate: Date?

    var isSession: Bool { name == "Current session" }

    func isCurrent(at now: Date) -> Bool {
        guard let resetDate else { return true }
        return resetDate > now
    }
}

struct UsageParser {
    private let windowPattern = UsageParser.pattern(#"^(Current [^:]+): (\d+(?:\.\d+)?)% used(.*)$"#)
    private let resetPattern = UsageParser.pattern(#"resets (.+)$"#)
    private let datePattern = UsageParser.pattern(
        #"^(?:([A-Z][a-z]{2}) (\d{1,2})(?:, (\d{4}))?,? (?:at )?)?(\d{1,2})(?::(\d{2}))?\s?(am|pm) \(([^)]+)\)$"#
    )
    private let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    func parse(_ output: String, now: Date) -> [UsageWindow] {
        output.components(separatedBy: .newlines).compactMap { line in
            guard let groups = captures(of: windowPattern, in: line),
                  let name = groups[1],
                  let percent = groups[2].flatMap(Double.init) else { return nil }
            let resetText = groups[3].flatMap { captures(of: resetPattern, in: $0)?[1] }
            return UsageWindow(
                name: name,
                percent: percent,
                resetText: resetText,
                resetDate: resetText.flatMap { parseDate($0, now: now) }
            )
        }
    }

    private func parseDate(_ text: String, now: Date) -> Date? {
        guard let groups = captures(of: datePattern, in: text),
              let hour = groups[4].flatMap(Int.init),
              let zone = groups[7].flatMap(TimeZone.init(identifier:)) else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = hour % 12 + (groups[6] == "pm" ? 12 : 0)
        components.minute = groups[5].flatMap(Int.init) ?? 0

        guard let monthName = groups[1], let day = groups[2].flatMap(Int.init) else {
            guard let date = calendar.date(from: components) else { return nil }
            return date > now ? date : calendar.date(byAdding: .day, value: 1, to: date)
        }

        guard let monthIndex = months.firstIndex(of: monthName) else { return nil }
        components.month = monthIndex + 1
        components.day = day
        if let year = groups[3].flatMap(Int.init) {
            components.year = year
            return calendar.date(from: components)
        }

        guard let date = calendar.date(from: components) else { return nil }
        let halfYear: TimeInterval = 182 * 86_400
        return now.timeIntervalSince(date) > halfYear ? calendar.date(byAdding: .year, value: 1, to: date) : date
    }

    private func captures(of regex: NSRegularExpression, in text: String) -> [String?]? {
        let fullRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: fullRange) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { range in String(text[range]) }
        }
    }

    private static func pattern(_ source: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: source)
    }
}
