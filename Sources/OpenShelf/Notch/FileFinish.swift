import AppKit

/// Sends files straight to AirDrop's device picker.
@MainActor
enum AirDrop {
    /// Kept while its window is open.
    private static var service: NSSharingService?

    static func send(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            ToastController.shared.show(
                Toast(systemImage: "exclamationmark.triangle", title: "AirDrop nije dostupan", subtitle: "Uključi Wi-Fi i Bluetooth"),
                for: .seconds(3)
            )
            return
        }
        self.service = service
        NSApp.activate()
        service.perform(withItems: urls)
    }
}

/// Moves originals to the Trash and back. Nothing is ever deleted outright.
enum Originals {
    /// The originals that may be offered for the Trash: still there, not one
    /// of the results, and not in another app's storage.
    static func removable(_ sources: [URL], saved: [URL], fileManager: FileManager = .default) -> [URL] {
        func path(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
        let results = Set(saved.map(path))
        var seen: Set<String> = []
        return sources.filter { url in
            seen.insert(path(url)).inserted
                && !results.contains(path(url))
                && fileManager.fileExists(atPath: url.path)
                && !SaveLocation.redirects(url.deletingLastPathComponent())
        }
    }

    /// Whether every result is really on disk; originals stay otherwise.
    static func areSaved(_ urls: [URL], fileManager: FileManager = .default) -> Bool {
        !urls.isEmpty && urls.allSatisfy { fileManager.fileExists(atPath: $0.path) }
    }

    /// Moves files to the Trash; the ones that couldn't be moved stay put.
    static func trash(_ urls: [URL]) -> [TrashedFile] {
        urls.compactMap { url in
            var destination: NSURL?
            guard (try? FileManager.default.trashItem(at: url, resultingItemURL: &destination)) != nil,
                  let inTrash = destination as URL?
            else { return nil }
            return TrashedFile(original: url, inTrash: inTrash)
        }
    }

    /// Puts files back where they were, never over something new there.
    /// Returns the ones that couldn't be put back.
    static func restore(_ files: [TrashedFile]) -> [TrashedFile] {
        files.filter { file in
            guard !FileManager.default.fileExists(atPath: file.original.path) else { return true }
            return (try? FileManager.default.moveItem(at: file.inTrash, to: file.original)) == nil
        }
    }
}
