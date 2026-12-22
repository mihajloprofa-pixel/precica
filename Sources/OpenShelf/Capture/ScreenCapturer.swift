import AppKit
import ImageIO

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
    private static let areaKey = "captureArea"
    private var process: Process?
    private var delayTask: Task<Void, Never>?
    private var followTask: Task<Void, Never>?
    private var press: (start: CGPoint, end: CGPoint)?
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

    /// The area captured last, from the top left of the main screen, if it's
    /// still on a screen.
    var lastArea: CGRect? {
        guard let text = UserDefaults.standard.string(forKey: Self.areaKey) else { return nil }
        let area = NSRectFromString(text)
        let isVisible = NSScreen.screens.contains { Self.flipped($0.frame).contains(area) }
        return isVisible && !area.isEmpty ? area : nil
    }

    func capture(_ mode: CaptureMode = .area) {
        guard process == nil, delayTask == nil else { return }
        guard ScreenAccess.isAllowed else {
            ScreenAccess.ask()
            return
        }
        guard mode == .delayed else {
            run(mode)
            return
        }
        ToastController.shared.show(Toast(systemImage: "timer", title: "Snimam za \(CaptureMode.delay) s"), for: .seconds(CaptureMode.delay - 1))
        delayTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(CaptureMode.delay))
            self?.delayTask = nil
            self?.run(mode)
        }
    }

    private func run(_ mode: CaptureMode) {
        let file: URL
        do {
            // Text is read and thrown away, so its picture never joins the others.
            let folder = mode == .text ? FileManager.default.temporaryDirectory : Self.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            file = OutputNaming.uniqueURL(in: folder, baseName: Self.name(at: .now), pathExtension: "png")
        } catch {
            fail(error.localizedDescription)
            return
        }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let area = mode == .sameArea ? lastArea : screen.map { Self.flipped($0.frame) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = mode.arguments(area: area, file: file.path)
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.finished(file, mode) }
        }
        do {
            try process.run()
            self.process = process
            if mode == .area { followPointer() }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private static func flipped(_ rect: CGRect) -> CGRect {
        CaptureArea.flipped(rect, mainHeight: NSScreen.screens.first?.frame.height ?? 0)
    }

    /// Notes where the button goes down and comes up while the area is picked.
    private func followPointer() {
        press = nil
        followTask?.cancel()
        followTask = Task { [weak self] in
            var wasDown = NSEvent.pressedMouseButtons & 1 != 0
            while let self, !Task.isCancelled {
                let isDown = NSEvent.pressedMouseButtons & 1 != 0
                let point = Self.flipped(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
                if isDown, !wasDown {
                    self.press = (point, point)
                } else if isDown || wasDown {
                    self.press?.end = point
                }
                wasDown = isDown
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }

    private func finished(_ file: URL, _ mode: CaptureMode) {
        process = nil
        followTask?.cancel()
        followTask = nil
        // Esc leaves no file.
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        if mode == .text {
            readText(in: file)
            return
        }
        if mode == .area, let press, let size = Self.pointSize(of: file),
           let area = CaptureArea.picked(from: press.start, to: press.end, pictureSize: size) {
            UserDefaults.standard.set(NSStringFromRect(area), forKey: Self.areaKey)
        }
        ledger.add(file, at: .now)
        onCaptured?(file)
    }

    private static func pointSize(of file: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return nil }
        let scale = max((properties[kCGImagePropertyDPIWidth] as? Double ?? 72) / 72, 1)
        return CGSize(width: width / scale, height: height / scale)
    }

    // MARK: Text

    /// Vision doesn't know Serbian; these languages share its letters.
    nonisolated static let textLanguages = ["en-US", "cs-CZ", "pl-PL", "ru-RU"]

    private func readText(in file: URL) {
        Task {
            let text = await Task.detached { () -> String? in
                defer { try? FileManager.default.removeItem(at: file) }
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return try? OCR.recognize(image, languages: Self.textLanguages).map(\.text).joined(separator: "\n")
            }.value
            guard let text, !text.isEmpty else {
                ToastController.shared.show(Toast(systemImage: "text.viewfinder", title: "Nema teksta na tom delu"))
                return
            }
            // It may be a patient's page, so it stays out of the history.
            ClipboardHistory.shared.putDerivedText(text)
            ToastController.shared.show(Toast(systemImage: "text.viewfinder", title: "Tekst je kopiran", subtitle: text.components(separatedBy: "\n").first))
        }
    }

    // MARK: Recent

    /// The newest screenshots, newest first.
    nonisolated static func recent(in folder: URL, limit: Int) -> [URL] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return files.filter { FileKind(url: $0) == .image }
            .map { ($0, (try? $0.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
            .prefix(limit).map(\.0)
    }

    nonisolated static func thumbnail(of file: URL, side: CGFloat) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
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
