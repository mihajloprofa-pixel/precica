import Foundation

/// What choosing a card does.
enum NotchAction: Hashable, Sendable {
    /// Something the wheel can do too.
    case command(WheelCommand)
    /// Shows every format the files convert to.
    case formats
    /// Shows the paper sizes for a PDF.
    case papers
    case paper(PDFPageSize.Paper)
    case airDrop
    /// Shows the clipboard history.
    case clipboard
    /// Shows the QR code maker.
    case qr
    /// Pastes what's copied without formatting.
    case plainText
    /// Takes a screenshot.
    case capture
    /// Shows the saved texts.
    case snippets
    /// Saves what's copied as a new text.
    case saveSnippet
    /// Pastes what's copied in the other script.
    case transliterate
    /// Shows the open windows.
    case windows
    /// Shows brightness, volume and resolution.
    case monitor
    case newShelf
    /// Opens Settings where a free helper tool is installed.
    case install(ExtraTool)
    case settings
    /// Shows the rest of the cards.
    case more
}

struct NotchCard: Identifiable, Hashable, Sendable {
    let title: String
    let symbolName: String
    let action: NotchAction

    var id: NotchAction { action }

    static let more = NotchCard(title: "Još", symbolName: "ellipsis", action: .more)
}

/// The cards for what's selected: up to three that fit it best, and the rest
/// behind "Još". Only what applies to every file is offered. Pure, so the
/// choice can be tested without files.
enum NotchCatalog {
    struct Cards: Equatable {
        var main: [NotchCard]
        var more: [NotchCard]
    }

    static let mainCount = 3

    private static let clipboardCard = NotchCard(title: "Kopirano", symbolName: "list.clipboard", action: .clipboard)
    private static let qrCard = NotchCard(title: "QR kod", symbolName: "qrcode", action: .qr)
    private static let captureCard = NotchCard(title: "Snimak", symbolName: "camera.viewfinder", action: .capture)
    private static let textCards = [
        NotchCard(title: "Čist tekst", symbolName: "textformat", action: .plainText),
        NotchCard(title: "Ćirilica/latinica", symbolName: "character.book.closed", action: .transliterate),
    ]
    private static let screenCards = [
        NotchCard(title: "Prozori", symbolName: "macwindow.on.rectangle", action: .windows),
        NotchCard(title: "Monitor", symbolName: "display", action: .monitor),
        NotchCard(title: "Nova polica", symbolName: "tray", action: .newShelf),
        NotchCard(title: "Podešavanja", symbolName: "gearshape", action: .settings),
    ]
    private static let snippetsCard = NotchCard(title: "Gotovi tekstovi", symbolName: "text.quote", action: .snippets)
    private static let saveSnippetCard = NotchCard(title: "Sačuvaj tekst", symbolName: "text.badge.plus", action: .saveSnippet)

    /// With nothing selected: what works on the clipboard and the screen.
    static let withoutFiles = Cards(
        main: [clipboardCard, captureCard, qrCard],
        more: [snippetsCard] + textCards + [saveSnippetCard] + screenCards
    )

    /// Right after copying text: what can be done with it.
    static let forCopiedText = Cards(
        main: [qrCard] + textCards,
        more: [saveSnippetCard, snippetsCard, clipboardCard, captureCard] + screenCards
    )

