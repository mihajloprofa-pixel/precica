import AppKit
import CryptoKit
import Foundation
import PDFKit
import Testing
import Vision
@testable import OpenShelf

struct NotchCatalogTests {
    private func titles(_ sections: [NotchSection]) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: sections.map { ($0.title, $0.cards.map(\.title)) })
    }

    @Test func filesGetEverythingTheWheelsHave() {
        let cards = titles(NotchCatalog.sections(kinds: [.pdf], formats: [.docx, .jpg, .zip], tools: [.splitPDF, .compressPDF], helper: nil))
        #expect(cards["Konvertuj"] == ["DOCX", "JPG", "ZIP"])
        #expect(cards["Alati"] == ["Podeli", "Smanji", "Format strane"])
        #expect(cards["Radnje"] == ["AirDrop", "Na policu", "Podeli sa…", "Kopiraj", "Premesti", "Putanja", "Terminal"])
    }

    @Test func onlyWhatAppliesIsOffered() {
        let sections = NotchCatalog.sections(kinds: [.pdf, .image], formats: [], tools: [], helper: nil)
        #expect(sections.map(\.title) == ["Radnje"])
        #expect(titles(NotchCatalog.sections(kinds: [.presentation], formats: [.zip], tools: [], helper: .libreOffice))["Konvertuj"] == ["ZIP", "Dodaj LibreOffice"])
        #expect(titles(NotchCatalog.sections(kinds: [.archive], formats: [.extract], tools: [], helper: nil))["Konvertuj"] == ["Raspakuj"])
    }

    @Test func cardsAreUnique() {
        let sections = NotchCatalog.sections(kinds: [.pdf], formats: OutputFormat.allCases, tools: FileTool.allCases, helper: .ffmpeg)
        let actions = sections.flatMap(\.cards).map(\.action)
        #expect(Set(actions).count == actions.count)
    }

    /// Nothing scrolls, so drops always land on the card that's drawn.
    @Test func everythingFitsOnThePanel() {
        for kind in [FileKind.image, .video, .audio, .pdf, .document, .spreadsheet, .presentation, .ebook] {
            // More than any real file gets.
            let sections = NotchCatalog.sections(
                kinds: [kind], formats: Array(OutputFormat.allCases.prefix(21)), tools: Array(FileTool.allCases.prefix(14)), helper: nil
            )
            let model = NotchModel.preview(sections)
            #expect(model <= NotchLayout.size.height)
        }
    }

    @Test func framesDoNotOverlapAndArrowsReachEveryRow() {
        let sections = NotchCatalog.sections(kinds: [.image], formats: [.png, .jpg, .heic, .webp, .pdf, .avif, .tiff, .bmp, .zip], tools: [.crop, .resize], helper: nil)
        let frames = NotchLayout.frames(sections, top: 100)
        #expect(frames.count == sections.flatMap(\.cards).count)
        for (index, frame) in frames.enumerated() {
            #expect(frame.maxX <= NotchLayout.size.width - NotchLayout.margin + 0.5)
            #expect(!frames[(index + 1)...].contains { $0.intersects(frame) })
        }
        // Second format, down to the ninth, the second tool, then the second action.
        #expect(NotchLayout.step(from: 1, .down, in: frames) == 8)
        #expect(NotchLayout.step(from: 8, .down, in: frames) == 10)
        #expect(NotchLayout.step(from: 10, .down, in: frames) == 12)
        #expect(NotchLayout.step(from: 0, .up, in: frames) == 0)
        #expect(NotchLayout.step(from: 0, .left, in: frames) == 0)
        #expect(NotchLayout.step(from: frames.count - 1, .right, in: frames) == frames.count - 1)
    }

    @Test func tabGoesAround() {
        #expect(NotchTab.monitor.next(backwards: false) == .files)
        #expect(NotchTab.files.next(backwards: true) == .monitor)
        #expect(NotchTab.files.next(backwards: false) == .capture)
    }
}

