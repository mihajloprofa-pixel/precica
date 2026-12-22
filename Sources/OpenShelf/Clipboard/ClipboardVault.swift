import CryptoKit
import Foundation
import Security

/// Keeps the clipboard history on disk, encrypted with AES-GCM. The key is in
/// the login keychain, so the files are unreadable on their own.
struct ClipboardVault: Sendable {
    let folder: URL
    private let key: SymmetricKey

    init(folder: URL, key: SymmetricKey) {
        self.folder = folder
        self.key = key
    }

    static var defaultFolder: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("OpenShelf", isDirectory: true)
            .appendingPathComponent("Clipboard", isDirectory: true)
    }

    private var index: URL { folder.appendingPathComponent("history.bin") }

    func loadItems() -> [ClipItem] {
        guard let data = read(index) else { return [] }
        return (try? JSONDecoder().decode([ClipItem].self, from: data)) ?? []
    }

    func saveItems(_ items: [ClipItem]) throws {
        try write(try JSONEncoder().encode(items), to: index)
    }

    private var snippets: URL { folder.appendingPathComponent("snippets.bin") }

    /// The saved texts. A file that can't be read is set aside, so saving a
    /// new text never replaces it.
    func loadSnippets() -> [Snippet] {
        guard FileManager.default.fileExists(atPath: snippets.path) else { return [] }
        if let data = read(snippets), let items = try? JSONDecoder().decode([Snippet].self, from: data) { return items }
        let aside = folder.appendingPathComponent("snippets-\(Int(Date.now.timeIntervalSince1970)).bin")
        try? FileManager.default.moveItem(at: snippets, to: aside)
        return []
    }

    func saveSnippets(_ items: [Snippet]) throws {
        try write(try JSONEncoder().encode(items), to: snippets)
    }

    func loadImage(_ name: String) -> Data? {
        read(imageURL(name))
    }

    func saveImage(_ data: Data, name: String) throws {
        try write(data, to: imageURL(name))
    }

    /// Deletes image files that no item uses any more.
    func removeImages(except used: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "clip" && !used.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func imageURL(_ name: String) -> URL {
        folder.appendingPathComponent(name).appendingPathExtension("clip")
    }

    private func read(_ url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url), let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let sealed = try AES.GCM.seal(data, using: key).combined else { throw CocoaError(.fileWriteUnknown) }
        try sealed.write(to: url, options: .atomic)
    }
}

/// The history's encryption key in the login keychain.
enum VaultKey {
    private static let service = "local.mihajlo.precica"
    private static let account = "clipboard-history"

    /// Read once per launch, so the keychain asks at most once.
    @MainActor static let current = load()

    /// The stored key, or a new one the first time. Nil when the keychain
    /// can't be used (locked, or access refused): the history is then kept in
    /// memory only and nothing is written to disk.
    private static func load() -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            return create()
        default:
            return nil
        }
    }

    private static func create() -> SymmetricKey? {
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "Precica: istorija kopiranja",
            kSecValueData as String: data,
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess ? key : nil
    }
}
