import AppKit
import Carbon.HIToolbox
import Testing
@testable import OpenShelf

/// The main shortcut's two halves, opened together and driven by key events
/// made here; nothing is sent to any app.
@Suite(.serialized) @MainActor
struct WheelAndNotchTests {
    private let wheel = WheelController(), notch = NotchController()
    private let file = URL(fileURLWithPath: "/tmp/a.png")

    private func key(_ text: String, _ code: Int) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code)
        )!
    }

    private func open(_ urls: [URL]) {
        notch.join(wheel)
        wheel.itemsProvider = { kind, _ in kind == .convert ? [.convert(.jpg), .convert(.pdf)] : [] }
        let covered = notch.presentBesideWheel(for: urls, shelfID: nil)
        #expect(covered.height <= NotchLayout.size.height)
        if urls.isEmpty { wheel.presentQuick(at: NSPoint(x: 300, y: 300)) } else { wheel.presentForKeyboard(urls: urls, at: NSPoint(x: 300, y: 300)) }
        #expect(notch.model.isPresented && notch.isBesideWheel && wheel.isInKeyboardMode)
    }

    @Test func escClosesBoth() {
        open([file])
        #expect(notch.model.page == .files)
        _ = wheel.handleKey(key("\u{1B}", kVK_Escape))
        #expect(!wheel.isInKeyboardMode)
        #expect(!notch.model.isPresented)
    }

    @Test func aWedgeClosesBothAndRunsOnce() {
        open([file])
        var ran: [WheelCommand] = []
        wheel.onDrop = { item, _, _, _ in ran.append(item.command) }
        notch.onCommand = { command, _, _, _ in ran.append(command) }
        _ = wheel.handleKey(key("\r", kVK_Return))
        #expect(ran == [.convert(.jpg)])
        #expect(!notch.model.isPresented)
    }

    @Test func aNumberPicksTheCardInTheNotch() throws {
        open([file])
        let card = try #require(notch.model.pageCards.first)
        var ran: [WheelCommand] = []
        notch.onCommand = { command, urls, modifiers, _ in
            #expect(urls == [file] && modifiers.isEmpty)
            ran.append(command)
        }
        #expect(wheel.handleKey(key("1", kVK_ANSI_1)))
        #expect(ran.map(NotchAction.command) == [card.action])
        #expect(!wheel.isInKeyboardMode)
        #expect(!notch.model.isPresented)
    }

    @Test func qualityIsAskedForWhenChosen() {
        open([file])
        notch.model.asksForOptions = true
        var asked: [Bool] = []
        notch.onCommand = { _, _, modifiers, _ in asked.append(modifiers.contains(.option)) }
        _ = wheel.handleKey(key("1", kVK_ANSI_1))
        #expect(asked == [true])
    }

    @Test func withNothingSelectedThereIsStillSomethingToChoose() {
        open([])
        #expect(notch.model.page == .capture || notch.model.page == .clipboard)
        #expect(wheel.model.items.map(\.command) == QuickAction.allCases.map(WheelCommand.quick))
        var ran: [WheelCommand] = []
        wheel.onDrop = { item, _, _, _ in ran.append(item.command) }
        _ = wheel.handleKey(key("", kVK_RightArrow))
        _ = wheel.handleKey(key("\r", kVK_Return))
        #expect(ran == [.quick(.windows)])
        #expect(!notch.model.isPresented)
    }

    @Test func aPartOpenedFromTheWheelStaysOpen() {
        open([])
        wheel.onDrop = { [notch] _, _, _, _ in notch.open(.monitor) }
        _ = wheel.handleKey(key("\r", kVK_Return))
        #expect(notch.model.isPresented && notch.model.page == .monitor && !notch.isBesideWheel)
        notch.close()
    }
}
