import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Makes a QR code from text or a link, on this Mac.
enum QRMaker {
    /// The most a QR code holds with medium error correction, in bytes.
    static let maxBytes = 2331

    /// A black-on-white code about `side` pixels wide, with the quiet border
    /// scanners need. Nil for empty or too long text.
    static func image(for text: String, side: Int = 1024) -> CGImage? {
        let data = Data(text.utf8)
        guard !data.isEmpty, data.count <= maxBytes else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let code = filter.outputImage, code.extent.width > 0 else { return nil }
        let modules = Int(code.extent.width)
        let quiet = 4
        let scale = max(1, side / (modules + 2 * quiet))
        let size = (modules + 2 * quiet) * scale
        guard let small = CIContext().createCGImage(code, from: code.extent),
              let context = CGContext(
                  data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.interpolationQuality = .none
        context.draw(small, in: CGRect(x: quiet * scale, y: quiet * scale, width: modules * scale, height: modules * scale))
        return context.makeImage()
    }

    static func png(for text: String) -> Data? {
        image(for: text).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}
