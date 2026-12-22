import AppKit

/// A window on screen, with the letter that switches to it.
struct OpenWindow: Identifiable, Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    /// Empty without Screen Recording permission.
    let title: String
    /// From the top left of the main screen, as Accessibility has it.
    let frame: CGRect
    var letter: Character?
}

enum WindowLetters {
    /// One letter per name: from the name itself when there's one free, so it
    /// can be guessed, else the next free one. Nil once the alphabet runs out.
    static func assign(_ names: [String]) -> [Character?] {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
        var taken: Set<Character> = []
        func candidates(_ name: String) -> [Character] {
            let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
            return latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter(alphabet.contains)
        }
        // First letters go out first, in order, so a later window's second
        // letter never takes an earlier one's first.
        var letters: [Character?] = names.map { name in
            guard let first = candidates(name).first, taken.insert(first).inserted else { return nil }
            return first
        }
        for index in names.indices where letters[index] == nil {
            letters[index] = (candidates(names[index]) + alphabet).first { taken.insert($0).inserted }
        }
        return letters
    }
}

extension [OpenWindow] {
    /// The window that goes beside the one at `index`: the one in front, or
    /// the next one when that is the one in front.
    func partner(of index: Int) -> OpenWindow? {
        let other = index == 0 ? 1 : 0
        return indices.contains(index) && indices.contains(other) ? self[other] : nil
    }
}

/// Where a window goes on its screen.
enum WindowPlace: CaseIterable, Sendable {
    case left, right, full

    var title: String {
        switch self {
        case .left: "Levo"
        case .right: "Desno"
        case .full: "Ceo ekran"
        }
    }

    var symbolName: String {
        switch self {
        case .left: "rectangle.lefthalf.filled"
        case .right: "rectangle.righthalf.filled"
        case .full: "rectangle.fill"
        }
    }

    func frame(in area: CGRect) -> CGRect {
        let half = (area.width / 2).rounded(.down)
        return switch self {
        case .left: CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
        case .right: CGRect(x: area.minX + half, y: area.minY, width: area.width - half, height: area.height)
        case .full: area
        }
    }
}
