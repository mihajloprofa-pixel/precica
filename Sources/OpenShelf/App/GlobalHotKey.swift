import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key plus modifiers for a global shortcut, e.g. ⌃⌥Space.
struct KeyCombo: Equatable, Codable, Sendable {
    /// Virtual key code (`kVK_…`).
    var keyCode: UInt32
    /// Raw `NSEvent.ModifierFlags`, limited to ⌃ ⌥ ⇧ ⌘.
    var modifierFlags: UInt
    /// How the key is shown, e.g. "Space" or "K".
    var keyName: String

    /// Opens the notch panel: ⇧⌘Space (⌘Space itself belongs to Spotlight).
    static let defaultNotch = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: [.shift, .command], keyName: "Space")
    /// Opens the clipboard history: ⇧⌘V, as in the earlier ClipHistory app.
    static let defaultClipboard = KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: [.shift, .command], keyName: "V")
    /// Takes a screenshot: ⇧⌘2, next to macOS's own ⇧⌘3 to 5.
    static let defaultCapture = KeyCombo(keyCode: UInt32(kVK_ANSI_2), modifiers: [.shift, .command], keyName: "2")
    /// Opens the saved texts. Clear of Rectangle's ⌃⌥ letters.
    static let defaultSnippets = KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: [.control, .option], keyName: "S")
    /// Shows the open windows: ⌥Tab, beside macOS's own ⌘Tab.
    static let defaultWindows = KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: .option, keyName: "⇥")
    static let defaultOpenWheel = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: [.control, .option], keyName: "Space")

    init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags, keyName: String) {
        self.keyCode = keyCode
        self.modifierFlags = modifiers.intersection(TriggerKey.relevantFlags).rawValue
        self.keyName = keyName
    }

    init(event: NSEvent) {
        self.init(
            keyCode: UInt32(event.keyCode),
            modifiers: event.modifierFlags,
            keyName: Self.name(forKeyCode: Int(event.keyCode)) ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        )
    }

    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifierFlags) }

    /// A global shortcut needs ⌃, ⌥ or ⌘, or it would swallow ordinary typing.
    var isValid: Bool {
        !modifiers.intersection([.control, .option, .command]).isEmpty
    }

    /// In the order macOS menus use: ⌃⌥⇧⌘ then the key.
    var displayString: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyName
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    /// The same shortcut for a SwiftUI menu item, when it can be expressed.
    var keyEquivalent: KeyEquivalent? {
        switch Int(keyCode) {
        case kVK_Space: return .space
        case kVK_Return: return .return
        case kVK_Tab: return .tab
        default:
            guard keyName.count == 1, let character = keyName.lowercased().first else { return nil }
            return KeyEquivalent(character)
        }
    }

    var eventModifiers: SwiftUI.EventModifiers {
        var result: SwiftUI.EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        return result
    }

    /// Names for keys whose character isn't printable or meaningful.
    static func name(forKeyCode keyCode: Int) -> String? {
        switch keyCode {
        case kVK_Space: "Space"
        case kVK_Return: "↩"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_Escape: "⎋"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        case kVK_F1: "F1"
        case kVK_F2: "F2"
        case kVK_F3: "F3"
        case kVK_F4: "F4"
        case kVK_F5: "F5"
        case kVK_F6: "F6"
        case kVK_F7: "F7"
        case kVK_F8: "F8"
        case kVK_F9: "F9"
        case kVK_F10: "F10"
        case kVK_F11: "F11"
        case kVK_F12: "F12"
        default: nil
        }
    }
}

/// System-wide shortcuts (one instance each), registered with Carbon's hot-key API, which needs
/// no Accessibility or Input Monitoring permission.
@MainActor
final class GlobalHotKey {
    /// The wheel's shortcut.
    static let shared = GlobalHotKey(number: 1)
    static let notch = GlobalHotKey(number: 2)
    static let clipboard = GlobalHotKey(number: 3)
    static let capture = GlobalHotKey(number: 4)
    static let snippets = GlobalHotKey(number: 5)
    static let windows = GlobalHotKey(number: 6)

    private let number: UInt32

    private init(number: UInt32) {
        self.number = number
    }

    private static func instance(_ number: UInt32) -> GlobalHotKey? {
        switch number {
        case 1: shared
        case 2: notch
        case 3: clipboard
        case 4: capture
        case 5: snippets
        case 6: windows
        default: nil
        }
    }

    var onPress: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    /// One Carbon handler serves every instance; the event says whose it is.
    private static var handlerRef: EventHandlerRef?
    private static let signature: OSType = 0x4F53_484B  // "OSHK"

    /// Replaces the registered shortcut; nil turns it off. Returns false when
    /// macOS refuses the combination (usually because another app owns it).
    @discardableResult
    func register(_ combo: KeyCombo?) -> Bool {
        unregister()
        guard let combo, combo.isValid else { return combo == nil }
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: Self.signature, id: number)
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            hotKeyRef = nil
            return false
        }
        return true
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() {
        guard Self.handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressed
            )
            guard status == noErr else { return status }
            let number = pressed.id
            // Carbon delivers hot-key events on the main thread.
            MainActor.assumeIsolated {
                GlobalHotKey.instance(number)?.onPress?()
            }
            return noErr
        }, 1, &spec, nil, &Self.handlerRef)
    }
}
