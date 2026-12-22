import AppKit
import ServiceManagement

/// What happens once after installing, and a check for the apps this one replaces.
@MainActor
enum FirstLaunch {
    private static let doneKey = "didFinishFirstLaunch"
    /// OpenShelf and ClipHistory answer the same drags, keys and copies.
    private static let replacedApps = ["app.openshelf.OpenShelf", "local.cliphistory"]

    static func run() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: doneKey) {
            defaults.set(true, forKey: doneKey)
            // Fails outside an app bundle; Settings → General shows the real state.
            try? SMAppService.mainApp.register()
        }
        offerToQuitReplacedApps()
    }

    private static func offerToQuitReplacedApps() {
        let running = replacedApps.flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
        guard !running.isEmpty else { return }
        let names = running.compactMap(\.localizedName).joined(separator: " i ")
        let alert = NSAlert()
        alert.messageText = "Još radi: \(names)"
        alert.informativeText = "Prečica zamenjuje te aplikacije. Ako rade istovremeno, prečice i prevlačenje se duplo izvršavaju. Isključi im i pokretanje pri prijavi."
        alert.addButton(withTitle: "Zatvori ih")
        alert.addButton(withTitle: "Ostavi")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            running.forEach { $0.terminate() }
        }
    }
}
