import AppKit
import SwiftUI
import Testing
@testable import OpenShelf

/// The glass is drawn by the window server, so it only shows in a picture of
/// real windows: the wheel and the panel over a light and a dark backdrop.
/// They're on screen for a moment. Only runs with PRECICA_GLASS=<folder>.
@Suite(.serialized)
struct GlassRenderTests {
    static let folder = ProcessInfo.processInfo.environment["PRECICA_GLASS"]
    private typealias Capture = @convention(c) (CGRect, CFArray, CGWindowImageOption) -> Unmanaged<CGImage>?

    private struct Backdrop: View {
        let isDark: Bool

        var body: some View {
            ZStack(alignment: .topLeading) {
                isDark ? Color(white: 0.12) : .white
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<40, id: \.self) { _ in
                        Text("Poštovani, vaš termin je potvrđen za četvrtak u 17 časova. Ako ne možete da dođete, javite nam se dan ranije.")
                            .font(.system(size: 15))
                            .foregroundStyle(isDark ? .white : .black)
                            .lineLimit(1)
                    }
                }
                .padding()
            }
        }
    }

    @MainActor @Test(.enabled(if: folder != nil), arguments: [false, true]) func overABackdrop(isDark: Bool) async throws {
        let folder = URL(fileURLWithPath: try #require(Self.folder))
        // macOS lets a program picture its own windows without permission;
        // the call is gone from the SDK but not from the system.
        let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"))
        let capture = unsafeBitCast(symbol, to: Capture.self)

        let notch = NotchModel(), wheel = WheelModel()
        notch.urls = [URL(fileURLWithPath: "/tmp/Slika iz ordinacije.heic")]
        let formats: [OutputFormat] = [.png, .jpg, .heic, .webp, .pdf, .avif, .tiff, .bmp, .docx, .icns, .ico, .zip]
        notch.fileSections = NotchCatalog.sections(kinds: [.image], formats: formats, tools: Array(WheelOrdering.imageTools.prefix(11)), helper: nil)
        notch.isPresented = true
        wheel.show(formats.map(WheelItem.convert))
        wheel.isInstant = true
        wheel.highlightedSlot = 0
        wheel.wheelName = WheelKind.convert.shortTitle
        wheel.dragSummary = "2,4 MB"
        wheel.isPresented = true

        let area = NSRect(x: 100, y: 60, width: 1080, height: 660)
        func window(_ view: some View, _ frame: NSRect) -> NSWindow {
            let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .statusBar
            window.contentView = NSHostingView(rootView: view)
            window.orderFrontRegardless()
            return window
        }
        let side = WheelGeometry.panelSide
        let windows = [
            window(Backdrop(isDark: isDark), area),
            window(NotchView(model: notch, controller: NotchController()), NSRect(x: area.minX + 10, y: area.maxY - 640, width: 640, height: 640)),
            window(WheelView(model: wheel), NSRect(x: area.maxX - side - 5, y: area.minY + 120, width: side, height: side)),
        ]
        defer { windows.forEach { $0.close() } }
        try await Task.sleep(for: .milliseconds(1200))
        var ids: [UnsafeRawPointer?] = windows.reversed().map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        let list = try #require(CFArrayCreate(nil, &ids, ids.count, nil))
        let image = try #require(capture(.null, list, [.boundsIgnoreFraming, .nominalResolution])?.takeRetainedValue())
        let jpeg = try #require(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]))
        try jpeg.write(to: folder.appendingPathComponent(isDark ? "staklo-tamno.jpg" : "staklo-svetlo.jpg"))
    }
}
