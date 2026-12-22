import AppKit

/// The kinds of screenshot.
enum CaptureMode: CaseIterable, Sendable {
    case area, window, screen, delayed, text, sameArea

    static let delay = 5

    var title: String {
        switch self {
        case .area: "Deo ekrana"
        case .window: "Prozor"
        case .screen: "Ceo ekran"
        case .delayed: "Ceo ekran za \(Self.delay) s"
        case .text: "Tekst sa ekrana"
        case .sameArea: "Ponovi isti deo"
        }
    }

    var symbolName: String {
        switch self {
        case .area: "crop"
        case .window: "macwindow"
        case .screen: "display"
        case .delayed: "timer"
        case .text: "text.viewfinder"
        case .sameArea: "arrow.counterclockwise"
        }
    }

    /// Arguments for macOS's screencapture. `area` is from the top left of the
    /// main screen.
    func arguments(area: CGRect?, file: String) -> [String] {
        switch self {
        case .area, .text: ["-i", "-o", file]
        case .window: ["-i", "-W", "-o", file]
        case .screen, .delayed, .sameArea:
            (area.map { ["-R\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))"] } ?? ["-m"]) + [file]
        }
    }
}

/// screencapture doesn't say which area was picked, so the pointer is followed
/// while it runs.
enum CaptureArea {
    /// The picked area from where the button went down and came up, or nil when
    /// the picture's size says something else was captured, such as a window.
    static func picked(from start: CGPoint, to end: CGPoint, pictureSize: CGSize) -> CGRect? {
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard rect.width >= 4, rect.height >= 4,
              abs(rect.width - pictureSize.width) <= 6, abs(rect.height - pictureSize.height) <= 6
        else { return nil }
        return CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(), width: pictureSize.width.rounded(), height: pictureSize.height.rounded())
    }

    /// Turns an AppKit rectangle or point (from the bottom left) around.
    static func flipped(_ rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
