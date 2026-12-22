import AppKit
import Carbon.HIToolbox

/// Runs the notch panel: opens it for the selection, a drag, the clipboard
/// history or a finished job, and carries out what's chosen.
@MainActor
final class NotchController {
    let model = NotchModel()

    /// Runs what the wheel can run too.
    var onCommand: ((WheelCommand, [URL], NSEvent.ModifierFlags, Shelf.ID?) -> Void)?
    /// The files selected on a shelf or in Finder, and the shelf they're on.
    var selection: (() -> (urls: [URL], shelfID: Shelf.ID?))?
    var onNewShelf: (() -> Void)?

    private lazy var panel = makePanel()
    private var hideTask: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var captureImagesTask: Task<Void, Never>?
    private var isOpenForDrag = false
    private var isHoveringResult = false
    var lastActions = LastActions.shared
    /// The shelf `model.urls` came from, if any.
    private var sourceShelfID: Shelf.ID?
    /// Open beside the wheel, which has the keyboard; the two close together.
    private(set) var isBesideWheel = false
    /// Closes the wheel once something is chosen here instead.
    var onTakeOver: (() -> Void)?

    // MARK: Opening

    /// The shortcut: opens the part that fits the selection, or closes the panel.
    func toggle() {
        if model.isPresented, panel.isKeyWindow {
            close()
        } else {
            // Asked before the panel takes the keyboard.
            let selected = selection?()
            showBest(for: selected?.urls ?? [], shelfID: selected?.shelfID)
            present(takingKeyboard: true)
        }
    }

    /// The wheel and the panel open together: a choice in one, or Esc, closes
    /// both, and number keys pressed over the wheel pick cards here.
    func join(_ wheel: WheelController) {
        onTakeOver = { [weak wheel] in wheel?.dismiss(after: .zero) }
        wheel.onKeyboardClosed = { [weak self] in self?.wheelDidClose() }
        wheel.onNumber = { [weak self] number in self?.chooseBesideWheel(number) ?? false }
    }

    /// Opens beside the wheel, without the keyboard. Returns how much of the
    /// screen it covers, so the wheel can stay clear of it.
    func presentBesideWheel(for urls: [URL], shelfID: Shelf.ID?) -> NSRect {
        showBest(for: urls, shelfID: shelfID)
        present(takingKeyboard: false, instantly: true)
        isBesideWheel = true
        let frame = panel.frame
        return NSRect(x: frame.minX, y: frame.maxY - model.bottom, width: frame.width, height: model.bottom)
    }

    /// The wheel is gone: so is the panel, unless it was clicked and is in use.
    func wheelDidClose() {
        guard isBesideWheel, !panel.isKeyWindow else { return }
        close()
    }

    /// A number key pressed while the wheel has the keyboard. Returns whether
    /// there was a card for it.
    func chooseBesideWheel(_ number: Int) -> Bool {
        guard isBesideWheel, let card = model.pageCards[safe: number - 1] else { return false }
        takeOver()
        choose(card)
        return true
    }