    /// - Parameters:
    ///   - kinds: The kind of each file.
    ///   - formats: Formats every file converts to.
    ///   - tools: Tools that apply to every file.
    ///   - helper: A tool that isn't installed and would add conversions.
    static func cards(kinds: [FileKind], formats: [OutputFormat], tools: [FileTool], helper: ExtraTool?) -> Cards {
        guard let first = kinds.first else { return withoutFiles }
        let kind: FileKind = kinds.allSatisfy { $0 == first } ? first : .other
        let isSeveral = kinds.count > 1

        func tool(_ tool: FileTool) -> NotchCard? {
            tools.contains(tool) ? NotchCard(title: tool.shortName, symbolName: tool.notchSymbol, action: .command(.tool(tool))) : nil
        }
        func format(_ format: OutputFormat, _ title: String? = nil) -> NotchCard? {
            guard formats.contains(format) else { return nil }
            return NotchCard(title: title ?? "U \(format.title)", symbolName: symbol(for: format), action: .command(.convert(format)))
        }
        let realFormats = formats.filter { !ConversionCatalog.archiveFormats.contains($0) && $0 != .extract }
        let convert = realFormats.isEmpty ? nil : NotchCard(title: "Konvertuj", symbolName: "arrow.triangle.2.circlepath", action: .formats)
        let airDrop = NotchCard(title: "AirDrop", symbolName: "dot.radiowaves.left.and.right", action: .airDrop)
        let shelf = NotchCard(title: "Na policu", symbolName: "tray.and.arrow.down", action: .command(.action(.newShelf)))
        let install = helper.map { NotchCard(title: "Dodaj \($0.name)", symbolName: "puzzlepiece.extension", action: .install($0)) }

        let wanted: [NotchCard?] = switch kind {
        case .pdf:
            isSeveral
                ? [tool(.combinePDF), tool(.compressPDF), convert]
                : [tool(.splitPDF), tool(.compressPDF), convert]
        case .image: [convert, tool(.resize), tool(.compress)]
        case .video: [tool(.trim), tool(.compressVideo), convert]
        case .audio: [tool(.trim), convert, tool(.volume)]
        case .document: [format(.pdf), format(.docx), install, airDrop]
        case .spreadsheet: [format(.pdf), format(.xlsx), format(.csv), install, airDrop]
        case .presentation: [format(.pdf), format(.png, "Slajdovi u slike"), format(.pptx), install, airDrop]
        case .archive: [format(.extract, "Raspakuj"), airDrop, shelf]
        case .subtitle, .ebook: [convert, airDrop, shelf]
        case .folder, .other: [tool(.combinePDF), format(.zip), airDrop, shelf]
        }
        var seen: Set<NotchAction> = []
        let ranked = wanted.compactMap { $0 }.filter { seen.insert($0.action).inserted }
        let main = Array(ranked.prefix(mainCount))

        let papers = kind == .pdf ? NotchCard(title: "Format strane", symbolName: "doc.badge.gearshape", action: .papers) : nil
        let actions: [NotchCard] = FileAction.allCases.filter { $0 != .newShelf && $0 != .addToShelf }.map {
            NotchCard(title: $0.serbianTitle, symbolName: $0.systemImage, action: .command(.action($0)))
        }
        seen = Set(main.map(\.action))
        var rest = Array(ranked.dropFirst(mainCount))
        if let papers { rest.append(papers) }
        rest += tools.compactMap { tool($0) }
        let general: [NotchCard?] = [convert, install, airDrop, shelf, format(.zip)]
        rest += general.compactMap { $0 }
        rest += actions
        return Cards(main: main, more: rest.filter { seen.insert($0.action).inserted })
    }

    /// Every format, for the page behind "Konvertuj".
    static func formatCards(_ formats: [OutputFormat]) -> [NotchCard] {
        formats.map { NotchCard(title: $0.title, symbolName: symbol(for: $0), action: .command(.convert($0))) }
    }

    static let paperCards: [NotchCard] = PDFPageSize.Paper.allCases.map {
        NotchCard(title: $0.rawValue, symbolName: "doc", action: .paper($0))
    }

    static func symbol(for format: OutputFormat) -> String {
        switch format {
        case .png, .jpg, .webp, .heic, .tiff, .avif, .bmp, .gif, .icns, .ico: "photo"
        case .pdf: "doc.richtext"
        case .xlsx, .csv, .tsv, .ods, .numbers: "tablecells"
        case .pptx, .key: "rectangle.on.rectangle"
        case .mp4, .mov, .mkv, .webm, .avi, .wmv: "film"
        case .m4a, .mp3, .wav, .aiff, .flac, .ogg, .opus, .wma: "waveform"
        case .srt, .vtt, .ass, .ttml: "captions.bubble"
        case .epub, .mobi, .azw3: "book"
        case .zip, .tar, .tgz, .txz, .sevenZip, .extract: "archivebox"
        case .docx, .txt, .rtf, .html, .md, .odt, .pages: "doc.text"
        }
    }
}

extension FileTool {
    var shortName: String {
        switch self {
        case .compress, .compressPDF, .compressVideo: "Smanji"
        case .metadata, .pdfMetadata, .mediaMetadata: "Metapodaci"
        case .edit: "Podesi"
        case .annotate: "Označi"
        case .addBackground: "Dodaj pozadinu"
        case .crop, .cropVideo: "Iseci kadar"
        case .resize: "Veličina"
        case .removeBackground: "Skini pozadinu"
        case .redact: "Zamuti"
        case .readQR: "Pročitaj QR"
        case .ocr: "Tekst iz slike"
        case .gifLoop: "Petlja"
        case .combinePDF: "Spoji u PDF"
        case .organizePages: "Strane"
        case .splitPDF: "Podeli"
        case .pdfImages: "Strane u slike"
        case .trim: "Skrati"
        case .speed: "Brzina"
        case .mute: "Bez zvuka"
        case .mergeMedia: "Spoji"
        case .splitMedia: "Podeli"
        case .rotateVideo: "Okreni"
        case .stillFrame: "Kadar u sliku"
        case .fitSize: "Do zadate MB"
        case .volume: "Jačina"
        case .mono: "Mono"
        case .audioTags: "Oznake"
        }
    }

    /// The wheel's symbol for the tool.
    var notchSymbol: String { systemImage }
}

extension FileAction {
    var serbianTitle: String {
        switch self {
        case .newShelf: "Na policu"
        case .addToShelf: "Dodaj na policu"
        case .share: "Podeli sa…"
        case .copy: "Kopiraj"
        case .move: "Premesti"
        case .copyPath: "Kopiraj putanju"
        case .terminal: "Terminal"
        }
    }
}
