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
        #expect(titles([], [], []) == ["Kopirano", "QR kod", "Čist tekst"])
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
