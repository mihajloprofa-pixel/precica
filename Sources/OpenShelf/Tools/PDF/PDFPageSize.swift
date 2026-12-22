import PDFKit

/// Fits every page of a PDF onto one paper size, centred and in proportion.
/// A wide page goes onto wide paper.
enum PDFPageSize {
    enum Paper: String, CaseIterable, Hashable, Sendable {
        case a3 = "A3"
        case a4 = "A4"
        case a5 = "A5"
        case letter = "Letter"

        /// Upright, in points.
        var size: CGSize {
            switch self {
            case .a3: CGSize(width: 841.89, height: 1190.55)
            case .a4: CGSize(width: 595.28, height: 841.89)
            case .a5: CGSize(width: 419.53, height: 595.28)
            case .letter: CGSize(width: 612, height: 792)
            }
        }
    }

    /// The paper for a page shown at `page`, and where the page goes on it.
    static func layout(page: CGSize, on paper: Paper) -> (sheet: CGSize, scale: CGFloat, origin: CGPoint) {
        let upright = paper.size
        let sheet = page.width > page.height ? CGSize(width: upright.height, height: upright.width) : upright
        guard page.width > 0, page.height > 0 else { return (sheet, 1, .zero) }
        let scale = min(sheet.width / page.width, sheet.height / page.height)
        let origin = CGPoint(x: (sheet.width - page.width * scale) / 2, y: (sheet.height - page.height * scale) / 2)
        return (sheet, scale, origin)
    }

    /// Saves "<name> A4.pdf" next to the original.
    static func resize(_ url: URL, to paper: Paper, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await Task.detached(priority: .userInitiated) { try resizeNow(url, to: paper, progress: progress) }.value
    }

    static func resizeNow(_ url: URL, to paper: Paper, progress: @Sendable (Double) -> Void = { _ in }) throws -> URL {
        let document = try PDFTools.open(url)
        guard document.pageCount > 0 else { throw PDFToolError.nothingToSave }
        let destination = OutputNaming.destination(for: url, suffix: paper.rawValue, pathExtension: "pdf")
        try SaveError.checkWritable(destination)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw PDFToolError.unwritable(destination) }
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw PDFToolError.unreadable(url) }
            let box = page.bounds(for: .cropBox).size
            let shown = page.rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
            let placed = layout(page: shown, on: paper)
            var sheet = CGRect(origin: .zero, size: placed.sheet)
            context.beginPage(mediaBox: &sheet)
            context.saveGState()
            context.translateBy(x: placed.origin.x, y: placed.origin.y)
            context.scaleBy(x: placed.scale, y: placed.scale)
            // Draws filled-in form fields and notes too, turned as shown.
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
            context.endPage()
            progress(Double(index + 1) / Double(document.pageCount))
        }
        context.closePDF()
        try (data as Data).write(to: destination, options: .atomic)
        return destination
    }
}