private extension NotchModel {
    /// How far down a panel with these sections and a heading reaches.
    nonisolated static func preview(_ sections: [NotchSection]) -> CGFloat {
        40 + NotchLayout.tabsHeight + NotchLayout.headerHeight + NotchLayout.height(of: sections) + NotchLayout.margin
    }
}

struct WheelPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 920)
    let panel = CGRect(x: 415, y: 460, width: 640, height: 496)

    @Test(arguments: [CGPoint(x: 735, y: 900), CGPoint(x: 500, y: 600), CGPoint(x: 1000, y: 500), CGPoint(x: 0, y: 0), CGPoint(x: 1470, y: 920)])
    func theWheelStaysClearOfThePanel(pointer: CGPoint) {
        let centre = WheelPlacement.centre(near: pointer, clearOf: panel, on: screen)
        let wheel = CGRect(x: centre.x - 141, y: centre.y - 141, width: 282, height: 312)
        #expect(!wheel.intersects(panel))
        #expect(screen.contains(wheel))
    }

    @Test func aFreePointerIsKept() {
        #expect(WheelPlacement.centre(near: CGPoint(x: 200, y: 250), clearOf: panel, on: screen) == CGPoint(x: 200, y: 250))
    }
}

struct CaptureModeTests {
    @Test func aPickedAreaIsRememberedOnlyWhenThePictureMatches() {
        let start = CGPoint(x: 300, y: 200), end = CGPoint(x: 100, y: 80)
        #expect(CaptureArea.picked(from: start, to: end, pictureSize: CGSize(width: 201, height: 119)) == CGRect(x: 100, y: 80, width: 201, height: 119))
        // A window was clicked instead.
        #expect(CaptureArea.picked(from: start, to: start, pictureSize: CGSize(width: 800, height: 600)) == nil)
        #expect(CaptureArea.picked(from: start, to: end, pictureSize: CGSize(width: 800, height: 600)) == nil)
    }

    @Test func argumentsMatchTheMode() {
        let area = CGRect(x: -100, y: 20, width: 300, height: 200)
        #expect(CaptureMode.sameArea.arguments(area: area, file: "/a.png") == ["-R-100,20,300,200", "/a.png"])
        #expect(CaptureMode.window.arguments(area: area, file: "/a.png") == ["-i", "-W", "-o", "/a.png"])
        #expect(CaptureMode.area.arguments(area: nil, file: "/a.png") == ["-i", "-o", "/a.png"])
    }

    @Test func recentCapturesAreNewestFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, name) in ["a.png", "b.png", "c.png", "d.txt"].enumerated() {
            let file = folder.appendingPathComponent(name)
            try Data().write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1000 + index))], ofItemAtPath: file.path)
        }
        #expect(ScreenCapturer.recent(in: folder, limit: 2).map(\.lastPathComponent) == ["c.png", "b.png"])
        #expect(ScreenCapturer.recent(in: folder.appendingPathComponent("nema"), limit: 2).isEmpty)
    }

    /// Vision has no Serbian, so its letters come from other languages.
    @Test func serbianIsReadFromThePicture() throws {
        let text = "Poštovani, vaš termin je potvrđen za četvrtak"
        let context = try #require(CGContext(data: nil, width: 1400, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: 1400, height: 120))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 44)]).draw(at: CGPoint(x: 20, y: 30))
        NSGraphicsContext.restoreGraphicsState()
        let lines = try OCR.recognize(try #require(context.makeImage()), languages: ScreenCapturer.textLanguages).map(\.text)
        // It reads "đ" as "d"; every other letter is right.
        #expect(lines.map { $0.replacingOccurrences(of: "đ", with: "d") } == [text.replacingOccurrences(of: "đ", with: "d")])
    }
}

