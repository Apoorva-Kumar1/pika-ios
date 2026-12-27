import Foundation

/// Understands reminders and the time without any AI, so they stay reliable.
enum Command: Equatable {
    case add(at: Date, about: String)
    case needsTime
    case list, clear, undo, time
    case chat(String)
}

enum Commands {
    static func understand(_ said: String, now: Date = Date(), calendar: Calendar = .current) -> Command {
        let text = tidy(said)
        if has(#"\b(cancel|delete|remove|clear)\b"#, text), has(#"\b(reminders?|all|last)\b"#, text) {
            return has(#"\b(all|every|everything)\b"#, text) ? .clear : .undo
        }
        if has(#"\bremind(er)?\b"#, text), !has(#"\b(what|which|list|read|any)\b.*\breminders?\b"#, text) {
            guard let found = when(text, now, calendar) else { return .needsTime }
            var about = swap(#"^.*?\b(remind( me)?|reminder)\b"#, " ", found.rest)
            about = squeeze(about)
            about = swap(#"^((to|for|that|about|please|and)\b ?)+"#, "", about)
            about = squeeze(swap(#"( (to|for|at|in|and|please))+$"#, "", about))
            return .add(at: found.at, about: about.isEmpty ? "your reminder" : about)
        }
        if has(#"\breminders\b"#, text) { return .list }
        if has(#"\b(what time is it|what's the time|what is the time|tell me the time)\b(?! (of|in|for)\b)"#, text) { return .time }
        return .chat(said)
    }

    // MARK: Times

    private static func when(_ input: String, _ now: Date, _ cal: Calendar) -> (at: Date, rest: String)? {
        var t = swap(#"\b(half an hour|half hour)\b"#, "30 minutes", input)
        t = swap(#"\b(an?|1) hour and a half\b"#, "90 minutes", t)
        t = replace(#"\b(\d+) and a half hours?\b"#, t) { "\((Int($0[1]) ?? 0) * 60 + 30) minutes" }
        t = replace(#"\b(\d+) hours? and a half\b"#, t) { "\((Int($0[1]) ?? 0) * 60 + 30) minutes" }
        t = swap(#"\b(in|after) an? (?=second|minute|hour|day)"#, "$1 1 ", t)

        let one = #"\d+(?:\.\d+)? ?(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)\b"#
        if let m = match("\\b(?:in|after) (\(one)(?:(?: and)? \(one))*)", t) {
            var seconds = 0.0
            for part in matches(#"(\d+(?:\.\d+)?) ?([smhd])"#, m[1]) {
                let unit: [String: Double] = ["s": 1, "m": 60, "h": 3600, "d": 86400]
                seconds += (Double(part[1]) ?? 0) * (unit[part[2]] ?? 0)
            }
            guard seconds > 0, seconds < 366 * 86400 else { return nil }
            return (now.addingTimeInterval(seconds), t.replacingOccurrences(of: m[0], with: " "))
        }

        guard let m = match(#"\bat (\d{1,2})(?:[:. ](\d{2}))? ?(am|pm)?\b"#, t) else { return nil }
        var hour = Int(m[1]) ?? 99
        let minute = Int(m[2]) ?? 0
        var half = m[3]
        guard hour < 24, minute < 60, half.isEmpty || (1...12).contains(hour) else { return nil }
        if half.isEmpty, hour < 12, has(#"\b(evening|afternoon|tonight|night)\b"#, t) { half = "pm" }
        if half.isEmpty, has(#"\bmorning\b"#, t) { half = "am" }
        if !half.isEmpty, hour <= 12 { hour = hour % 12 + (half == "pm" ? 12 : 0) }

        let tomorrow = has(#"\btomorrow\b"#, t)
        let base = tomorrow ? cal.date(byAdding: .day, value: 1, to: now)! : now
        guard var date = cal.date(bySettingHour: hour, minute: minute, second: 0, of: base) else { return nil }
        if !tomorrow, date <= now {
            let later = date.addingTimeInterval(12 * 3600)
            if half.isEmpty, (1..<12).contains(hour), later > now { date = later }
            else { date = cal.date(byAdding: .day, value: 1, to: date)! }
        }
        var rest = t.replacingOccurrences(of: m[0], with: " ")
        rest = swap(#"\b((in the|this|tomorrow) (morning|evening|afternoon)|tomorrow|today|tonight)\b"#, " ", rest)
        return (date, rest)
    }

    // MARK: Words to digits

    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                               "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60]

    private static func tidy(_ said: String) -> String {
        var t = said.lowercased().replacingOccurrences(of: "’", with: "'")
        t = swap(#"\b([ap])\s?\.\s?m\b\.?"#, "$1m", t)
        t = swap(#"[,!?]"#, " ", t)
        t = swap(#"\.(?=\s|$)"#, " ", t)
        let small = ones[1...9].joined(separator: "|")
        t = replace("\\b(twenty|thirty|forty|fifty|sixty)(?:[ -](\(small)))?\\b", t) {
            String((tens[$0[1]] ?? 0) + (ones.firstIndex(of: $0[2]) ?? 0))
        }
        let all = ones.joined(separator: "|")
        t = replace("\\b(\(all))\\b(?=\\s+(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?|am|pm|and a half)\\b)", t) {
            String(ones.firstIndex(of: $0[1]) ?? 0)
        }
        t = replace("\\bat (\(all))\\b", t) { "at \(ones.firstIndex(of: $0[1]) ?? 0)" }
        return squeeze(t)
    }

    // MARK: Pattern helpers

    private static func squeeze(_ s: String) -> String {
        swap(#"\s+"#, " ", s).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func matches(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
    private static func match(_ pattern: String, _ s: String) -> [String]? { matches(pattern, s).first }
    private static func has(_ pattern: String, _ s: String) -> Bool { match(pattern, s) != nil }
    private static func swap(_ pattern: String, _ with: String, _ s: String) -> String {
        s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }
    private static func replace(_ pattern: String, _ s: String, _ make: ([String]) -> String) -> String {
        var out = s
        for m in matches(pattern, s) {
            if let r = out.range(of: m[0]) { out.replaceSubrange(r, with: make(m)) }
        }
        return out
    }
}
