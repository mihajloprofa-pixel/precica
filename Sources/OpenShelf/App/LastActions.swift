import Foundation

/// The last thing done with each kind of file, and with none, so the wheel and
/// the notch panel start there. Only names of actions are kept, never files.
@MainActor
final class LastActions {
    static let shared = LastActions()

    private static let key = "lastActions"
    /// The last action on any file, for a kind nothing was done with yet.
    private static let anyFile = "any"
    private static let noFile = "none"
    private static let captureMode = "capture"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var names: [String: String] {
        get { defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// A case's name; an action renamed in a later version is just forgotten.
    private static func name(_ value: some Any) -> String { String(describing: value) }

    private static func context(_ urls: [URL]) -> String {
        let kinds = Set(urls.map { FileKind(url: $0) })
        return kinds.count == 1 ? "file." + name(kinds.first!) : "file.mixed"
    }

    func note(_ action: NotchAction, for urls: [URL]) {
        guard !urls.isEmpty else { return }
        names[Self.context(urls)] = Self.name(action)
        names[Self.anyFile] = Self.name(action)
    }

    func note(_ action: QuickAction) {
        names[Self.noFile] = Self.name(action)
    }

    func note(_ mode: CaptureMode) {
        names[Self.captureMode] = Self.name(mode)
        note(mode == .text ? QuickAction.captureText : .capture)
    }

    /// Where in `actions` the last one for this kind of file is, else the
    /// last one for any file; nil when these files offer neither.
    func index(in actions: [NotchAction], for urls: [URL]) -> Int? {
        guard !urls.isEmpty else { return nil }
        let names = names
        for name in [names[Self.context(urls)], names[Self.anyFile]].compactMap(\.self) {
            if let index = actions.firstIndex(where: { Self.name($0) == name }) { return index }
        }
        return nil
    }

    var quick: QuickAction? {
        let name = names[Self.noFile]
        return QuickAction.allCases.first { Self.name($0) == name }
    }

    var capture: CaptureMode? {
        let name = names[Self.captureMode]
        return CaptureMode.allCases.first { Self.name($0) == name }
    }
}
