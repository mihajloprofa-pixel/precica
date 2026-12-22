import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

/// Brightness of the built-in screen. macOS has no public call for it, so this
/// uses the system's own DisplayServices; nil when that isn't there or the
/// display can't be changed this way (most external monitors).
enum ScreenBrightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: Getter, set: Setter)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let get = dlsym(library, "DisplayServicesGetBrightness"),
              let set = dlsym(library, "DisplayServicesSetBrightness")
        else { return nil }
        return (unsafeBitCast(get, to: Getter.self), unsafeBitCast(set, to: Setter.self))
    }()

    static func value(of display: CGDirectDisplayID) -> Double? {
        var brightness: Float = 0
        guard let functions, functions.get(display, &brightness) == 0 else { return nil }
        return Double(brightness)
    }

    /// Never fully dark, or there's nothing to see to turn it back up.
    @discardableResult
    static func set(_ value: Double, on display: CGDirectDisplayID) -> Bool {
        guard let functions else { return false }
        return functions.set(display, Float(min(max(value, 0.03), 1))) == 0
    }
}

/// Volume of the current sound output; nil when it has none (HDMI, for one).
enum OutputVolume {
    private static func device() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown
        else { return nil }
        return id
    }

    private static func address() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
    }

    static var value: Double? {
        guard let device = device() else { return nil }
        var address = address(), volume: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr
        else { return nil }
        return Double(volume)
    }

    @discardableResult
    static func set(_ value: Double) -> Bool {
        guard let device = device() else { return false }
        var address = address(), volume = Float32(min(max(value, 0), 1))
        guard AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume) == noErr else { return false }
        if volume > 0 {
            var mute = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var off: UInt32 = 0
            if AudioObjectHasProperty(device, &mute) {
                AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
            }
        }
        return true
    }
}

/// A size the screen can show, in points as macOS's Displays settings has them.
struct ScreenResolution: Identifiable, Hashable, Sendable {
    let width: Int
    let height: Int
    /// Drawn with twice the pixels.
    let isSharp: Bool
    let refreshRate: Double
    let modeID: Int32

    var id: Int32 { modeID }
    var title: String { "\(width) × \(height)" + (isSharp ? "" : " (mutnije)") }

    /// One per size: sharp before not, then the fastest. Largest first.
    static func offered(_ all: [ScreenResolution]) -> [ScreenResolution] {
        Dictionary(grouping: all.filter { $0.width >= 1024 }) { [$0.width, $0.height] }.values
            .compactMap { same in
                same.max { ($0.isSharp ? 1 : 0, $0.refreshRate) < ($1.isSharp ? 1 : 0, $1.refreshRate) }
            }
            .sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }
}

enum ScreenModes {
    private static func modes(of display: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
    }

    private static func resolution(_ mode: CGDisplayMode) -> ScreenResolution {
        ScreenResolution(
            width: mode.width, height: mode.height, isSharp: mode.pixelWidth > mode.width,
            refreshRate: mode.refreshRate, modeID: mode.ioDisplayModeID
        )
    }

    static func current(of display: CGDirectDisplayID) -> ScreenResolution? {
        CGDisplayCopyDisplayMode(display).map(resolution)
    }

    static func offered(on display: CGDirectDisplayID) -> [ScreenResolution] {
        ScreenResolution.offered(modes(of: display).map(resolution))
    }

    /// Lasts until logging out, so a bad choice can't outlive a restart.
    static func set(_ resolution: ScreenResolution, on display: CGDirectDisplayID) -> Bool {
        guard let mode = modes(of: display).first(where: { $0.ioDisplayModeID == resolution.modeID }) else { return false }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success else { return false }
        guard CGConfigureDisplayWithDisplayMode(configuration, display, mode, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        return CGCompleteDisplayConfiguration(configuration, .forSession) == .success
    }
}
