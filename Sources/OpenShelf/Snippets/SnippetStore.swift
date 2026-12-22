import Foundation
import Observation

/// A text the person saved to paste again.
struct Snippet: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var text: String

    /// The title, or the first line when it's empty.
    var name: String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return String(line.trimmingCharacters(in: .whitespaces).prefix(80))
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return title.range(of: query, options: options) != nil || text.range(of: query, options: options) != nil
    }
}

/// The saved texts, encrypted on disk with the clipboard history's key.
@MainActor
@Observable
final class SnippetStore {
    static let shared = SnippetStore()

    private(set) var items: [Snippet] = []
    /// Without the keychain nothing is written, so texts are lost on quit.
    private(set) var isMemoryOnly = false
    @ObservationIgnored private var vault: ClipboardVault?

    func start() {
        guard let key = VaultKey.current else {
            isMemoryOnly = true
            return
        }
        open(ClipboardVault(folder: ClipboardVault.defaultFolder, key: key))
    }

    func open(_ vault: ClipboardVault) {
        self.vault = vault
        items = vault.loadSnippets()
    }

    /// Adds the text, or replaces the one with the same id. Returns false when
    /// it couldn't be written.
    func save(_ snippet: Snippet) -> Bool {
        var changed = items
        if let index = changed.firstIndex(where: { $0.id == snippet.id }) {
            changed[index] = snippet
        } else {
            changed.append(snippet)
        }
        return store(changed)
    }

    func remove(_ snippet: Snippet) -> Bool {
        store(items.filter { $0.id != snippet.id })
    }

    private func store(_ changed: [Snippet]) -> Bool {
        if let vault, (try? vault.saveSnippets(changed)) == nil { return false }
        items = changed
        return true
    }
}
