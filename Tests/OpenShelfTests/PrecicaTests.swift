import AppKit
import CryptoKit
import Foundation
import PDFKit
import Testing
import Vision
@testable import OpenShelf

struct NotchCatalogTests {
    private func titles(_ kinds: [FileKind], _ formats: [OutputFormat], _ tools: [FileTool], helper: ExtraTool? = nil) -> [String] {
        NotchCatalog.cards(kinds: kinds, formats: formats, tools: tools, helper: helper).main.map(\.title)
    }

    @Test func cardsFollowTheKindOfFile() {
        let pdfFormats: [OutputFormat] = [.docx, .jpg, .png, .zip]
        let pdfTools: [FileTool] = [.organizePages, .splitPDF, .pdfImages, .compressPDF, .ocr]
        #expect(titles([.pdf], pdfFormats, pdfTools) == ["Podeli", "Smanji", "Konvertuj"])
        #expect(titles([.pdf, .pdf], pdfFormats, [.combinePDF] + pdfTools) == ["Spoji u PDF", "Smanji", "Konvertuj"])
        #expect(titles([.image], [.png, .zip], [.compress, .resize, .crop]) == ["Konvertuj", "Veličina", "Smanji"])
        #expect(titles([.video], [.mov, .zip], [.trim, .compressVideo]) == ["Skrati", "Smanji", "Konvertuj"])
        #expect(titles([.document], [.pdf, .docx, .zip], []) == ["U PDF", "U DOCX", "AirDrop"])
        #expect(titles([.spreadsheet], [.xlsx, .csv, .pdf, .zip], []) == ["U PDF", "U XLSX", "U CSV"])
        #expect(titles([], [], []) == ["Kopirano", "Snimak", "QR kod"])
        #expect(NotchCatalog.forCopiedText.main.map(\.title) == ["QR kod", "Čist tekst", "Ćirilica/latinica"])
    }

    @Test func aMissingHelperIsOffered() {
        #expect(titles([.presentation], [.zip], [], helper: .libreOffice).first == "Dodaj LibreOffice")
    }

    @Test func onlyWhatAppliesIsOffered() {
        let cards = NotchCatalog.cards(kinds: [.pdf, .image], formats: [.zip], tools: [.combinePDF], helper: nil)
        let all = cards.main + cards.more
        #expect(!all.contains { $0.action == .formats })
        #expect(!all.contains { $0.action == .papers })
        #expect(Set(all.map(\.action)).count == all.count)
    }

    @Test func pointsMatchCards() {
        let frame = NotchLayout.cardFrame(2, topInset: 32)
        #expect(NotchLayout.card(at: CGPoint(x: frame.midX, y: frame.midY), count: 4, topInset: 32) == 2)
        #expect(NotchLayout.card(at: CGPoint(x: frame.midX, y: frame.midY), count: 2, topInset: 32) == nil)
        #expect(NotchLayout.cardFrame(3, topInset: 0).maxX <= NotchLayout.size.width - NotchLayout.margin + 0.5)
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
