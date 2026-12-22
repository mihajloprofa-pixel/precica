import Foundation

/// The screenshots this app made and when, so only those go to the Trash.
struct CaptureLedger: Codable, Equatable, Sendable {
    /// When each was made, by path.
    private(set) var dates: [String: Date] = [:]

    mutating func add(_ url: URL, at date: Date) {
        dates[url.standardizedFileURL.path] = date
    }

    mutating func remove(_ url: URL) {
        dates[url.standardizedFileURL.path] = nil
    }

    func contains(_ url: URL) -> Bool {
        dates[url.standardizedFileURL.path] != nil
    }

    /// The ones older than `hours`.
    func due(hours: Int, now: Date) -> [URL] {
        let cutoff = now.addingTimeInterval(-Double(hours) * 3600)
        return dates.filter { $0.value <= cutoff }.keys.sorted().map { URL(fileURLWithPath: $0) }
    }

    /// Forgets files that were moved, renamed or deleted: they're the person's now.
    mutating func forgetMissing(fileManager: FileManager = .default) {
        dates = dates.filter { fileManager.fileExists(atPath: $0.key) }
    }
}
