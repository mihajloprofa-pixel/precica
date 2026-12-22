import CoreGraphics
import Foundation
import Observation

/// What the notch's Monitor page shows and changes.
@MainActor
@Observable
final class MonitorModel {
    private(set) var display = CGMainDisplayID()
    private(set) var brightness: Double?
    private(set) var volume: Double?
    private(set) var resolutions: [ScreenResolution] = []
    private(set) var current: ScreenResolution?
    /// Seconds until a new resolution goes back unless it's kept.
    private(set) var secondsToRevert: Int?

    @ObservationIgnored private var previous: ScreenResolution?
    @ObservationIgnored private var revertTask: Task<Void, Never>?
    static let revertDelay = 15

    func load(display: CGDirectDisplayID) {
        guard secondsToRevert == nil else { return }
        self.display = display
        brightness = ScreenBrightness.value(of: display)
        volume = OutputVolume.value
        current = ScreenModes.current(of: display)
        var offered = ScreenModes.offered(on: display)
        // The one in use may be a variant that isn't offered, but it's shown.
        if let current, !offered.contains(current) {
            offered.removeAll { $0.width == current.width && $0.height == current.height }
            offered = (offered + [current]).sorted { ($0.width, $0.height) > ($1.width, $1.height) }
        }
        resolutions = offered
    }

    func setBrightness(_ value: Double) {
        if ScreenBrightness.set(value, on: display) { brightness = value }
    }

    func setVolume(_ value: Double) {
        if OutputVolume.set(value) { volume = value }
    }

    func choose(_ resolution: ScreenResolution) -> Bool {
        guard resolution != current else { return true }
        // Trying several in a row still goes back to the first one.
        let before = previous ?? current
        guard ScreenModes.set(resolution, on: display) else { return false }
        previous = before
        current = resolution
        startCountdown()
        return true
    }

    func keepResolution() {
        revertTask?.cancel()
        previous = nil
        secondsToRevert = nil
    }

    func revertResolution() {
        revertTask?.cancel()
        if let previous, ScreenModes.set(previous, on: display) { current = previous }
        previous = nil
        secondsToRevert = nil
    }

    private func startCountdown() {
        revertTask?.cancel()
        secondsToRevert = Self.revertDelay
        revertTask = Task { [weak self] in
            for left in stride(from: Self.revertDelay - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.secondsToRevert = left
            }
            self?.revertResolution()
        }
    }
}
