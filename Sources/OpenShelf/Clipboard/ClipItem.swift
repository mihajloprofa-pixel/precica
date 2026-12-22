import Foundation

/// One remembered copy.
struct ClipItem: Identifiable, Codable, Equatable, Sendable {
    enum Content: Codable, Equatable, Sendable {
        case text(String)
        /// The image itself is an encrypted file of its own in the vault.
        case image(file: String, width: Int, height: Int)
        case files([String])
    }

    var id = UUID()
    var content: Content
    var date: Date
    var isPinned = false
    /// The app it was copied from, e.g. "Mail".
    var appName: String?

    /// What the list and its search show.
    var title: String {
        switch content {
        case .text(let text):
            let line = text.split(whereSeparator: \.isNewline).lazy
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty }
            return String((line ?? "").prefix(200))
        case .image(_, let width, let height):
            return "Slika \(width) × \(height)"
        case .files(let paths):
            let names = paths.map { ($0 as NSString).lastPathComponent }
            return names.count == 1 ? names[0] : "\(names.count) fajla: " + names.joined(separator: ", ")
        }
    }

    var symbolName: String {
        switch content {
        case .text(let text): Self.isLink(text) ? "link" : "text.alignleft"
        case .image: "photo"
        case .files: "doc"
        }
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if case .text(let text) = content { return text.range(of: query, options: options) != nil }
        return title.range(of: query, options: options) != nil
    }

    static func isLink(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host != nil
    }
}

/// The rules for what stays in the history. Pure, so they can be tested.
enum ClipRules {
    static let maxItems = 200
    static let maxTextBytes = 2_000_000
    static let maxImageBytes = 20_000_000

    /// Puts `item` first. The same thing copied again moves up instead of
    /// appearing twice, and keeps its pin.
    static func adding(_ item: ClipItem, to items: [ClipItem]) -> [ClipItem] {
        var item = item
        var rest = items
        if let index = rest.firstIndex(where: { $0.content == item.content }) {
            item.isPinned = rest[index].isPinned
            item.id = rest[index].id
            rest.remove(at: index)
        }
        return [item] + rest
    }

    /// Drops copies older than `hours` and those over the limit; pinned ones stay.
    static func kept(_ items: [ClipItem], hours: Int, now: Date) -> [ClipItem] {
        let cutoff = now.addingTimeInterval(-Double(max(hours, 1)) * 3600)
        var unpinned = 0
        return items.filter { item in
            if item.isPinned { return true }
            guard item.date > cutoff else { return false }
            unpinned += 1
            return unpinned <= maxItems
        }
    }

    /// Pinned first, each group newest first.
    static func ordered(_ items: [ClipItem]) -> [ClipItem] {
        items.filter(\.isPinned) + items.filter { !$0.isPinned }
    }
}

/// Plain text for pasting: no formatting, no stray spaces.
enum TextCleaner {
    static func clean(_ text: String) -> String {
        let text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            // Non-breaking and zero-width spaces, which web pages add.
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        let lines = text.components(separatedBy: "\n").map { line -> String in
            var line = line
            while let last = line.last, last == " " || last == "\t" { line.removeLast() }
            return line
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
