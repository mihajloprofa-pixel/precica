import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Notch: the panel, the clipboard history and what happens to originals.
struct NotchSettingsPane: View {
    @Bindable private var preferences = Preferences.shared
    @State private var asksToClear = false

    var body: some View {
        Form {
            Section("Otvaranje") {
                LabeledContent("Notch") {
                    ShortcutRecorder(combo: $preferences.notchShortcut, hotKey: .notch, standard: .defaultNotch)
                }
                LabeledContent("Kopirano") {
                    ShortcutRecorder(combo: $preferences.clipboardShortcut, hotKey: .clipboard, standard: .defaultClipboard)
                }
                LabeledContent("Snimak ekrana") {
                    ShortcutRecorder(combo: $preferences.captureShortcut, hotKey: .capture, standard: .defaultCapture)
                }
                LabeledContent("Gotovi tekstovi") {
                    ShortcutRecorder(combo: $preferences.snippetsShortcut, hotKey: .snippets, standard: .defaultSnippets)
                }
                LabeledContent("Prozori") {
                    ShortcutRecorder(combo: $preferences.windowsShortcut, hotKey: .windows, standard: .defaultWindows)
                }
                Toggle("Otvori kad prevučem fajl do vrha ekrana", isOn: $preferences.opensNotchOnDrag)
            }
            Section {
                Toggle("Pamti kopirano", isOn: $preferences.keepsClipboard)
                Picker("Briši posle", selection: $preferences.clipboardHours) {
                    Text("1 sat").tag(1)
                    Text("8 sati").tag(8)
                    Text("24 sata").tag(24)
                    Text("7 dana").tag(168)
                }
                TextField("Nikad ne pamti prozore sa rečima", text: $preferences.blockedWords)
                LabeledContent("Automatsko lepljenje") {
                    if Paster.isAllowed {
                        Text("Dozvoljeno")
                    } else {
                        Button("Dozvoli…") { Paster.askForAccess() }
                    }
                }
                Button("Obriši celu istoriju…", role: .destructive) { asksToClear = true }
                    .confirmationDialog("Obrisati celu istoriju kopiranja?", isPresented: $asksToClear) {
                        Button("Obriši", role: .destructive) { ClipboardHistory.shared.removeAll() }
                        Button("Otkaži", role: .cancel) {}
                    } message: {
                        Text("Brišu se i zakačene stavke. Ovo ne može da se vrati.")
                    }
            } header: {
                Text("Istorija kopiranja")
            } footer: {
                Text("Reči razdvoj zarezom. Proveravaju se naslov prozora i adresa stranice, na primer Ordino. Istorija je šifrovana i ostaje na ovom Macu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Premesti u Trash posle 24 sata", isOn: $preferences.trashesCaptures)
                LabeledContent("Snimanje ekrana") {
                    if ScreenAccess.isAllowed {
                        Text("Dozvoljeno")
                    } else {
                        Button("Dozvoli…") { ScreenAccess.ask() }
                    }
                }
            } header: {
                Text("Snimci ekrana")
            } footer: {
                Text("Čuvaju se u Pictures, Precica snimci. Snimak sa dugmetom Zadrži ostaje.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Aplikacije koje se nikad ne pamte") {
                ForEach(preferences.blockedApps, id: \.self) { app in
                    LabeledContent(Self.name(of: app)) {
                        Button("Ukloni") { preferences.blockedApps.removeAll { $0 == app } }
                    }
                }
                Button("Dodaj aplikaciju…", action: addApp)
            }
            Section {
                Toggle("Posle konverzije premesti original u Trash", isOn: $preferences.trashesOriginals)
            } header: {
                Text("Originali")
            } footer: {
                Text("Original se premešta tek kad je rezultat sačuvan, i može da se vrati iz notcha.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPane()
    }

    private static func name(of bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.prompt = "Dodaj"
        guard panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier,
              !preferences.blockedApps.contains(bundleID)
        else { return }
        preferences.blockedApps.append(bundleID)
    }
}
