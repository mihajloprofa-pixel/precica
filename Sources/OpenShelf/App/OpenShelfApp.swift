import SwiftUI

@main
struct OpenShelfApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Bindable private var preferences = Preferences.shared

    var body: some Scene {
        MenuBarExtra(isInserted: $preferences.showsMenuBarIcon) {
            Button("Otvori notch") { appDelegate.notch.toggle() }
            Button("Kopirano") { appDelegate.notch.toggleClipboard() }
            Button("Gotovi tekstovi") { appDelegate.notch.toggleSnippets() }
            Button("Prozori") { appDelegate.notch.toggleWindows() }
            Button("Snimak ekrana") { appDelegate.notch.capture() }
            Toggle("Pamti kopirano", isOn: $preferences.keepsClipboard)
            Button("Obriši kopirano, osim zakačenog") { ClipboardHistory.shared.removeUnpinned() }
            Divider()
            Button("Nova polica") { appDelegate.shelves.newShelf() }
                .keyboardShortcut("n")
            Button(appDelegate.shelves.areHidden ? "Prikaži police" : "Sakrij police") { appDelegate.shelves.toggleHidden() }
                .disabled(!appDelegate.shelves.hasShelves)
            Button("Zatvori sve police") { appDelegate.shelves.closeAll() }
                .disabled(!appDelegate.shelves.hasShelves)
            if appDelegate.shelves.hasShelves {
                Section("Otvorene police") {
                    ForEach(appDelegate.shelves.openShelves) { shelf in
                        Button(shelf.summary) { appDelegate.shelves.show(shelf) }
                    }
                }
            }
            Divider()
            openWheelButton
            Button("Podešavanja…") { SettingsWindowController.shared.show() }
                .keyboardShortcut(",")
            Button("O aplikaciji") { AboutPanel.show() }
            Divider()
            Button("Zatvori Prečicu") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(nsImage: MenuBarIcon.image)
        }
    }

    /// Shows the global shortcut next to the item when it can be expressed.
    @ViewBuilder private var openWheelButton: some View {
        let button = Button("Otvori krug za selekciju") { appDelegate.openWheelForSelection() }
        if let combo = Preferences.shared.openWheelShortcut, let key = combo.keyEquivalent {
            button.keyboardShortcut(key, modifiers: combo.eventModifiers)
        } else {
            button
        }
    }
}
