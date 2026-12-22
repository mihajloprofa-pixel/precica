import AppKit
import Observation

/// A finished job, for the page that offers what to do next.
struct NotchResult: Equatable {
    var saved: [URL]
    /// The originals that can go to the Trash; empty when there are none, or
    /// when moving them isn't offered.
    var originals: [URL]
    /// Originals already in the Trash, with where each came from.
    var trashed: [TrashedFile] = []
    /// A screenshot: it can be marked up, kept or deleted.
    var isCapture = false
}

struct TrashedFile: Equatable, Sendable {
    let original: URL
    let inTrash: URL
}

@MainActor
@Observable
final class NotchModel {
    enum Page: Equatable {
        case cards, formats, papers, clipboard, qr, result, snippets, snippetEditor, windows, monitor
    }

    var page = Page.cards
    var isPresented = false
    /// Height of the camera housing (or the menu bar) the panel hangs from.
    var topInset: CGFloat = 32
    var isDropping = false

    var urls: [URL] = []
    var cards = NotchCatalog.withoutFiles
    var formats: [OutputFormat] = []
    var showsMore = false
    /// The highlighted card on the current page, by position.
    var highlight: Int?

    var query = "" {
        didSet { clipIndex = 0 }
    }
    var clipIndex = 0

    var windows: [OpenWindow] = []
    var windowImages: [CGWindowID: CGImage] = [:]
    let monitor = MonitorModel()

    /// The text open in the editor.
    var draft = Snippet(title: "", text: "")
    var isNewDraft = true

    var qrText = ""
    var result: NotchResult?

    /// The four across the top: three cards and "Još" when there's more.
    var topCards: [NotchCard] {
        cards.main + (cards.more.isEmpty ? [] : [.more])
    }

    /// Every card on the current page, in the order the number keys follow.
    var pageCards: [NotchCard] {
        switch page {
        case .cards: topCards + (showsMore ? cards.more : [])
        case .formats: NotchCatalog.formatCards(formats)
        case .papers: NotchCatalog.paperCards
        case .clipboard, .qr, .result, .snippets, .snippetEditor, .windows, .monitor: []
        }
    }

    var clips: [ClipItem] {
        ClipRules.ordered(ClipboardHistory.shared.items).filter { $0.matches(query) }
    }

    var snippets: [Snippet] {
        SnippetStore.shared.items.filter { $0.matches(query) }
    }

    var heading: String {
        switch page {
        case .cards where urls.isEmpty: cards == NotchCatalog.forCopiedText ? "Kopiran tekst" : "Ništa nije selektovano"
        case .cards: Self.name(of: urls)
        case .formats: "Konvertuj \(Self.name(of: urls))"
        case .papers: "Format strane"
        case .clipboard: "Kopirano"
        case .qr: "QR kod"
        case .result: result?.isCapture == true ? "Snimak ekrana" : "Gotovo"
        case .windows: "Prozori"
        case .monitor: "Monitor"
        case .snippets: "Gotovi tekstovi"
        case .snippetEditor: isNewDraft ? "Novi tekst" : "Izmeni tekst"
        }
    }

    static func name(of urls: [URL]) -> String {
        urls.count == 1 ? urls[0].lastPathComponent : "Fajlova: \(urls.count)"
    }
}

/// Where things are in the panel. The view lays the top cards out with these
/// numbers, and drops are matched to a card with the same ones.
enum NotchLayout {
    static let size = CGSize(width: 580, height: 470)
    static let margin: CGFloat = 18
    static let headerHeight: CGFloat = 34
    static let cardHeight: CGFloat = 74
    static let gap: CGFloat = 8
    static let columns = 4

    static var cardWidth: CGFloat {
        (size.width - 2 * margin - CGFloat(columns - 1) * gap) / CGFloat(columns)
    }

    /// The frame of card `index` in the first row, from the panel's top left.
    static func cardFrame(_ index: Int, topInset: CGFloat) -> CGRect {
        CGRect(
            x: margin + CGFloat(index) * (cardWidth + gap),
            y: topInset + headerHeight,
            width: cardWidth,
            height: cardHeight
        )
    }

    /// The top card at `point`, measured from the panel's top left.
    static func card(at point: CGPoint, count: Int, topInset: CGFloat) -> Int? {
        (0..<min(count, columns)).first { cardFrame($0, topInset: topInset).contains(point) }
    }

    /// Whether a drag at `point` is close enough to the notch to open it.
    static func isNearNotch(_ point: CGPoint, screen: CGRect, topInset: CGFloat) -> Bool {
        point.y > screen.maxY - max(topInset, 24) - 12 && point.y <= screen.maxY + 1 && abs(point.x - screen.midX) < 150
    }
}