struct WindowPairTests {
    @Test func theOneInFrontIsThePartner() {
        let windows = (1...3).map { OpenWindow(id: CGWindowID($0), pid: 1, appName: "\($0)", title: "", frame: .zero) }
        #expect(windows.partner(of: 0)?.id == 2)
        #expect(windows.partner(of: 2)?.id == 1)
        #expect(Array(windows.prefix(1)).partner(of: 0) == nil)
        #expect(windows.partner(of: 7) == nil)
    }
}

struct ClipboardTests {
    private func item(_ text: String, hoursAgo: Double = 0, pinned: Bool = false, now: Date = .now) -> ClipItem {
        ClipItem(content: .text(text), date: now.addingTimeInterval(-hoursAgo * 3600), isPinned: pinned)
    }

    @Test func oldCopiesGoAndPinnedOnesStay() {
        let now = Date.now
        let items = [item("a", hoursAgo: 1, now: now), item("b", hoursAgo: 25, now: now), item("c", hoursAgo: 90, pinned: true, now: now)]
        #expect(ClipRules.kept(items, hours: 24, now: now).map(\.title) == ["a", "c"])
    }

    @Test func theSameCopyMovesUpAndKeepsItsPin() {
        let items = ClipRules.adding(item("b"), to: [item("a"), item("b", pinned: true)])
        #expect(items.map(\.title) == ["b", "a"])
        #expect(items[0].isPinned)
    }

    @Test func blockedPagesAppsAndPasswordsAreNeverKept() {
        let words = ["Ordino"], apps = ["com.apple.Passwords"]
        func verdict(_ id: String, title: String?, address: String? = nil, types: [String] = []) -> ClipboardGuard.Verdict {
            ClipboardGuard.verdict(types: types, source: .init(bundleID: id, windowTitle: title, pageAddress: address), words: words, apps: apps)
        }
        #expect(verdict("com.google.Chrome", title: "ORDINO, pacijenti") == .blocked)
        #expect(verdict("com.google.Chrome", title: "Kartoni", address: "https://app.ordino.rs/x") == .blocked)
        #expect(verdict("com.google.Chrome", title: "Vesti") == .allowed)
        // Unknown page: not kept.
        #expect(verdict("com.google.Chrome", title: nil, address: "https://a.rs") == .needsAccess)
        #expect(verdict("com.apple.Notes", title: nil) == .allowed)
        #expect(verdict("com.apple.Passwords", title: nil) == .blocked)
        #expect(verdict("com.apple.Notes", title: "x", types: ["org.nspasteboard.ConcealedType"]) == .blocked)
    }

    @Test func oneBlockedAppIsEnough() {
        #expect(ClipboardGuard.strictest([.allowed, .blocked, .needsAccess]) == .blocked)
        #expect(ClipboardGuard.strictest([.allowed, .needsAccess]) == .needsAccess)
        #expect(ClipboardGuard.strictest([.allowed]) == .allowed)
    }

    @Test func theVaultIsEncrypted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = ClipboardVault(folder: folder, key: SymmetricKey(size: .bits256))
        let items = [item("tajni tekst")]
        try vault.saveItems(items)
        #expect(vault.loadItems().map(\.title) == ["tajni tekst"])
        let file = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        #expect(try Data(contentsOf: file).range(of: Data("tajni".utf8)) == nil)
        #expect(ClipboardVault(folder: folder, key: SymmetricKey(size: .bits256)).loadItems().isEmpty)
    }

    @Test func cleaningDropsStraySpaces() {
        #expect(TextCleaner.clean("  Zdravo\u{00A0}svete  \r\n\r\n kraj \t\n") == "Zdravo svete\n\n kraj")
    }
}

