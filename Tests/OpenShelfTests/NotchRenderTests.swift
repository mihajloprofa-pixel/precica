import AppKit
import CryptoKit
import SwiftUI
import Testing
@testable import OpenShelf

/// Draws every page of the notch panel offscreen, to look at. Only runs with
/// PRECICA_RENDER=<folder>.
@Suite(.serialized)
struct NotchRenderTests {
    static let folder = ProcessInfo.processInfo.environment["PRECICA_RENDER"]

    @MainActor @Test(.enabled(if: folder != nil)) func pages() async throws {
        let folder = URL(fileURLWithPath: try #require(Self.folder))
        let model = NotchModel(), controller = NotchController()
        model.isPresented = true
        func draw(_ name: String) async throws {
            let view = NSHostingView(rootView: NotchView(model: model, controller: controller).background(Color.gray))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: NotchLayout.size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("\(name).png"))
        }
        model.urls = [URL(fileURLWithPath: "/tmp/Slika iz ordinacije.heic")]
        model.fileSections = NotchCatalog.sections(
            kinds: [.image],
            formats: [.png, .jpg, .heic, .webp, .pdf, .avif, .tiff, .bmp, .docx, .icns, .ico, .zip],
            tools: WheelOrdering.imageTools.filter { $0 != .combinePDF && $0 != .gifLoop }, helper: nil
        )
        model.highlight = 1
        try await draw("1-fajl")
        model.urls = []
        model.fileSections = NotchCatalog.withoutFiles
        model.highlight = nil
        try await draw("2-bez-fajla")
        model.page = .capture
        model.canRepeatCapture = true
        model.recentCaptures = ["a", "b", "c"].map { URL(fileURLWithPath: "/tmp/\($0).png") }
        try await draw("2-snimak-delovi")

        let vaultFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: vaultFolder) }
        SnippetStore.shared.open(ClipboardVault(folder: vaultFolder, key: SymmetricKey(size: .bits256)))
        _ = SnippetStore.shared.save(Snippet(title: "Potvrda termina", text: "Poštovani, vaš termin je potvrđen."))
        _ = SnippetStore.shared.save(Snippet(title: "", text: "Ulica 5, Beograd"))
        model.page = .snippets
        try await draw("3-tekstovi")
        model.draft = SnippetStore.shared.items[0]
        model.isNewDraft = false
        model.page = .snippetEditor
        try await draw("4-izmena")

        model.result = NotchResult(saved: [URL(fileURLWithPath: "/tmp/Snimak 2026-12-22 u 17.10.05.png")], originals: [], isCapture: true)
        model.page = .result
        try await draw("5-snimak")
        let names = ["Safari", "Mail", "Finder", "Notes", "Pages"]
        model.windows = zip(names, WindowLetters.assign(names)).enumerated().map { index, pair in
            OpenWindow(id: CGWindowID(index + 1), pid: getpid(), appName: pair.0, title: "Prozor \(index + 1)", frame: .zero, letter: pair.1)
        }
        model.page = .windows
        try await draw("6-prozori")
        model.monitor.load(display: CGMainDisplayID())
        model.page = .monitor
        try await draw("7-monitor")
    }
}
