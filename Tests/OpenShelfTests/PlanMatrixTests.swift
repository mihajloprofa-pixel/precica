import AppKit
import AVFoundation
import Foundation
import PDFKit
import Testing
@testable import OpenShelf

/// Every conversion in the plan's table, on real files made here. Slow, so it
/// only runs with PRECICA_MATRIX=1: `sh scripts/test.sh --filter PlanMatrixTests`.
/// PRECICA_IWORK=1 adds the ones that open Pages, Numbers and Keynote.
struct PlanMatrixTests {
    static let environment = ProcessInfo.processInfo.environment
    static let isOn = environment["PRECICA_MATRIX"] != nil
    static let text = "Čačanski đak žuri šumom"

    struct Pair: CustomTestStringConvertible, Sendable {
        let source: String
        let format: OutputFormat
        var testDescription: String { "\(source) → \(format.title)" }
    }

    static let pairs: [Pair] = {
        func all(_ sources: [String], _ formats: [OutputFormat]) -> [Pair] {
            sources.flatMap { source in formats.filter { $0.fileExtension != source }.map { Pair(source: source, format: $0) } }
        }
        return all(["png", "jpg"], [.png, .jpg, .heic, .tiff, .avif, .bmp, .webp, .pdf, .docx, .icns, .ico])
            + all(["pdf"], [.docx, .pptx, .xlsx, .jpg, .png, .txt, .md, .epub])
            + all(["doc", "docx", "rtf", "odt", "txt", "html"], [.pdf, .docx, .txt, .rtf, .html, .epub])
            + all(["xlsx", "csv"], [.xlsx, .csv, .pdf])
            + all(["mov"], [.mp4, .gif, .m4a, .mp3, .mkv, .webm, .avi])
            + all(["wav"], [.m4a, .aiff, .flac, .mp3, .ogg])
            + all(["zip", "7z", "tar"], [.extract])
    }()

    static let iWorkPairs = [
        Pair(source: "docx", format: .pages), Pair(source: "xlsx", format: .numbers), Pair(source: "pptx", format: .key),
    ]

    @Test(.enabled(if: isOn), arguments: pairs) func converts(_ pair: Pair) async throws {
        try await check(pair)
    }

    @Test(.enabled(if: environment["PRECICA_IWORK"] != nil), .serialized, arguments: iWorkPairs) func convertsToIWork(_ pair: Pair) async throws {
        try await check(pair)
    }

    private func check(_ pair: Pair) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("precica-matrix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tools = ExternalTools.current
        let source = try await Self.sample(pair.source, in: folder, tools: tools)
        let before = try Data(contentsOf: source)

        #expect(ConversionCatalog.formats(for: [source], tools: tools).contains(pair.format), "not offered")
        let saved = try await Converter.convert(source, to: pair.format, tools: tools) { _ in }
        #expect(!saved.isEmpty)
        #expect(!saved.contains(source))
        #expect(try Data(contentsOf: source) == before, "the original changed")
        for url in saved { try await Self.verify(url, format: pair.format, hasText: !["png", "jpg"].contains(pair.source)) }
    }

    // MARK: Samples

    static func sample(_ kind: String, in folder: URL, tools: ExternalTools) async throws -> URL {
        let url = folder.appendingPathComponent("Proba šđ.\(kind)")
        func convert(_ from: String, _ format: OutputFormat) async throws -> URL {
            let source = try await sample(from, in: folder, tools: tools)
            let made = try await Converter.convert(source, to: format, tools: tools) { _ in }
            try FileManager.default.removeItem(at: source)
            return try #require(made.first)
        }
        switch kind {
        case "png", "jpg":
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            for x in 0..<640 { for y in 0..<400 {
                bitmap.setColor(NSColor(deviceRed: Double(x) / 640, green: Double(y) / 400, blue: 0.4, alpha: 1), atX: x, y: y)
            } }
            try #require(bitmap.representation(using: kind == "png" ? .png : .jpeg, properties: [:])).write(to: url)
        case "txt":
            try (text + "\n\nDrugi red.\n").write(to: url, atomically: true, encoding: .utf8)
        case "html":
            try "<html><head><meta charset=\"utf-8\"></head><body><h1>\(text)</h1><p>Drugi red.</p></body></html>".write(to: url, atomically: true, encoding: .utf8)
        case "csv":
            try "Ime,Iznos\n\(text),1500\nMika,2\n".write(to: url, atomically: true, encoding: .utf8)
        case "doc", "docx", "rtf", "odt":
            let plain = folder.appendingPathComponent("izvor.txt")
            try text.write(to: plain, atomically: true, encoding: .utf8)
            try run("/usr/bin/textutil", ["-convert", kind, "-inputencoding", "UTF-8", "-output", url.path, plain.path])
            try FileManager.default.removeItem(at: plain)
        case "pdf": return try await convert("docx", .pdf)
        case "xlsx": return try await convert("csv", .xlsx)
        case "pptx": return try await convert("pdf", .pptx)
        case "mov":
            try run(#require(tools.ffmpeg).path, ["-v", "error", "-f", "lavfi", "-i", "testsrc=s=320x240:d=2:r=25", "-f", "lavfi", "-i", "sine=d=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", url.path])
        case "wav":
            try run(#require(tools.ffmpeg).path, ["-v", "error", "-f", "lavfi", "-i", "sine=d=2", url.path])
        case "zip": return try await convert("txt", .zip)
        case "7z": return try await convert("txt", .sevenZip)
        case "tar": return try await convert("txt", .tar)
        default: Issue.record("no sample for \(kind)")
        }
        return url
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(tool) failed")
        return String(decoding: output, as: UTF8.self)
    }

    // MARK: Checks

    static func verify(_ url: URL, format: OutputFormat, hasText: Bool) async throws {
        let size = try #require(try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]).allValues.isEmpty ? nil : FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(size > 0)
        let word = "Čačanski"
        switch format {
        case .png, .jpg, .heic, .tiff, .avif, .bmp, .webp, .gif, .icns, .ico:
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width > 0)
        case .pdf:
            let document = try #require(PDFDocument(url: url))
            #expect(document.pageCount > 0)
            if hasText { #expect(document.string?.precomposedStringWithCanonicalMapping.contains(word) == true) }
        case .docx, .rtf, .html, .txt, .md, .csv:
            let read = [.txt, .md, .csv, .html].contains(format)
                ? try String(contentsOf: url, encoding: .utf8)
                : try run("/usr/bin/textutil", ["-convert", "txt", "-encoding", "UTF-8", "-stdout", url.path])
            if hasText { #expect(read.precomposedStringWithCanonicalMapping.contains(word) || read.contains("&#268;")) }
        case .pptx:
            // One picture per slide, by design: the text isn't editable.
            #expect(try run("/usr/bin/unzip", ["-l", url.path]).contains("ppt/media/image1.jpeg"))
        case .xlsx, .epub:
            let parts = try run("/usr/bin/unzip", ["-p", url.path])
            #expect(parts.precomposedStringWithCanonicalMapping.contains(word))
        case .mp4, .mov, .mkv, .webm, .avi, .m4a, .mp3, .aiff, .flac, .ogg, .wav:
            let ffprobe = "/opt/homebrew/bin/ffprobe"
            let duration = try run(ffprobe, ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", url.path])
            #expect(abs((Double(duration.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) - 2) < 0.4)
        case .extract:
            let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            let found = (files + [url]).first { $0.pathExtension == "txt" }
            #expect(try String(contentsOf: #require(found), encoding: .utf8).contains(word))
        default: break
        }
    }
}
