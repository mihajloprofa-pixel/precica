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
        case files, papers, capture, clipboard, qr, result, snippets, snippetEditor, windows, monitor

        /// The part of the panel the page belongs to.
        var tab: NotchTab? {
            switch self {
            case .files, .papers: .files
            case .capture: .capture
            case .windows: .windows
            case .clipboard, .qr: .clipboard
            case .snippets, .snippetEditor: .snippets
            case .monitor: .monitor
            case .result: nil
            }
        }
    }

    var page = Page.files
    var isPresented = false
    /// A panel opened with a key is there at once; one opened by a drag or a
    /// finished job slides in.
    var opensInstantly = true
    /// Height of the camera housing (or the menu bar) the panel hangs from.
    var topInset: CGFloat = 32
    var isDropping = false

    var urls: [URL] = []
    var fileSections = NotchCatalog.withoutFiles
    /// Asks for quality and size before a conversion.
    var asksForOptions = false
    /// The highlighted card on the current page, by position.
    var highlight: Int?

    var canRepeatCapture = false
    var recentCaptures: [URL] = []
    var captureImages: [URL: CGImage] = [:]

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

    /// The titled cards on the current page.
    var sections: [NotchSection] {
        switch page {
        case .files: fileSections
        case .papers: [NotchSection(title: "Format strane", cards: NotchCatalog.paperCards)]
        case .capture: NotchCatalog.capture(canRepeat: canRepeatCapture)
        case .clipboard, .qr, .result, .snippets, .snippetEditor, .windows, .monitor: []
        }
    }

    /// Every card on the current page, in the order the number keys follow.
    var pageCards: [NotchCard] { sections.flatMap(\.cards) }

    /// Where the first section starts, from the panel's top.
    var contentTop: CGFloat {
        topInset + NotchLayout.tabsHeight + (heading == nil ? 0 : NotchLayout.headerHeight)
    }

    var clips: [ClipItem] {
        ClipRules.ordered(ClipboardHistory.shared.items).filter { $0.matches(query) }
    }

    var snippets: [Snippet] {
        SnippetStore.shared.items.filter { $0.matches(query) }
    }

    /// What the page is about, where the tab alone doesn't say it.
    var heading: String? {
        switch page {
        case .files, .papers: urls.isEmpty ? nil : Self.name(of: urls)
        case .qr: "QR kod"
        case .result: result?.isCapture == true ? "Snimak ekrana" : "Gotovo"
        case .snippetEditor: isNewDraft ? "Novi tekst" : "Izmeni tekst"
        case .capture, .clipboard, .snippets, .windows, .monitor: nil
        }
    }

    /// How far down the panel's page reaches, for keeping the wheel clear of it.
    var bottom: CGFloat {
        var bottom = contentTop + NotchLayout.height(of: sections)
        if page == .capture, !recentCaptures.isEmpty { bottom += NotchLayout.recentsHeight }
        if page == .files, urls.isEmpty { bottom += NotchLayout.emptyHintHeight }
        return bottom + NotchLayout.margin
    }

    static func name(of urls: [URL]) -> String {
        urls.count == 1 ? urls[0].lastPathComponent : "Fajlova: \(urls.count)"
    }
}

/// Where things are in the panel. The view lays the cards out with these
/// numbers, and drops are matched to a card with the same ones.
enum NotchLayout {
    static let size = CGSize(width: 640, height: 640)
    static let margin: CGFloat = 18
    static let tabsHeight: CGFloat = 48
    static let headerHeight: CGFloat = 26
    static let sectionTitleHeight: CGFloat = 24
    static let gap: CGFloat = 8
    /// Columns of windows and recent screenshots.
    static let columns = 4
    static let recentsHeight: CGFloat = 116
    static let emptyHintHeight: CGFloat = 84

    static var cardWidth: CGFloat { width(columns: columns) }

    static func width(columns: Int) -> CGFloat {
        ((size.width - 2 * margin - CGFloat(columns - 1) * gap) / CGFloat(columns)).rounded(.down)
    }

    static func columns(_ style: NotchSection.Style) -> Int {
        switch style {
        case .large: 3
        case .compact: 7
        }
    }

    static func cardHeight(_ style: NotchSection.Style) -> CGFloat {
        switch style {
        case .large: 74
        case .compact: 48
        }
    }

    static func height(of section: NotchSection) -> CGFloat {
        let columns = columns(section.style)
        let rows = (section.cards.count + columns - 1) / columns
        return sectionTitleHeight + CGFloat(rows) * cardHeight(section.style) + CGFloat(max(rows - 1, 0)) * gap
    }

    static func height(of sections: [NotchSection]) -> CGFloat {
        sections.map(height).reduce(0, +) + CGFloat(max(sections.count - 1, 0)) * gap
    }

    /// Every card's frame, in order, from the panel's top left.
    static func frames(_ sections: [NotchSection], top: CGFloat) -> [CGRect] {
        var y = top
        var frames: [CGRect] = []
        for section in sections {
            let columns = columns(section.style), width = width(columns: columns), height = cardHeight(section.style)
            for index in section.cards.indices {
                frames.append(CGRect(
                    x: margin + CGFloat(index % columns) * (width + gap),
                    y: y + sectionTitleHeight + CGFloat(index / columns) * (height + gap),
                    width: width,
                    height: height
                ))
            }
            y += self.height(of: section) + gap
        }
        return frames
    }

    enum Direction { case left, right, up, down }

    /// The card an arrow key leads to: the neighbour in reading order, or the
    /// closest one in the row above or below.
    static func step(from index: Int, _ direction: Direction, in frames: [CGRect]) -> Int {
        guard frames.indices.contains(index) else { return 0 }
        let current = frames[index]
        switch direction {
        case .left: return max(index - 1, 0)
        case .right: return min(index + 1, frames.count - 1)
        case .up, .down:
            let isDown = direction == .down
            let beyond = frames.filter { isDown ? $0.minY > current.minY : $0.minY < current.minY }
            guard let row = isDown ? beyond.map(\.minY).min() : beyond.map(\.minY).max() else { return index }
            return frames.indices.filter { frames[$0].minY == row }
                .min { abs(frames[$0].midX - current.midX) < abs(frames[$1].midX - current.midX) } ?? index
        }
    }

    /// Whether a drag at `point` is close enough to the notch to open it.
    static func isNearNotch(_ point: CGPoint, screen: CGRect, topInset: CGFloat) -> Bool {
        point.y > screen.maxY - max(topInset, 24) - 12 && point.y <= screen.maxY + 1 && abs(point.x - screen.midX) < 150
    }
}
