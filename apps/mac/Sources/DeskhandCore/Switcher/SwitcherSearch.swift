import Foundation

/// Typing in the switcher: a fuzzy match on app name and window title. Higher score = better; ranks:
/// app name prefix, app initials, a word starting with the query, a contiguous fragment, letters in order.
public enum SwitcherSearch {
    public static func score(query: String, appName: String, title: String) -> Int? {
        let query = normalize(query)
        guard !query.isEmpty else { return 0 }
        let app = normalize(appName)
        let titleText = normalize(title)
        var best: Int?
        func offer(_ value: Int) { best = max(best ?? value, value) }
        if app.hasPrefix(query) { offer(1000) }
        if isSubsequence(query, of: initials(appName)) { offer(800) }
        if words(appName).contains(where: { $0.hasPrefix(query) }) { offer(600) }
        if words(title).contains(where: { $0.hasPrefix(query) }) { offer(500) }
        if app.contains(query) { offer(400) }
        if titleText.contains(query) { offer(300) }
        if best == nil, isSubsequence(query, of: app) || isSubsequence(query, of: titleText) { offer(100) }
        return best
    }

    /// Matching rows, best first; ties keep their order.
    public static func filter(_ rows: [SwitcherWindow], query: String) -> [SwitcherWindow] {
        guard !normalize(query).isEmpty else { return rows }
        return rows.enumerated()
            .compactMap { index, row in
                score(query: query, appName: row.appName, title: row.title).map { (row, $0, index) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ł", with: "l")
    }

    /// Words split at spaces and punctuation and at lower→upper case changes ("GitHub" → "git", "hub").
    static func words(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var previousLower = false
        for character in text {
            if !(character.isLetter || character.isNumber) {
                if !current.isEmpty { result.append(current) }
                current = ""
                previousLower = false
                continue
            }
            if character.isUppercase, previousLower, !current.isEmpty {
                result.append(current)
                current = ""
            }
            current.append(character)
            previousLower = character.isLowercase
        }
        if !current.isEmpty { result.append(current) }
        return result.map(normalize)
    }

    static func initials(_ text: String) -> String {
        String(words(text).compactMap(\.first))
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var remaining = Substring(needle)
        for character in haystack where character == remaining.first {
            remaining = remaining.dropFirst()
            if remaining.isEmpty { return true }
        }
        return remaining.isEmpty
    }
}

/// The selected row; `move` wraps (⇥), `moveRow` clamps (↑↓ in the thumbnail grid).
public struct SwitcherSelection: Equatable, Sendable {
    public private(set) var index: Int

    public init(count: Int, start: Int) {
        index = count == 0 ? 0 : min(max(start, 0), count - 1)
    }

    public mutating func move(_ delta: Int, count: Int) {
        guard count > 0 else { return index = 0 }
        index = ((index + delta) % count + count) % count
    }

    public mutating func moveRow(_ delta: Int, columns: Int, count: Int) {
        guard count > 0 else { return index = 0 }
        index = min(max(index + delta * max(columns, 1), 0), count - 1)
    }

    public mutating func clamp(count: Int) {
        index = count == 0 ? 0 : min(index, count - 1)
    }
}
