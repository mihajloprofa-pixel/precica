import AppKit
import ApplicationServices
import ScreenCaptureKit

/// Lists the windows on this space, and brings one forward or moves it.
@MainActor
enum WindowSwitcher {
    /// Front to back.
    static func windows() -> [OpenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let own = ProcessInfo.processInfo.processIdentifier
        let found: [OpenWindow] = list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 120, frame.height >= 80,
                  NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
            else { return nil }
            return OpenWindow(
                id: id, pid: pid,
                appName: info[kCGWindowOwnerName as String] as? String ?? "",
                title: info[kCGWindowName as String] as? String ?? "",
                frame: frame
            )
        }
        return zip(found, WindowLetters.assign(found.map(\.appName))).map { window, letter in
            var window = window
            window.letter = letter
            return window
        }
    }

    /// Small pictures of the windows, kept only in memory. None without
    /// Screen Recording permission.
    nonisolated static func thumbnails(of ids: [CGWindowID], width: CGFloat, onImage: @escaping @MainActor @Sendable (CGWindowID, CGImage) -> Void) async {
        guard CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        else { return }
        for id in ids {
            guard !Task.isCancelled else { return }
            guard let window = content.windows.first(where: { $0.windowID == id }), window.frame.width > 0 else { continue }
            let configuration = SCStreamConfiguration()
            let scale = min(width / window.frame.width, 1)
            configuration.width = max(1, Int(window.frame.width * scale))
            configuration.height = max(1, Int(window.frame.height * scale))
            configuration.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: window)
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
                await onImage(id, image)
            }
        }
    }

    // MARK: Acting

    static func show(_ window: OpenWindow) {
        if let element = element(for: window) {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        // macOS may ignore activate() from an app that isn't in front;
        // Accessibility's way always works when it's allowed.
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(window.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// Returns false when the window can't be moved.
    static func move(_ window: OpenWindow, to place: WindowPlace) -> Bool {
        guard let element = element(for: window), let main = NSScreen.screens.first else { return false }
        let centre = CGPoint(x: window.frame.midX, y: main.frame.maxY - window.frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(centre) } ?? main
        let visible = screen.visibleFrame
        var target = place.frame(in: CGRect(x: visible.minX, y: main.frame.maxY - visible.maxY, width: visible.width, height: visible.height))
        guard let size = AXValueCreate(.cgSize, &target.size), let origin = AXValueCreate(.cgPoint, &target.origin) else { return false }
        // Size again after moving: a window can be too wide for where it was.
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, size)
        let isMoved = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, origin) == .success
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, size)
        return isMoved
    }

    /// Accessibility doesn't share window numbers, so the frame and title say
    /// which one it is.
    private static func element(for window: OpenWindow) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let elements = value(kAXWindowsAttribute, of: app) as? [AXUIElement] else { return nil }
        let sameFrame = elements.filter { frame(of: $0).map { isClose($0, window.frame) } ?? false }
        guard sameFrame.count > 1, !window.title.isEmpty else { return sameFrame.first }
        return sameFrame.first { value(kAXTitleAttribute, of: $0) as? String == window.title } ?? sameFrame.first
    }

    private static func value(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = value(kAXPositionAttribute, of: element), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = value(kAXSizeAttribute, of: element), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin), AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    private static func isClose(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }
}
