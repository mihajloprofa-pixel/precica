import AppKit
import Carbon.HIToolbox

/// Runs the notch panel: opens it for the selection, a drag, the clipboard
/// history or a finished job, and carries out what's chosen.
@MainActor
final class NotchController {
    let model = NotchModel()

    /// Runs what the wheel can run too.
    var onCommand: ((WheelCommand, [URL]) -> Void)?
    /// The files selected on a shelf or in Finder.
    var selection: (() -> [URL])?
    var onNewShelf: (() -> Void)?

    private lazy var panel = makePanel()
    private var hideTask: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var isOpenForDrag = false
    private var isHoveringResult = false

    // MARK: Opening

    /// The shortcut: opens the cards for the selection, or closes the panel.
    func toggle() {
        if model.isPresented, panel.isKeyWindow, model.page != .clipboard {
            close()
        } else {
            // Asked before the panel takes the keyboard.
            showCards(for: selection?() ?? [])
            present(takingKeyboard: true)
        }
    }

    func toggleClipboard() {
        if model.isPresented, panel.isKeyWindow, model.page == .clipboard {
            close()
        } else {
            showClipboard()
            present(takingKeyboard: true)
        }
    }

    func toggleSnippets() {
        if model.isPresented, panel.isKeyWindow, model.page == .snippets {
            close()
        } else {
            showSnippets()
            present(takingKeyboard: true)
        }
    }

    /// The shortcut again moves to the next window, like ⌘Tab.
    func toggleWindows() {
        if model.isPresented, panel.isKeyWindow, model.page == .windows, !model.windows.isEmpty {
            model.highlight = ((model.highlight ?? -1) + 1) % model.windows.count
        } else {
            showWindows()
            present(takingKeyboard: true)
        }
    }

    private func showWindows() {
        model.windows = WindowSwitcher.windows()
        model.windowImages = [:]
        // The first is the one in front already.
        model.highlight = model.windows.isEmpty ? nil : min(1, model.windows.count - 1)
        model.page = .windows
        thumbnailTask?.cancel()
        thumbnailTask = Task { [weak self, ids = model.windows.map(\.id)] in
            await WindowSwitcher.thumbnails(of: ids, width: 2 * NotchLayout.cardWidth) { id, image in
                guard let self, self.model.page == .windows, self.model.isPresented else { return }
                self.model.windowImages[id] = image
            }
        }
    }

    func show(_ window: OpenWindow) {
        close()
        WindowSwitcher.show(window)
    }

    func moveHighlightedWindow(to place: WindowPlace) {
        guard let index = model.highlight, model.windows.indices.contains(index) else { return }
        let window = model.windows[index]
        close()
        if WindowSwitcher.move(window, to: place) {
            WindowSwitcher.show(window)
        } else {
            ToastController.shared.show(Toast(systemImage: "macwindow", title: "Prozor nije pomeren", subtitle: Paster.isAllowed ? nil : "Dozvoli Accessibility"), for: .seconds(3))
        }
    }

    private func showMonitor() {
        let number = panel.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        model.monitor.load(display: number?.uint32Value ?? CGMainDisplayID())
        model.page = .monitor
    }

