import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let shelves = ShelfManager()
    private let wheel = WheelController()
    let notch = NotchController()
    private let dragMonitor = DragMonitor(preferences: .shared)
    private var hasShownMoreFormatsHint = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keeps the app out of the Dock when launched without the bundle's LSUIElement (e.g. `swift run`).
        NSApp.setActivationPolicy(.accessory)

        wheel.onDrop = { [weak self] item, urls, modifiers, sourceShelfID in
            self?.perform(item.command, on: urls, modifiers: modifiers, sourceShelfID: sourceShelfID)
        }
        ConversionRunner.shared.onSaved = { [weak self] urls, sourceShelfID in
            self?.shelves.addConversionResults(urls, sourceShelfID: sourceShelfID)
        }
        ConversionRunner.shared.onJobSaved = { urls in
            WatchedFolders.shared.noteOutputs(urls)
        }
        EditorWindowController.onSaved = { [weak self] urls, sourceShelfID in
            WatchedFolders.shared.noteOutputs(urls)
            self?.shelves.addConversionResults(urls, sourceShelfID: sourceShelfID)
        }
        WatchedFolders.shared.onArrival = { [weak self] urls, folder in
            guard let self else { return }
            let shelf = self.shelves.addArrivals(urls, fromWatchedFolder: folder.id)
            folder.action.run(on: urls, sourceShelfID: shelf.id)
        }
        IntentShelves.manager = shelves
        StorageModel.shared.beforeQuitting = { [weak self] in
            self?.shelves.stopSaving()
        }
        wheel.itemsProvider = { [weak self] kind, urls in
            self?.items(for: kind, urls: urls) ?? []
        }
        GlobalHotKey.shared.onPress = { [weak self] in
            self?.openWheelForSelection()
        }
        GlobalHotKey.shared.register(Preferences.shared.openWheelShortcut)
        startNotch()
        dragMonitor.onTrigger = { [weak self] kind, location, urls in
            self?.showWheel(kind, at: location, for: urls)
        }
        dragMonitor.onDragEnded = { [weak self] in
            self?.wheel.dragDidEnd()
            PromisedFiles.shared.dragDidEnd()
        }
        dragMonitor.onStep = { [weak self] direction in
            self?.wheel.step(direction)
        }
        dragMonitor.onArrowsBlocked = { [weak self] in
            self?.wheel.showHint("Pusti ⌃ ili ⌘, pa koristi strelice")
        }
        dragMonitor.onConfirm = { [weak self] urls in
            self?.wheel.confirmHighlighted(with: urls) ?? false
        }
        wheel.prepare()
        // Detecting tools also starts learning ffmpeg's encoders in the
        // background, so the first wheel knows whether to offer WebP.
        _ = ExternalTools.current
        dragMonitor.start()
        if Preferences.shared.restoresShelves {
            shelves.restoreSavedShelves()
        }
        PromisedFiles.shared.start(shelved: shelves.openShelves.flatMap { $0.items.map(\.url) })
        WatchedFolders.shared.start()
        TourWindowController.tidyUpPracticeFiles()
        FirstLaunch.run()
    }

    /// Connects the notch panel to the shortcuts, drags and finished jobs.
    private func startNotch() {
        notch.onCommand = { [weak self] command, urls, modifiers, shelfID in
            self?.perform(command, on: urls, modifiers: modifiers, sourceShelfID: shelfID)
        }
        notch.selection = { [weak self] in
            self?.selectedFiles() ?? ([], nil)
        }
        notch.join(wheel)
        wheel.startingCommand = { urls, commands in
            guard !urls.isEmpty else { return LastActions.shared.quick.map(WheelCommand.quick) }
            return LastActions.shared.index(in: commands.map(NotchAction.command), for: urls).map { commands[$0] }
        }
        notch.onNewShelf = { [weak self] in
            self?.shelves.newShelf()
        }
        GlobalHotKey.notch.onPress = { [weak self] in
            self?.notch.toggle()
        }
        GlobalHotKey.clipboard.onPress = { [weak self] in
            self?.notch.toggleClipboard()
        }
        GlobalHotKey.capture.onPress = { [weak self] in
            self?.notch.capture()
        }
        GlobalHotKey.snippets.onPress = { [weak self] in
            self?.notch.toggleSnippets()
        }
        GlobalHotKey.windows.onPress = { [weak self] in
            self?.notch.toggleWindows()
        }
        ScreenCapturer.shared.onCaptured = { [weak self] file in
            self?.notch.captured(file)
        }
        let isNotchFree = GlobalHotKey.notch.register(Preferences.shared.notchShortcut)
        let isClipboardFree = GlobalHotKey.clipboard.register(Preferences.shared.clipboardShortcut)
        let isCaptureFree = GlobalHotKey.capture.register(Preferences.shared.captureShortcut)
        let areSnippetsFree = GlobalHotKey.snippets.register(Preferences.shared.snippetsShortcut)
        let areWindowsFree = GlobalHotKey.windows.register(Preferences.shared.windowsShortcut)
        if ![isNotchFree, isClipboardFree, isCaptureFree, areSnippetsFree, areWindowsFree].allSatisfy(\.self) {
            ToastController.shared.show(
                Toast(systemImage: "keyboard", title: "Prečica je zauzeta", subtitle: "Promeni je u Podešavanjima, kartica Notch"),
                for: .seconds(5)
            )
        }
        dragMonitor.onFileDrag = { [weak self] location, urls in
            self?.notch.fileDragMoved(to: location, urls: urls)
        }
        dragMonitor.onFileDragReleased = { [weak self] in
            self?.notch.fileDragReleased()
        }
        ConversionRunner.shared.onFinished = { [weak self] saved, sources, shelf, replacesOriginals in
            ScreenCapturer.shared.noteOutputs(saved, from: sources)
            // Jobs started on a shelf put their results there instead.
            guard shelf == nil else { return }
            self?.notch.jobFinished(saved: saved, sources: sources, replacesOriginals: replacesOriginals)
        }
        EditorWindowController.onFinished = { [weak self] saved, sources, shelf in
            ScreenCapturer.shared.noteOutputs(saved, from: sources)
            guard shelf == nil else { return }
            self?.notch.jobFinished(saved: saved, sources: sources, replacesOriginals: false)
        }
        ClipboardHistory.shared.start()
        SnippetStore.shared.start()
        ScreenCapturer.shared.start()
    }

    /// The files selected on the shelf in front, else in Finder when it's in
    /// front; none otherwise.
    private func selectedFiles() -> (urls: [URL], shelfID: Shelf.ID?) {
        let keySelection = shelves.keyShelfSelection
        let source = WheelSelectionSource.choose(
            keyShelfSelection: keySelection,
            recentShelfSelection: shelves.recentShelfSelection,
            isOpenShelfFrontmost: NSApp.isActive
        )
        if case .shelf(let urls) = source {
            return (urls, ((keySelection == urls) ? shelves.keyShelf : shelves.recentShelf)?.id)
        }
        let outcome = FinderSelection.resolve(frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
            try FinderSelection.fetchFromFinder()
        }
        if case .files(let urls) = outcome { return (urls, nil) }
        if let toast = FinderSelection.toast(for: outcome) {
            ToastController.shared.show(toast, for: .seconds(5))
        }
        return ([], nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        shelves.saveNow()
    }

    /// Opening OpenShelf again (from Finder, Spotlight or Launchpad) shows
    /// Settings, so it can be reached when the menu bar icon is out of sight:
    /// behind the notch or in the menu bar's overflow.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    /// The main shortcut: the notch panel and a wheel together, for what's
    /// selected or, with nothing selected, for the screen and the clipboard.
    /// Again closes both.
    func openWheelForSelection() {
        guard !wheel.isInKeyboardMode else {
            wheel.dismiss(after: .zero)
            return
        }
        let pointer = NSEvent.mouseLocation
        let (urls, shelfID) = selectedFiles()
        let covered = notch.presentBesideWheel(for: urls, shelfID: shelfID)
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let location = screen.map { WheelPlacement.centre(near: pointer, clearOf: covered, on: $0.visibleFrame) } ?? pointer
        guard !urls.isEmpty else {
            wheel.presentQuick(at: location)
            return
        }
        wheel.presentForKeyboard(urls: urls, at: location, sourceShelfID: shelfID)
        TourProgress.shared.record(.keyboardWheelOpened(urls))
    }

    private func perform(_ action: QuickAction) {
        switch action {
        case .capture: notch.capture()
        case .captureText: notch.capture(.text)
        case .windows: notch.open(.windows)
        case .clipboard: notch.open(.clipboard)
        case .snippets: notch.open(.snippets)
        case .monitor: notch.open(.monitor)
        case .qr: notch.openQR()
        }
    }

    private func showWheel(_ kind: WheelKind, at location: NSPoint, for urls: [URL]) {
        // A drag always gets a fresh wheel under the pointer.
        wheel.endKeyboardMode(hidingWheel: true)
        let tools = ExternalTools.current
        let items = items(for: kind, urls: urls, tools: tools)
        if kind == .convert,
           let tool = MissingToolAdvice.blockingTool(for: urls, formats: ConversionCatalog.formats(in: items), tools: tools) {
            // A lone ZIP wedge would suggest that's all OpenShelf can do with an
            // MKV or a PowerPoint deck; say what's missing instead.
            wheel.dismiss(after: .zero)
            ToastController.shared.show(MissingToolAdvice.toast(for: urls, needing: tool, tools: tools), near: location, for: .seconds(4))
            return
        }
        guard !items.isEmpty else {
            wheel.dismiss(after: .zero)
            if kind == .tools, FileTool.needsConversionForTools(urls) {
                // MKV, WebM, AVI and friends convert fine but can't be edited directly.
                let convertKeys = TriggerKey.describe(Preferences.shared.trigger(for: .convert))
                ToastController.shared.show(
                    FileTool.convertFirstToast(for: urls, convertKeys: convertKeys, tools: tools),
                    near: location,
                    for: .seconds(3)
                )
                return
            }
            let title = kind == .convert ? "No conversions for this file" : "No tools for this file yet"
            ToastController.shared.show(Toast(systemImage: "nosign", title: title), near: location)
            return
        }
        wheel.present(items, at: location)
        TourProgress.shared.record(.wheelOpened(kind, urls))
        if kind == .convert, !hasShownMoreFormatsHint,
           let hint = MissingToolAdvice.moreFormatsHint(for: urls, tools: tools) {
            // Once per launch: OpenShelf stays open for days, so this is an
            // occasional pointer to Settings, not something seen on every drag.
            hasShownMoreFormatsHint = true
            wheel.showHint(hint)
        }
    }

    private func items(for kind: WheelKind, urls: [URL], tools: ExternalTools = .current) -> [WheelItem] {
        switch kind {
        case .convert:
            // Without the formats hidden in Settings → Wheels.
            WheelOrdering.formats(
                Preferences.shared.hiddenWheelFormats.filter(ConversionCatalog.formats(for: urls, tools: tools), for: urls),
                for: urls
            ).map(WheelItem.convert)
        case .tools:
            WheelOrdering.tools(FileTool.available(for: urls), for: urls).map(WheelItem.tool)
        case .actions:
            FileAction.wheelActions(hasShelves: shelves.hasShelves).map(WheelItem.action)
        }
    }

    /// Runs a wedge. With ⌥ held, a format with output settings opens them
    /// for this conversion first (see `ConvertOptionsView`).
    /// - Parameter sourceShelfID: The shelf `urls` were dragged or selected
    ///   from, if any; a conversion or tool's results are added back to it.
    private func perform(_ command: WheelCommand, on urls: [URL], modifiers: NSEvent.ModifierFlags, sourceShelfID: Shelf.ID?) {
        guard PromisedFiles.arePlaceholders(urls) else {
            run(command, on: urls, modifiers: modifiers, sourceShelfID: sourceShelfID)
            return
        }
        // Files promised by Photos, Mail or Safari: wait for them to arrive.
        PromisedFiles.shared.deliver(urls, near: NSEvent.mouseLocation) { [weak self] received in
            var received = received
            if case .action = command {
                // A shelf, the clipboard or AirDrop needs them after the
                // received files are cleaned away.
                received = PromisedFiles.shared.keep(received)
            }
            self?.run(command, on: received, modifiers: modifiers, sourceShelfID: sourceShelfID)
        }
    }

    private func run(_ command: WheelCommand, on urls: [URL], modifiers: NSEvent.ModifierFlags, sourceShelfID: Shelf.ID?) {
        if case .quick(let action) = command {
            LastActions.shared.note(action)
        } else {
            LastActions.shared.note(.command(command), for: urls)
        }
        TourProgress.shared.record(.ran(command, urls, option: modifiers.contains(.option)))
        switch command {
        case .action(let action):
            perform(action, on: urls)
        case .convert(let format):
            if modifiers.contains(.option), ConvertOptionsView.present(urls, to: format, sourceShelfID: sourceShelfID) { return }
            ConversionRunner.shared.convert(urls, to: format, sourceShelfID: sourceShelfID)
        case .tool(let tool):
            ToolLauncher.open(tool, with: urls, sourceShelfID: sourceShelfID)
        case .quick(let action):
            perform(action)
        }
    }

    private func perform(_ action: FileAction, on urls: [URL]) {
        let toasts = ToastController.shared
        let count = urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "\(urls.count) files"
        switch action {
        case .newShelf:
            shelves.newShelf(with: urls)
        case .addToShelf:
            shelves.addToRecentShelf(urls)
            toasts.show(Toast(systemImage: "tray.full", title: "Added to shelf", subtitle: count))
        case .share:
            SharePicker.shared.show(urls)
        case .copy:
            FileActions.copyFiles(urls)
            toasts.show(Toast(systemImage: "doc.on.doc", title: "Copied \(count)", subtitle: "Paste in Finder to make a copy"))
        case .move:
            guard let result = FileActions.moveWithPrompt(urls), result.movedCount > 0 else { return }
            shelves.relocate(result.moves)
            let moved = result.movedCount == 1 ? "1 file" : "\(result.movedCount) files"
            toasts.show(Toast(systemImage: "folder", title: "Moved \(moved)", subtitle: "to \(result.destination.lastPathComponent)"))
        case .copyPath:
            FileActions.copyPaths(urls)
            toasts.show(Toast(systemImage: "link", title: urls.count == 1 ? "Copied path" : "Copied \(urls.count) paths", subtitle: urls.count == 1 ? urls[0].path : nil))
        case .terminal:
            FileActions.openInTerminal(urls)
        }
    }
}