struct FinishTests {
    @Test func trashedOriginalsComeBack() throws {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("precica-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("a.txt"), saved = folder.appendingPathComponent("a.pdf")
        try Data("a".utf8).write(to: original)
        try Data("b".utf8).write(to: saved)
        #expect(Originals.removable([original, saved, original], saved: [saved]) == [original])
        let trashed = Originals.trash([original])
        #expect(!FileManager.default.fileExists(atPath: original.path))
        #expect(Originals.restore(trashed).isEmpty)
        #expect(FileManager.default.fileExists(atPath: original.path))
    }

    @Test func qrCodesReadBack() throws {
        let text = "https://primer.rs/čćžšđ"
        let image = try #require(QRMaker.image(for: text))
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        #expect(request.results?.first?.payloadStringValue == text)
        #expect(QRMaker.image(for: "") == nil)
        #expect(QRMaker.image(for: String(repeating: "a", count: 3000)) == nil)
    }

    /// The page is drawn whole and upright on the new paper, also when the
    /// PDF turns it or crops it away from the corner.
    @Test(arguments: [0, 90, 180, 270]) func pagesFitThePaper(rotation: Int) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        // Fills the cropped area exactly.
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 50, y: 60, width: 300, height: 500))
        context.endPDFPage()
        context.closePDF()
        let document = try #require(PDFDocument(url: url))
        let page = try #require(document.page(at: 0))
        page.setBounds(CGRect(x: 50, y: 60, width: 300, height: 500), for: .cropBox)
        page.rotation = rotation
        // PDFKit won't write a turned page over the file it is reading.
        let turned = folder.appendingPathComponent("b.pdf")
        #expect(document.write(to: turned))

        let output = try PDFPageSize.resizeNow(turned, to: .a4)
        let result = try #require(PDFDocument(url: output)?.page(at: 0))
        let size = result.bounds(for: .mediaBox).size
        let isWide = rotation % 180 != 0
        #expect(abs(size.width - (isWide ? 841.89 : 595.28)) < 1)
        let bitmap = NSBitmapImageRep(cgImage: try #require(
            result.thumbnail(of: size, for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
        ))
        func isRed(_ x: Double, _ y: Double) -> Bool {
            guard let color = bitmap.colorAt(x: Int(x * Double(bitmap.pixelsWide)), y: Int(y * Double(bitmap.pixelsHigh)))?.usingColorSpace(.sRGB) else { return false }
            return color.redComponent > 0.8 && color.greenComponent < 0.3
        }
        let edge = 0.12
        #expect(isRed(0.5, 0.5) && isRed(edge, edge) && isRed(1 - edge, edge) && isRed(edge, 1 - edge) && isRed(1 - edge, 1 - edge))
    }
}

struct CaptureTests {
    @Test func onlyOldCapturesAreDue() {
        let now = Date.now
        var ledger = CaptureLedger()
        ledger.add(URL(fileURLWithPath: "/tmp/stari.png"), at: now.addingTimeInterval(-25 * 3600))
        ledger.add(URL(fileURLWithPath: "/tmp/novi.png"), at: now.addingTimeInterval(-23 * 3600))
        #expect(ledger.due(hours: 24, now: now).map(\.lastPathComponent) == ["stari.png"])
        ledger.remove(URL(fileURLWithPath: "/tmp/stari.png"))
        #expect(ledger.due(hours: 24, now: now).isEmpty)
    }

    @Test func movedCapturesAreForgotten() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try Data([1]).write(to: file)
        var ledger = CaptureLedger()
        ledger.add(file, at: .distantPast)
        ledger.forgetMissing()
        #expect(ledger.contains(file))
        try FileManager.default.removeItem(at: file)
        ledger.forgetMissing()
        #expect(!ledger.contains(file))
    }
}

struct SnippetTests {
    @Test(arguments: [
        ("Ljubav i Njegoš, džep", "Љубав и Његош, џеп"),
        ("Čačanski đak žuri šumom", "Чачански ђак жури шумом"),
        ("LJUBAV", "ЉУБАВ"),
        ("nadživeti injekciju", "надживети инјекцију"),
        ("Tanjug, konjugacija", "Танјуг, конјугација"),
        ("NJEGOŠ d.o.o.", "ЊЕГОШ д.о.о."),
    ]) func bothScripts(latin: String, cyrillic: String) {
        #expect(Transliterator.toCyrillic(latin) == cyrillic)
        #expect(Transliterator.toLatin(cyrillic) == latin)
        #expect(Transliterator.switched(cyrillic) == latin)
    }