    func choose(_ resolution: ScreenResolution) {
        guard model.monitor.choose(resolution) else {
            ToastController.shared.show(Toast(systemImage: "display", title: "Rezolucija nije promenjena"), for: .seconds(3))
            return
        }
        // The screen changed size under the panel.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.present(takingKeyboard: true)
        }
    }

    private func showSnippets() {
        model.query = ""
        model.clipIndex = 0
        model.page = .snippets
    }

    /// Whether text was copied in the last two minutes, so it's probably what
    /// the panel was opened for.
    private var hasFreshText: Bool {
        guard let date = ClipboardHistory.shared.lastCopyDate, Date.now.timeIntervalSince(date) < 120 else { return false }
        let pasteboard = NSPasteboard.general
        return pasteboard.availableType(from: [.fileURL]) == nil && pasteboard.availableType(from: [.string]) != nil
    }

    private func showCards(for urls: [URL]) {
        let tools = ExternalTools.current
        let formats = urls.isEmpty ? [] : ConversionCatalog.formats(for: urls, tools: tools)
        var helper = MissingToolAdvice.blockingTool(for: urls, formats: formats, tools: tools)
        if helper == nil, tools.libreOffice == nil, !urls.isEmpty, urls.allSatisfy({ IWorkFormat(url: $0) != nil }) {
            helper = .libreOffice
        }
        model.urls = urls
        model.formats = formats
        model.cards = NotchCatalog.cards(
            kinds: urls.map { FileKind(url: $0) },
            formats: formats,
            tools: FileTool.available(for: urls, tools: tools),
            helper: helper
        )
        if urls.isEmpty, hasFreshText { model.cards = NotchCatalog.forCopiedText }
        model.showsMore = false
        model.highlight = nil
        model.page = .cards
    }

    private func showClipboard() {
        model.query = ""
        model.clipIndex = 0
        model.page = .clipboard
    }

    private func showQR() {
        let copied = NSPasteboard.general.string(forType: .string) ?? ""
        // A link is what a QR code is usually for; other text may be private.
        model.qrText = ClipItem.isLink(copied) ? copied.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        model.page = .qr
    }

    // MARK: Drags

    /// Follows a file drag anywhere on screen and opens near the notch.
    func fileDragMoved(to point: NSPoint, urls: [URL]) {
        guard Preferences.shared.opensNotchOnDrag, !isOpenForDrag, !urls.isEmpty,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(point) || $0.frame.contains(NSPoint(x: point.x, y: point.y - 1)) }),
              NotchLayout.isNearNotch(point, screen: screen.frame, topInset: Self.topInset(of: screen))
        else { return }
        isOpenForDrag = true
        showCards(for: urls)
        present(takingKeyboard: false, on: screen)
    }

    /// The button came up. A drop arrives around the same time, so wait a
    /// moment before deciding there was none.
    func fileDragReleased() {
        guard isOpenForDrag else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, self.isOpenForDrag else { return }
            self.isOpenForDrag = false
            self.close()
        }
    }

    private func dropCard(at point: CGPoint) -> NotchCard? {
        guard model.page == .cards else { return nil }
        let cards = model.topCards
        return NotchLayout.card(at: point, count: cards.count, topInset: model.topInset).map { cards[$0] }
    }

    private func dropped(_ urls: [URL], at point: CGPoint) {
        guard let card = dropCard(at: point) else { return }
        isOpenForDrag = false
        model.isDropping = false
        model.urls = urls
        choose(card)
        if model.isPresented {
            // Cards that lead to another page keep the panel open.
            if PromisedFiles.arePlaceholders(urls) { PromisedFiles.shared.claim(urls) }
            panel.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: Choosing

    func choose(_ card: NotchCard) {
        let urls = model.urls
        switch card.action {
        case .more:
            model.showsMore.toggle()
        case .formats:
            model.highlight = nil
            model.page = .formats
        case .papers:
            model.highlight = nil
            model.page = .papers
        case .clipboard:
            showClipboard()
        case .qr:
            showQR()
        case .command(let command):
            close()
            onCommand?(command, urls)
        case .paper(let paper):
            close()
            withRealFiles(urls) { files in
                ConversionRunner.shared.run(title: "Format strane \(paper.rawValue)", jobs: files.map { [$0] }) { sources, progress in
                    [try await PDFPageSize.resize(sources[0], to: paper, progress: progress)]
                }
            }
        case .airDrop:
            close()
            withRealFiles(urls) { AirDrop.send($0) }
        case .plainText:
            close()
            pasteCopiedText(TextCleaner.clean)
        case .transliterate:
            close()
            pasteCopiedText(Transliterator.switched)
        case .capture:
            capture()
        case .snippets:
            showSnippets()
        case .saveSnippet:
            edit(Snippet(title: "", text: NSPasteboard.general.string(forType: .string) ?? ""), isNew: true)
        case .windows:
            showWindows()
        case .monitor:
            showMonitor()
        case .newShelf:
            close()
            onNewShelf?()
        case .install:
            close()
            SettingsWindowController.shared.show(tab: .extraFormats)
        case .settings:
            close()
            SettingsWindowController.shared.show(tab: .notch)
        }
    }

    /// Waits for files another app promised (Mail, Photos) before using them.
    private func withRealFiles(_ urls: [URL], _ body: @escaping ([URL]) -> Void) {
        guard PromisedFiles.arePlaceholders(urls) else {
            body(urls)
            return
        }
        PromisedFiles.shared.deliver(urls, near: NSEvent.mouseLocation) { received in
            body(PromisedFiles.shared.keep(received))
        }
    }

    /// Pastes the copied text changed by `change`.
    private func pasteCopiedText(_ change: (String) -> String) {
        guard let text = NSPasteboard.general.string(forType: .string), !TextCleaner.clean(text).isEmpty else {
            ToastController.shared.show(Toast(systemImage: "doc.on.clipboard", title: "Nema kopiranog teksta"))
            return
        }
        ClipboardHistory.shared.putDerivedText(change(text))
        Paster.paste()
    }

    // MARK: Screenshots

    func capture() {
        close()
        Task {
            // So the panel isn't in the picture.
            try? await Task.sleep(for: .milliseconds(250))
            ScreenCapturer.shared.capture()
        }
    }

    func captured(_ file: URL) {
        var result = NotchResult(saved: [file], originals: [])
        result.isCapture = true
        show(result)
    }

    func openCapture(in tool: FileTool) {
        guard let result = model.result else { return }
        close()
        onCommand?(.tool(tool), result.saved)
    }

    func keepCapture() {
        guard let file = model.result?.saved.first else { return }
        ScreenCapturer.shared.keep(file)
        close()
        ToastController.shared.show(Toast(systemImage: "checkmark", title: "Snimak ostaje"))
    }

    func trashCapture() {
        guard let result = model.result else { return }
        guard !Originals.trash(result.saved).isEmpty else {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Snimak nije premešten u Trash"), for: .seconds(3))
            return
        }
        close()
        ToastController.shared.show(Toast(systemImage: "trash", title: "Snimak je u Trash-u"))
    }

    // MARK: Saved texts

    func edit(_ snippet: Snippet, isNew: Bool) {
        model.draft = snippet
        model.isNewDraft = isNew
        model.page = .snippetEditor
    }

    func saveDraft() {
        guard !model.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        finishDraft(SnippetStore.shared.save(model.draft))
    }

    func removeDraft() {
        finishDraft(SnippetStore.shared.remove(model.draft))
    }

    private func finishDraft(_ isStored: Bool) {
        guard isStored else {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Tekst nije sačuvan"), for: .seconds(3))
            return
        }
        showSnippets()
    }

    func use(_ snippet: Snippet) {
        ClipboardHistory.shared.putDerivedText(snippet.text)
        close()
        Paster.paste()
    }

    func use(_ clip: ClipItem, pasting: Bool = true) {
        guard ClipboardHistory.shared.copy(clip) else {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Stavka više ne postoji"))
            return
        }
        close()
        if pasting {
            Paster.paste()
        } else {
            ToastController.shared.show(Toast(systemImage: "checkmark", title: "Kopirano"))
        }
    }

    // MARK: QR code

    func copyQR() {
        guard let png = QRMaker.png(for: model.qrText) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        close()
        ToastController.shared.show(Toast(systemImage: "qrcode", title: "QR kod je kopiran"))
    }

    func saveQR() {
        guard let file = writeQR(in: URL.downloadsDirectory) else { return }
        showResult(saved: [file], originals: [])
    }

    func airDropQR() {
        guard let file = writeQR(in: FileManager.default.temporaryDirectory) else { return }
        close()
        AirDrop.send([file])
    }

    private func writeQR(in folder: URL) -> URL? {
        guard let png = QRMaker.png(for: model.qrText) else { return nil }
        let file = OutputNaming.uniqueURL(in: folder, baseName: "QR kod", pathExtension: "png")
        do {
            try png.write(to: file, options: .atomic)
            return file
        } catch {
            ToastController.shared.show(
                Toast(systemImage: "exclamationmark.triangle", title: "QR kod nije sačuvan", subtitle: error.localizedDescription),
                for: .seconds(3)
            )
            return nil
        }
    }

    // MARK: Results

    /// Offers what to do with a finished job. Never replaces a page that's
    /// being used, and goes away by itself.
    func jobFinished(saved: [URL], sources: [URL], replacesOriginals: Bool) {
        let originals = Originals.areSaved(saved) ? Originals.removable(sources, saved: saved) : []
        let trashesNow = replacesOriginals && Preferences.shared.trashesOriginals && !originals.isEmpty
        let trashed = trashesNow ? Originals.trash(originals) : []
        if model.isPresented, model.page != .result {
            if !trashed.isEmpty {
                ToastController.shared.show(Toast(systemImage: "trash", title: "Original je premešten u Trash"), for: .seconds(3))
            }
            return
        }
        showResult(saved: saved, originals: trashed.isEmpty ? originals : [], trashed: trashed)
    }

    private func showResult(saved: [URL], originals: [URL], trashed: [TrashedFile] = []) {
        show(NotchResult(saved: saved, originals: originals, trashed: trashed))
    }

    private func show(_ result: NotchResult) {
        model.result = result
        model.page = .result
        present(takingKeyboard: false)
        scheduleResultClose()
    }

    private func scheduleResultClose() {
        resultTask?.cancel()
        resultTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, !Task.isCancelled, self.model.page == .result, !self.isHoveringResult else { return }
            self.close()
        }
    }

    func hoverResult(_ isInside: Bool) {
        isHoveringResult = isInside
        if !isInside, model.page == .result, model.isPresented { scheduleResultClose() }
    }

    func airDropResult() {
        guard let result = model.result else { return }
        close()
        AirDrop.send(result.saved)
    }

    func copyResult() {
        guard let result = model.result else { return }
        if result.isCapture, let file = result.saved.first, let png = try? Data(contentsOf: file) {
            // The picture for a message, the file for Finder.
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            item.setString(file.absoluteString, forType: .fileURL)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([item])
        } else {
            FileActions.copyFiles(result.saved)
        }
        close()
        ToastController.shared.show(Toast(systemImage: "doc.on.doc", title: "Kopirano"))
    }

    func revealResult() {
        guard let result = model.result else { return }
        close()
        FileActions.reveal(result.saved)
    }

    func trashOriginals() {
        guard var result = model.result else { return }
        guard Originals.areSaved(result.saved) else {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Rezultat nije nađen", subtitle: "Original nije obrisan"), for: .seconds(3))
            return
        }
        let trashed = Originals.trash(result.originals)
        let moved = Set(trashed.map(\.original))
        result.originals.removeAll { moved.contains($0) }
        result.trashed += trashed
        model.result = result
        if trashed.isEmpty {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Original nije premešten u Trash"), for: .seconds(3))
        }
        scheduleResultClose()
    }

    func restoreOriginals() {
        guard var result = model.result else { return }
        let left = Originals.restore(result.trashed)
        let restored = result.trashed.filter { !left.contains($0) }.map(\.original)
        result.trashed = left
        result.originals += restored
        model.result = result
        if !left.isEmpty {
            ToastController.shared.show(Toast(systemImage: "exclamationmark.triangle", title: "Nije vraćeno", subtitle: "Fajl je i dalje u Trash-u"), for: .seconds(3))
        }
        scheduleResultClose()
    }

    // MARK: Panel

    static func topInset(of screen: NSScreen) -> CGFloat {
        // The camera housing, or the menu bar on a screen without one.
        max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY, 24)
    }

    private func present(takingKeyboard: Bool, on screen: NSScreen? = nil) {
        hideTask?.cancel()
        resultTask?.cancel()
        isHoveringResult = false
        let pointer = NSEvent.mouseLocation
        guard let screen = screen ?? NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        model.topInset = Self.topInset(of: screen)
        let size = NotchLayout.size
        panel.setFrame(
            NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height),
            display: true
        )
        if takingKeyboard {
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
        model.isPresented = true
    }

    func close() {
        guard model.isPresented else { return }
        model.isPresented = false
        thumbnailTask?.cancel()
        // Pictures of windows may show private pages.
        model.windowImages = [:]
        model.isDropping = false
        isOpenForDrag = false
        resultTask?.cancel()
        hideTask?.cancel()
        if panel.isKeyWindow {
            // At once, so the keyboard is back with the app in front before ⌘V.
            panel.orderOut(nil)
            return
        }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard let self, !Task.isCancelled else { return }
            self.panel.orderOut(nil)
        }
    }

    private func makePanel() -> NotchPanel {
        let panel = NotchPanel(size: NotchLayout.size)
        let dropView = NotchDropView()
        dropView.onHover = { [weak self] point in
            guard let self else { return }
            self.model.isDropping = point != nil
            let card = point.flatMap { self.dropCard(at: $0) }
            self.model.highlight = card.flatMap { self.model.topCards.firstIndex(of: $0) }
        }
        dropView.accepts = { [weak self] point in
            self?.dropCard(at: point) != nil
        }
        dropView.onDrop = { [weak self] point, urls in
            self?.dropped(urls, at: point)
        }
        dropView.frame = NSRect(origin: .zero, size: NotchLayout.size)
        let hostingView = NotchHostingView(rootView: NotchView(model: model, controller: self))
        hostingView.sizingOptions = []
        hostingView.frame = dropView.bounds
        hostingView.autoresizingMask = [.width, .height]
        dropView.addSubview(hostingView)
        panel.contentView = dropView
        panel.keyDownHandler = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        // A click anywhere else closes the panel, like a menu.
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        return panel
    }

    // MARK: Keyboard

    private func handleKey(_ event: NSEvent) -> Bool {
        let key = Int(event.keyCode)
        if key == kVK_Escape {
            goBack()
            return true
        }
        switch model.page {
        case .clipboard: return handleClipboardKey(event, key: key)
        case .cards, .formats, .papers: return handleCardKey(event, key: key)
        case .snippets: return handleSnippetKey(event, key: key)
        case .windows: return handleWindowKey(event, key: key)
        case .qr, .result, .snippetEditor, .monitor: return false
        }
    }

    /// Esc leaves a page behind a card first, then the panel.
    func goBack() {
        switch model.page {
        case .formats, .papers:
            model.highlight = nil
            model.page = .cards
        case .snippetEditor:
            showSnippets()
        case .cards, .clipboard, .qr, .result, .snippets, .windows, .monitor:
            close()
        }
    }

    private func handleCardKey(_ event: NSEvent, key: Int) -> Bool {
        let cards = model.pageCards
        guard !cards.isEmpty else { return false }
        if let number = Self.number(for: key), event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            if number <= cards.count { choose(cards[number - 1]) }
            return true
        }
        let step: Int
        switch key {
        case kVK_RightArrow, kVK_Tab: step = 1
        case kVK_LeftArrow: step = -1
        case kVK_DownArrow: step = NotchLayout.columns
        case kVK_UpArrow: step = -NotchLayout.columns
        case kVK_Return, kVK_ANSI_KeypadEnter:
            choose(cards[min(model.highlight ?? 0, cards.count - 1)])
            return true
        default: return false
        }
        guard let current = model.highlight else {
            model.highlight = 0
            return true
        }
        model.highlight = min(max(current + step, 0), cards.count - 1)
        return true
    }

    private func handleClipboardKey(_ event: NSEvent, key: Int) -> Bool {
        let clips = model.clips
        let isCommand = event.modifierFlags.contains(.command)
        if isCommand, let number = Self.number(for: key) {
            if number <= clips.count { use(clips[number - 1]) }
            return true
        }
        guard !clips.isEmpty else { return false }
        let index = min(model.clipIndex, clips.count - 1)
        switch key {
        case kVK_DownArrow:
            model.clipIndex = min(index + 1, clips.count - 1)
        case kVK_UpArrow:
            model.clipIndex = max(index - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            // ⌥ only copies.
            use(clips[index], pasting: !event.modifierFlags.contains(.option))
        case kVK_ANSI_P where isCommand:
            ClipboardHistory.shared.togglePin(clips[index])
        case kVK_Delete where isCommand:
            ClipboardHistory.shared.remove(clips[index])
        default:
            return false
        }
        return true
    }

    private func handleWindowKey(_ event: NSEvent, key: Int) -> Bool {
        let windows = model.windows
        guard !windows.isEmpty else { return false }
        let index = min(model.highlight ?? 0, windows.count - 1)
        switch key {
        case kVK_RightArrow, kVK_Tab: model.highlight = (index + 1) % windows.count
        case kVK_LeftArrow: model.highlight = (index + windows.count - 1) % windows.count
        case kVK_DownArrow: model.highlight = min(index + NotchLayout.columns, windows.count - 1)
        case kVK_UpArrow: model.highlight = max(index - NotchLayout.columns, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter: show(windows[index])
        default:
            guard event.modifierFlags.intersection([.command, .control]).isEmpty,
                  let letter = Self.latinLetter(event), let window = windows.first(where: { $0.letter == letter })
            else { return false }
            show(window)
        }
        return true
    }

    /// The letter on the key, also with a Cyrillic layout or ⌥ held.
    private static func latinLetter(_ event: NSEvent) -> Character? {
        let typed = event.characters(byApplyingModifiers: []) ?? ""
        return Transliterator.toLatin(typed).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).first
    }

    private func handleSnippetKey(_ event: NSEvent, key: Int) -> Bool {
        let snippets = model.snippets
        if event.modifierFlags.contains(.command), let number = Self.number(for: key) {
            if number <= snippets.count { use(snippets[number - 1]) }
            return true
        }
        guard !snippets.isEmpty else { return false }
        let index = min(model.clipIndex, snippets.count - 1)
        switch key {
        case kVK_DownArrow: model.clipIndex = min(index + 1, snippets.count - 1)
        case kVK_UpArrow: model.clipIndex = max(index - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter: use(snippets[index])
        default: return false
        }
        return true
    }

    /// 1 to 9 by position on the keyboard, whatever the layout.
    static func number(for key: Int) -> Int? {
        let keys = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
            kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        return keys.firstIndex(of: key).map { $0 + 1 }
    }
}