    /// Goes on without the wheel.
    private func takeOver() {
        guard isBesideWheel else { return }
        isBesideWheel = false
        onTakeOver?()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Files if there are some, with the last action chosen; else the part used
    /// last, or at first the copied text or screenshots.
    private func showBest(for urls: [URL], shelfID: Shelf.ID?) {
        showFiles(urls, shelfID: shelfID)
        guard urls.isEmpty else {
            model.highlight = lastActions.index(in: model.pageCards.map(\.action), for: urls)
            return
        }
        switch lastActions.quick {
        case .capture, .captureText: showCapture()
        case .windows: showWindows()
        case .clipboard, .qr: showClipboard()
        case .snippets: showSnippets()
        case .monitor: showMonitor()
        case nil: if hasFreshText { showClipboard() } else { showCapture() }
        }
    }

    /// A click on a tab.
    func choose(_ tab: NotchTab) {
        // The other parts are remembered once something in them is used.
        if tab == .monitor { lastActions.note(QuickAction.monitor) }
        show(tab)
    }

    func show(_ tab: NotchTab) {
        model.highlight = nil
        switch tab {
        case .files: model.page = .files
        case .capture: showCapture()
        case .windows: showWindows()
        case .clipboard: showClipboard()
        case .snippets: showSnippets()
        case .monitor: showMonitor()
        }
    }

    /// Opens at `tab` with the keyboard, for the quick wheel.
    func open(_ tab: NotchTab) {
        present(takingKeyboard: true)
        show(tab)
    }

    func openQR() {
        present(takingKeyboard: true)
        showQR()
    }

    private func showCapture() {
        model.canRepeatCapture = ScreenCapturer.shared.lastArea != nil
        model.recentCaptures = ScreenCapturer.recent(in: ScreenCapturer.folder, limit: NotchLayout.columns)
        model.page = .capture
        let last = lastActions.capture
        model.highlight = model.pageCards.firstIndex { card in last.map { card.action == .capture($0) } ?? false }
        captureImagesTask?.cancel()
        captureImagesTask = Task { [weak self, files = model.recentCaptures] in
            for file in files {
                let image = await ScreenCapturer.thumbnail(of: file, side: 2 * NotchLayout.cardWidth)
                guard let self, !Task.isCancelled, self.model.isPresented else { return }
                self.model.captureImages[file] = image
            }
        }
    }

    func openCaptures() {
        close()
        NSWorkspace.shared.open(ScreenCapturer.folder)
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
        lastActions.note(QuickAction.windows)
        close()
        WindowSwitcher.show(window)
    }

    func moveHighlightedWindow(to place: WindowPlace) {
        lastActions.note(QuickAction.windows)
        guard let index = model.highlight, model.windows.indices.contains(index) else { return }
        let window = model.windows[index]
        close()
        if WindowSwitcher.move(window, to: place) {
            WindowSwitcher.show(window)
        } else {
            windowNotMoved()
        }
    }

    /// The highlighted window and the one in front, each on its half.
    func pairHighlightedWindow() {
        lastActions.note(QuickAction.windows)
        guard let index = model.highlight, model.windows.indices.contains(index), let partner = model.windows.partner(of: index) else { return }
        let window = model.windows[index]
        close()
        // The one in front stays on the left.
        let (left, right) = index == 0 ? (window, partner) : (partner, window)
        let isLeftMoved = WindowSwitcher.move(left, to: .left), isRightMoved = WindowSwitcher.move(right, to: .right)
        if isLeftMoved, isRightMoved {
            WindowSwitcher.show(partner)
            WindowSwitcher.show(window)
        } else {
            windowNotMoved()
        }
    }

    private func windowNotMoved() {
        ToastController.shared.show(Toast(systemImage: "macwindow", title: "Prozor nije pomeren", subtitle: Paster.isAllowed ? nil : "Dozvoli Accessibility"), for: .seconds(3))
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

    private func showFiles(_ urls: [URL], shelfID: Shelf.ID? = nil) {
        let tools = ExternalTools.current
        let formats = urls.isEmpty ? [] : ConversionCatalog.formats(for: urls, tools: tools)
        var helper = MissingToolAdvice.blockingTool(for: urls, formats: formats, tools: tools)
        if helper == nil, tools.libreOffice == nil, !urls.isEmpty, urls.allSatisfy({ IWorkFormat(url: $0) != nil }) {
            helper = .libreOffice
        }
        model.urls = urls
        sourceShelfID = shelfID
        model.fileSections = NotchCatalog.sections(
            kinds: urls.map { FileKind(url: $0) },
            formats: WheelOrdering.formats(formats, for: urls),
            tools: WheelOrdering.tools(FileTool.available(for: urls, tools: tools), for: urls),
            helper: helper
        )
        model.asksForOptions = false
        model.highlight = nil
        model.page = .files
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
        showFiles(urls)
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
        cardIndex(at: point).map { model.pageCards[$0] }
    }

    private func cardIndex(at point: CGPoint) -> Int? {
        guard model.page == .files, !model.urls.isEmpty else { return nil }
        return NotchLayout.frames(model.sections, top: model.contentTop).firstIndex { $0.contains(point) }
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
        case .papers:
            model.highlight = nil
            model.page = .papers
        case .qr:
            showQR()
        case .command(let command):
            let modifiers: NSEvent.ModifierFlags = model.asksForOptions ? .option : []
            let shelfID = sourceShelfID
            close()
            onCommand?(command, urls, modifiers, shelfID)
        case .paper(let paper):
            lastActions.note(.papers, for: urls)
            close()
            withRealFiles(urls) { files in
                ConversionRunner.shared.run(title: "Format strane \(paper.rawValue)", jobs: files.map { [$0] }) { sources, progress in
                    [try await PDFPageSize.resize(sources[0], to: paper, progress: progress)]
                }
            }
        case .airDrop:
            lastActions.note(.airDrop, for: urls)
            close()
            withRealFiles(urls) { AirDrop.send($0) }
        case .plainText:
            close()
            pasteCopiedText(TextCleaner.clean)
        case .transliterate:
            close()
            pasteCopiedText(Transliterator.switched)
        case .capture(let mode):
            capture(mode)
        case .saveSnippet:
            edit(Snippet(title: "", text: NSPasteboard.general.string(forType: .string) ?? ""), isNew: true)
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

    func capture(_ mode: CaptureMode = .area) {
        lastActions.note(mode)
        close()
        Task {
            // So the panel isn't in the picture.
            try? await Task.sleep(for: .milliseconds(250))
            ScreenCapturer.shared.capture(mode)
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
        onCommand?(.tool(tool), result.saved, [], nil)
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
        lastActions.note(QuickAction.snippets)
        ClipboardHistory.shared.putDerivedText(snippet.text)
        close()
        Paster.paste()
    }

    func use(_ clip: ClipItem, pasting: Bool = true) {
        lastActions.note(QuickAction.clipboard)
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
        lastActions.note(QuickAction.qr)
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
        lastActions.note(QuickAction.qr)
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

    /// A recent screenshot, with everything a new one offers.
    func openRecentCapture(_ file: URL) {
        captured(file)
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

    private func present(takingKeyboard: Bool, instantly: Bool? = nil, on screen: NSScreen? = nil) {
        hideTask?.cancel()
        isBesideWheel = false
        model.opensInstantly = instantly ?? takingKeyboard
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
        captureImagesTask?.cancel()
        model.captureImages = [:]
        isBesideWheel = false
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
            try? await Task.sleep(for: .milliseconds(140))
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
            self.model.highlight = point.flatMap { self.cardIndex(at: $0) }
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
            MainActor.assumeIsolated {
                // The wheel taking the keyboard isn't a click elsewhere.
                guard let self, !self.isBesideWheel else { return }
                self.close()
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isBesideWheel = false }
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
        // Tab goes to the next part; in the text editor it moves between fields.
        if key == kVK_Tab, model.page != .snippetEditor, model.page != .result {
            show((model.page.tab ?? .files).next(backwards: event.modifierFlags.contains(.shift)))
            return true
        }
        switch model.page {
        case .clipboard: return handleClipboardKey(event, key: key)
        case .files, .papers, .capture: return handleCardKey(event, key: key)
        case .snippets: return handleSnippetKey(event, key: key)
        case .windows: return handleWindowKey(event, key: key)
        case .qr, .result, .snippetEditor, .monitor: return false
        }
    }

    /// Esc leaves a page behind a card first, then the panel.
    func goBack() {
        switch model.page {
        case .papers:
            show(.files)
        case .qr:
            show(.clipboard)
        case .snippetEditor:
            showSnippets()
        case .files, .capture, .clipboard, .result, .snippets, .windows, .monitor:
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
        let direction: NotchLayout.Direction
        switch key {
        case kVK_RightArrow: direction = .right
        case kVK_LeftArrow: direction = .left
        case kVK_DownArrow: direction = .down
        case kVK_UpArrow: direction = .up
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let index = model.highlight, cards.indices.contains(index) { choose(cards[index]) }
            return true
        default: return false
        }
        model.highlight = model.highlight.map {
            NotchLayout.step(from: $0, direction, in: NotchLayout.frames(model.sections, top: 0))
        } ?? 0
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
        if event.modifierFlags.contains(.command) {
            switch key {
            case kVK_LeftArrow: moveHighlightedWindow(to: .left)
            case kVK_RightArrow: moveHighlightedWindow(to: .right)
            case kVK_UpArrow: moveHighlightedWindow(to: .full)
            case kVK_DownArrow: pairHighlightedWindow()
            default: return false
            }
            return true
        }
        switch key {
        case kVK_RightArrow: model.highlight = (index + 1) % windows.count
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