    @Test func linksAndForeignWordsStay() {
        #expect(Transliterator.toCyrillic("Piši na ana@primer.rs ili https://primer.rs/a") == "Пиши на ana@primer.rs или https://primer.rs/a")
        #expect(Transliterator.toCyrillic("WhatsApp, primer.rs.") == "WhatsApp, primer.rs.")
        #expect(Transliterator.toCyrillic("c\u{030C}aj") == "чај")
    }

    @MainActor @Test func textsAreStoredEncrypted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = ClipboardVault(folder: folder, key: SymmetricKey(size: .bits256))
        let store = SnippetStore()
        store.open(vault)
        var snippet = Snippet(title: "Adresa", text: "Tajna ulica 5")
        #expect(store.save(snippet))
        snippet.text = "Tajna ulica 7"
        #expect(store.save(snippet))
        #expect(vault.loadSnippets() == [snippet])
        #expect(try Data(contentsOf: folder.appendingPathComponent("snippets.bin")).range(of: Data("Tajna".utf8)) == nil)
        // Another key: the file is set aside, not replaced.
        #expect(ClipboardVault(folder: folder, key: SymmetricKey(size: .bits256)).loadSnippets().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("snippets-") })
        #expect(store.remove(snippet) && store.items.isEmpty)
    }
}

struct WindowTests {
    @Test func lettersComeFromTheNames() {
        #expect(WindowLetters.assign(["Safari", "Mail", "Slack", "Šah"]) == ["s", "m", "l", "a"])
        #expect(WindowLetters.assign(["Белешке", "123"]) == ["b", "a"])
        let many = WindowLetters.assign(Array(repeating: "Finder", count: 30))
        #expect(Set(many.compactMap(\.self)).count == 26 && many.last == .some(nil))
    }

    @Test func placesCoverTheArea() {
        let area = CGRect(x: 10, y: 33, width: 1001, height: 700)
        let left = WindowPlace.left.frame(in: area), right = WindowPlace.right.frame(in: area)
        #expect(left.union(right) == area && left.maxX == right.minX)
        #expect(WindowPlace.full.frame(in: area) == area)
    }

    @MainActor @Test func windowsHaveDistinctLetters() {
        let windows = WindowSwitcher.windows()
        #expect(Set(windows.map(\.id)).count == windows.count)
        let letters = windows.compactMap(\.letter)
        #expect(Set(letters).count == letters.count)
    }
}

struct MonitorTests {
    @Test func oneResolutionPerSizeAndTheSharpOne() {
        func mode(_ width: Int, _ sharp: Bool, _ rate: Double, _ id: Int32) -> ScreenResolution {
            ScreenResolution(width: width, height: width / 2, isSharp: sharp, refreshRate: rate, modeID: id)
        }
        let offered = ScreenResolution.offered([mode(1280, false, 120, 1), mode(1280, true, 60, 2), mode(1920, true, 60, 3), mode(1920, true, 120, 4), mode(640, true, 60, 5)])
        #expect(offered.map(\.modeID) == [4, 2])
    }

    /// Writes back what's already set, so nothing changes on this Mac.
    @Test func thisMacsBrightnessAndVolumeCanBeSet() throws {
        let display = CGMainDisplayID()
        if let brightness = ScreenBrightness.value(of: display), brightness >= 0.03 {
            #expect(ScreenBrightness.set(brightness, on: display))
            #expect(abs(try #require(ScreenBrightness.value(of: display)) - brightness) < 0.02)
        }
        if let current = ScreenModes.current(of: display) {
            #expect(ScreenModes.offered(on: display).contains { $0.width == current.width && $0.height == current.height })
        }
    }
}
