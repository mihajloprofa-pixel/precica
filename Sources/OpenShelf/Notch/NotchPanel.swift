import AppKit

/// The borderless panel under the notch. It takes the keyboard without
/// bringing the app forward, so the app in front stays the one to paste into.
final class NotchPanel: NSPanel {
    /// Gets every key before the text fields do; return true when it was used.
    var keyDownHandler: ((NSEvent) -> Bool)?

    init(size: CGSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }

    /// AppKit would push a panel at the top edge below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// The app has no Edit menu in front, so its shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command {
            let action: Selector? = switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": #selector(NSText.paste(_:))
            case "c": #selector(NSText.copy(_:))
            case "x": #selector(NSText.cut(_:))
            case "a": #selector(NSText.selectAll(_:))
            case "z": Selector(("undo:"))
            default: nil
            }
            if let action, firstResponder is NSText, NSApp.sendAction(action, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyDownHandler?(event) == true { return }
        super.sendEvent(event)
    }
}

/// Holds the panel's content and takes file drops, promised ones too.
final class NotchDropView: NSView {
    /// The pointer over the panel during a drag, from the top left; nil once it leaves.
    var onHover: ((CGPoint?) -> Void)?
    /// Whether a drop at this point does something.
    var accepts: ((CGPoint) -> Bool)?
    var onDrop: ((CGPoint, [URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL] + PromisedFiles.promiseTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func point(of info: any NSDraggingInfo) -> CGPoint {
        let point = convert(info.draggingLocation, from: nil)
        return CGPoint(x: point.x, y: bounds.height - point.y)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let location = point(of: sender)
        onHover?(location)
        return accepts?(location) == true ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onHover?(nil)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let location = point(of: sender)
        let urls = PromisedFiles.draggedFiles(on: sender.draggingPasteboard)
        guard !urls.isEmpty, accepts?(location) == true else { return false }
        if PromisedFiles.arePlaceholders(urls) {
            // The drop is the only time the other app writes these files.
            PromisedFiles.shared.receive(from: sender.draggingPasteboard)
        }
        onDrop?(location, urls)
        return true
    }
}
