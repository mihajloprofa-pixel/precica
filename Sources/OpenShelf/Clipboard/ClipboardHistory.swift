import AppKit
import Observation

/// Remembers what's copied. The pasteboard has no change notification, so its
/// change count is looked at a few times a second, which costs next to nothing;
/// contents are only read when it moves.
@MainActor
@Observable
final class ClipboardHistory {
    static let shared = ClipboardHistory()

    private(set) var items: [ClipItem] = []
    /// Browser copies are being skipped because Accessibility isn't allowed.
    private(set) var needsAccess = false
    /// The keychain couldn't be used, so the history is lost on quit.
    private(set) var isMemoryOnly = false

    @ObservationIgnored private var vault: ClipboardVault?
    /// Images of a memory-only history.
    @ObservationIgnored private var imagesInMemory: [String: Data] = [:]
    @ObservationIgnored private let thumbnails = NSCache<NSString, NSImage>()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var changeCount = 0
    @ObservationIgnored private var lastPurge = Date.distantPast
    /// The app in front at the last look. A copy made just before switching
    /// apps may be its, so both have to be allowed.
    @ObservationIgnored private var lastApp: NSRunningApplication?
    /// When something was last copied by hand, remembered or not.
    @ObservationIgnored private(set) var lastCopyDate: Date?

    private init() {
        thumbnails.countLimit = 60
    }

    func start() {
        guard timer == nil else { return }
        if let key = VaultKey.current {
            let vault = ClipboardVault(folder: ClipboardVault.defaultFolder, key: key)
            self.vault = vault
            items = vault.loadItems()
        } else {
            isMemoryOnly = true
        }
        purge()
        // What's on the pasteboard at launch was copied before the app watched
        // it, and can't be checked against the blocked apps.
        changeCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Watching

    private func check() {
        if Date.now.timeIntervalSince(lastPurge) > 60 { purge() }
        let app = NSWorkspace.shared.frontmostApplication
        let previousApp = lastApp
        lastApp = app
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != changeCount else { return }
        changeCount = pasteboard.changeCount
        lastCopyDate = .now
        guard Preferences.shared.keepsClipboard else { return }

        let types = (pasteboard.types ?? []).map(\.rawValue)
        let address = pasteboard.string(forType: ClipboardGuard.sourceURLType)
        var apps = [app]
        if let previousApp, previousApp != app { apps.append(previousApp) }
        let verdict = ClipboardGuard.strictest(apps.map { app in
            ClipboardGuard.verdict(
                types: types,
                source: ClipboardGuard.Source(
                    bundleID: app?.bundleIdentifier,
                    windowTitle: app.flatMap { ClipboardGuard.windowTitle(ofApp: $0.processIdentifier) },
                    pageAddress: address
                ),
                words: ClipboardGuard.words(in: Preferences.shared.blockedWords),
                apps: Preferences.shared.blockedApps
            )
        })
        needsAccess = verdict == .needsAccess
        guard verdict == .allowed, let content = read(pasteboard) else { return }
        items = ClipRules.adding(ClipItem(content: content, date: .now, appName: app?.localizedName), to: items)
        purge()
    }

    private func read(_ pasteboard: NSPasteboard) -> ClipItem.Content? {
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL], !urls.isEmpty {
            return .files(urls.map(\.path))
        }
        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text.utf8.count <= ClipRules.maxTextBytes ? .text(text) : nil
        }
        guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
              let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]),
              png.count <= ClipRules.maxImageBytes
        else { return nil }
        let name = UUID().uuidString
        if let vault {
            guard (try? vault.saveImage(png, name: name)) != nil else { return nil }
        } else {
            imagesInMemory[name] = png
        }
        return .image(file: name, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
    }

    // MARK: Using

    /// Puts an item back on the pasteboard and moves it to the top.
    /// Returns false when it's no longer there (a moved file, a lost image).
    func copy(_ item: ClipItem) -> Bool {
        let pasteboard = NSPasteboard.general
        switch item.content {
        case .text(let text):
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        case .image(let file, _, _):
            guard let data = imageData(file) else { return false }
            pasteboard.clearContents()
            pasteboard.setData(data, forType: .png)
        case .files(let paths):
            let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
            guard !existing.isEmpty else { return false }
            pasteboard.clearContents()
            pasteboard.writeObjects(existing.map { NSURL(fileURLWithPath: $0) })
        }
        // Our own change: not a new copy.
        changeCount = pasteboard.changeCount
        var moved = item
        moved.date = .now
        items = ClipRules.adding(moved, to: items)
        save()
        return true
    }

    /// Puts text made from the current copy on the pasteboard without
    /// remembering it: the copy it came from may be from a blocked page.
    func putDerivedText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        changeCount = pasteboard.changeCount
    }

    func togglePin(_ item: ClipItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        purge()
    }

    func remove(_ item: ClipItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Clears the history but keeps pinned items.
    func removeUnpinned() {
        items.removeAll { !$0.isPinned }
        save()
    }

    /// Clears the history, pinned items included.
    func removeAll() {
        items = []
        save()
    }

    func thumbnail(for item: ClipItem) -> NSImage? {
        guard case .image(let file, _, _) = item.content else { return nil }
        if let cached = thumbnails.object(forKey: file as NSString) { return cached }
        guard let data = imageData(file), let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(88 / image.size.width, 88 / image.size.height, 1)
        let size = NSSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let small = NSImage(size: size)
        small.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        small.unlockFocus()
        thumbnails.setObject(small, forKey: file as NSString)
        return small
    }

    private func imageData(_ file: String) -> Data? {
        vault?.loadImage(file) ?? imagesInMemory[file]
    }

    // MARK: Keeping

    private func purge() {
        lastPurge = .now
        items = ClipRules.kept(items, hours: Preferences.shared.clipboardHours, now: .now)
        save()
    }

    private func save() {
        let used = Set(items.compactMap { item -> String? in
            guard case .image(let file, _, _) = item.content else { return nil }
            return file
        })
        imagesInMemory = imagesInMemory.filter { used.contains($0.key) }
        guard let vault else { return }
        do {
            try vault.saveItems(items)
            // Only once the index no longer names them.
            vault.removeImages(except: used)
        } catch {
            NSLog("Precica: istorija nije sačuvana: \(error.localizedDescription)")
        }
    }
}
