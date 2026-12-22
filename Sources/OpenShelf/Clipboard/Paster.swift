import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Presses ⌘V in the app in front. Needs Accessibility; without it the copy
/// is ready and the person presses ⌘V.
@MainActor
enum Paster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows macOS's prompt that leads to Privacy & Security → Accessibility.
    static func askForAccess() {
        // The constant's own name isn't usable under strict concurrency.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func paste() {
        guard isAllowed else {
            ToastController.shared.show(
                Toast(systemImage: "doc.on.clipboard", title: "Kopirano, pritisni ⌘V", subtitle: "Dozvoli Accessibility za automatsko lepljenje"),
                for: .seconds(4)
            )
            askForAccess()
            return
        }
        Task {
            // Lets the panel give the keyboard back first.
            try? await Task.sleep(for: .milliseconds(120))
            let source = CGEventSource(stateID: .combinedSessionState)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
