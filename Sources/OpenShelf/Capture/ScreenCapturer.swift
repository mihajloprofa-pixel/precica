import AppKit

/// Takes screenshots with macOS's own picker (drag for an area, Space for a
/// window) and moves them to the Trash a day later unless they're kept.
@MainActor
final class ScreenCapturer {
    static let shared = ScreenCapturer()
    static let keptHours = 24
    private static let ledgerKey = "captureLedger"

    static var folder: URL {
        URL.picturesDirectory.appendingPathComponent("Precica snimci", isDirectory: true)
    }

    var onCaptured: ((URL) -> Void)?

    private var ledger: CaptureLedger {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(ledger), forKey: Self.ledgerKey) }
    }
    private var process: Process?
    private var timer: Timer?

    private init() {
        ledger = UserDefaults.standard.data(forKey: Self.ledgerKey)
            .flatMap { try? JSONDecoder().decode(CaptureLedger.self, from: $0) } ?? CaptureLedger()
    }

    func start() {
        guard timer == nil else { return }
        trashOld()
        let timer = Timer(timeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trashOld() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func capture() {
        guard process == nil else { return }
        guard ScreenAccess.isAllowed else {
            ScreenAccess.ask()
            return
        }
        let file: URL
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            file = OutputNaming.uniqueURL(in: Self.folder, baseName: Self.name(at: .now), pathExtension: "png")
        } catch {
            fail(error.localizedDescription)
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-o", file.path]
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.finished(file) }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func finished(_ file: URL) {
        process = nil
        // Esc leaves no file.
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        ledger.add(file, at: .now)
        onCaptured?(file)
    }

    private func fail(_ reason: String) {
        ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Snimak nije napravljen", subtitle: reason), for: .seconds(3))
    }

    nonisolated static func name(at date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'u' HH.mm.ss"
        return "Snimak " + formatter.string(from: date)
    }

    // MARK: Trash

    /// Whether `url` will go to the Trash by itself.
    func isTemporary(_ url: URL) -> Bool {
        Preferences.shared.trashesCaptures && ledger.contains(url)
    }

    func keep(_ url: URL) {
        ledger.remove(url)
    }

    /// Edited copies of a screenshot that is going to the Trash go too.
    func noteOutputs(_ saved: [URL], from sources: [URL]) {
        guard sources.contains(where: ledger.contains) else { return }
        for url in saved where url.deletingLastPathComponent().standardizedFileURL.path == Self.folder.standardizedFileURL.path {
            ledger.add(url, at: .now)
        }
    }

    private func trashOld() {
        ledger.forgetMissing()
        guard Preferences.shared.trashesCaptures else { return }
        for file in Originals.trash(ledger.due(hours: Self.keptHours, now: .now)) {
            ledger.remove(file.original)
        }
    }
}

/// Screen Recording permission: screenshots, window titles and pictures.
@MainActor
enum ScreenAccess {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    static func ask() {
        if !CGRequestScreenCaptureAccess() {
            ToastController.shared.show(
                Toast(systemImage: "rectangle.dashed.badge.record", title: "Dozvoli Screen Recording", subtitle: "System Settings, Privacy & Security, pa ponovo otvori Prečicu"),
                for: .seconds(5)
            )
        }
    }
}
