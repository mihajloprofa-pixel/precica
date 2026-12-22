import Foundation

/// What choosing a card does.
enum NotchAction: Hashable, Sendable {
    /// Something the wheel can do too.
    case command(WheelCommand)
    /// Shows the paper sizes for a PDF.
    case papers
    case paper(PDFPageSize.Paper)
    case airDrop
    /// Shows the QR code maker.
    case qr
    /// Pastes what's copied without formatting.
    case plainText
    /// Takes a screenshot.
    case capture(CaptureMode)
    /// Saves what's copied as a new text.
    case saveSnippet
    /// Pastes what's copied in the other script.
    case transliterate
    case newShelf
    /// Opens Settings where a free helper tool is installed.
    case install(ExtraTool)
    case settings
}

struct NotchCard: Identifiable, Hashable, Sendable {
    let title: String
    let symbolName: String
    let action: NotchAction

    var id: NotchAction { action }
}

/// A titled group of cards.
struct NotchSection: Equatable, Sendable {
    enum Style: Sendable {
        /// Few cards, easy to hit.
        case large
        /// Many cards at once, for a file's formats and tools.
        case compact
    }

    let title: String
    let cards: [NotchCard]
    var style = Style.large
}

/// The panel's parts, always one click or Tab away.
enum NotchTab: CaseIterable, Sendable {
    case files, capture, windows, clipboard, snippets, monitor

    var title: String {
        switch self {
        case .files: "Fajl"
        case .capture: "Snimak"
        case .windows: "Prozori"
        case .clipboard: "Kopirano"
        case .snippets: "Tekstovi"
        case .monitor: "Monitor"
        }
    }

    var symbolName: String {
        switch self {
        case .files: "doc"
        case .capture: "camera.viewfinder"
        case .windows: "macwindow.on.rectangle"
        case .clipboard: "list.clipboard"
        case .snippets: "text.quote"
        case .monitor: "display"
        }
    }

    func next(backwards: Bool) -> NotchTab {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + (backwards ? all.count - 1 : 1)) % all.count]
    }
}

/// The cards on each part. Only what applies to every file is offered. Pure,
/// so the choice can be tested without files.
enum NotchCatalog {
    static let withoutFiles = [
        NotchSection(title: "Ostalo", cards: [
            NotchCard(title: "Nova polica", symbolName: "tray", action: .newShelf),
            NotchCard(title: "Podešavanja", symbolName: "gearshape", action: .settings),
        ]),
    ]

    /// What can be done with copied text.
    static let textCards = [
        NotchCard(title: "QR kod", symbolName: "qrcode", action: .qr),
        NotchCard(title: "Čist tekst", symbolName: "textformat", action: .plainText),
        NotchCard(title: "Drugo pismo", symbolName: "character.book.closed", action: .transliterate),
        NotchCard(title: "Sačuvaj tekst", symbolName: "text.badge.plus", action: .saveSnippet),
    ]

    /// - Parameter canRepeat: Whether an area was captured before.
    static func capture(canRepeat: Bool) -> [NotchSection] {
        let modes = CaptureMode.allCases.filter { $0 != .sameArea || canRepeat }
        return [NotchSection(title: "Snimi", cards: modes.map {
            NotchCard(title: $0.title, symbolName: $0.symbolName, action: .capture($0))
        })]
    }

    /// Everything the wheels offer for the files, on one page.
    /// - Parameters:
    ///   - formats: Formats every file converts to.
    ///   - tools: Tools that apply to every file.
    ///   - helper: A tool that isn't installed and would add conversions.
    static func sections(kinds: [FileKind], formats: [OutputFormat], tools: [FileTool], helper: ExtraTool?) -> [NotchSection] {
        guard !kinds.isEmpty else { return withoutFiles }
        var convert = formats.map { format in
            NotchCard(title: format == .extract ? "Raspakuj" : format.title, symbolName: symbol(for: format), action: .command(.convert(format)))
        }
        if let helper {
            convert.append(NotchCard(title: "Dodaj \(helper.name)", symbolName: "puzzlepiece.extension", action: .install(helper)))
        }
        var work = tools.map { NotchCard(title: $0.shortName, symbolName: $0.systemImage, action: .command(.tool($0))) }
        if kinds.allSatisfy({ $0 == .pdf }) {
            work.append(NotchCard(title: "Format strane", symbolName: "doc.badge.gearshape", action: .papers))
        }
        let actions = [NotchCard(title: "AirDrop", symbolName: "dot.radiowaves.left.and.right", action: .airDrop)]
            + FileAction.allCases.filter { $0 != .addToShelf }.map {
                NotchCard(title: $0.serbianTitle, symbolName: $0.systemImage, action: .command(.action($0)))
            }
        return [
            NotchSection(title: convertTitle, cards: convert, style: .compact),
            NotchSection(title: "Alati", cards: work, style: .compact),
            NotchSection(title: "Radnje", cards: actions, style: .compact),
        ].filter { !$0.cards.isEmpty }
    }

    static let convertTitle = "Konvertuj"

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
        case .addBackground: "Pozadina"
        case .crop, .cropVideo: "Iseci kadar"
        case .resize: "Veličina"
        case .removeBackground: "Bez pozadine"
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
}

extension FileAction {
    var serbianTitle: String {
        switch self {
        case .newShelf: "Na policu"
        case .addToShelf: "Dodaj na policu"
        case .share: "Podeli sa…"
        case .copy: "Kopiraj"
        case .move: "Premesti"
        case .copyPath: "Putanja"
        case .terminal: "Terminal"
        }
    }
}
