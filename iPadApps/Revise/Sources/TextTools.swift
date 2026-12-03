import Foundation
import PDFKit
import UIKit
import Vision

// MARK: - Chunking

enum TextChunker {
    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00AD}", with: "")
        // "mot-\ncoupé" → "motcoupé"
        result = result.replacingOccurrences(of: #"(\p{L})-\n(\p{Ll})"#, with: "$1$2", options: .regularExpression)
        result = result.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits text into pieces small enough for the on-device model.
    static func chunks(from text: String, maxLength: Int = 2800) -> [String] {
        let cleaned = clean(text)
        guard !cleaned.isEmpty else { return [] }

        var chunks: [String] = []
        var current = ""

        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { chunks.append(trimmed) }
            current = ""
        }

        for rawParagraph in cleaned.components(separatedBy: "\n\n") {
            let paragraph = rawParagraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if paragraph.isEmpty { continue }

            if paragraph.count > maxLength {
                flush()
                var piece = ""
                for word in paragraph.split(separator: " ") {
                    if piece.count + word.count + 1 > maxLength {
                        chunks.append(piece)
                        piece = ""
                    }
                    piece += piece.isEmpty ? String(word) : " " + word
                }
                current = piece
            } else if current.count + paragraph.count + 2 > maxLength {
                flush()
                current = paragraph
            } else {
                current += current.isEmpty ? paragraph : "\n\n" + paragraph
            }
        }
        flush()

        let useful = chunks.filter { $0.count >= 80 }
        return useful.isEmpty ? [cleaned] : useful
    }
}

// MARK: - OCR

enum TextRecognizer {
    static func recognize(_ image: CGImage) async -> String {
        await Task.detached(priority: .userInitiated) { () -> String in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["fr-FR", "en-US", "es-ES", "de-DE", "it-IT"]
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return ""
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }.value
    }

    static func recognize(_ images: [UIImage], progress: @escaping (Int) -> Void) async -> String {
        var pages: [String] = []
        for (index, image) in images.enumerated() {
            if let cgImage = image.cgImage {
                let text = await recognize(cgImage)
                if !text.isEmpty { pages.append(text) }
            }
            progress(index + 1)
        }
        return pages.joined(separator: "\n\n")
    }
}

// MARK: - PDF

enum PDFTextExtractor {
    static func pageCount(of url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }

    /// Text of the pages (1-based, inclusive). Scanned pages are read with OCR.
    static func text(of url: URL, pages: ClosedRange<Int>, progress: @escaping (Int) -> Void) async -> String {
        guard let document = PDFDocument(url: url) else { return "" }
        var parts: [String] = []
        var done = 0
        for number in pages {
            guard let page = document.page(at: number - 1) else { continue }
            var text = page.string ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 {
                let bounds = page.bounds(for: .mediaBox)
                let scale = 2000 / max(bounds.width, bounds.height, 1)
                let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
                let image = page.thumbnail(of: size, for: .mediaBox)
                if let cgImage = image.cgImage {
                    text = await TextRecognizer.recognize(cgImage)
                }
            }
            if !text.isEmpty { parts.append(text) }
            done += 1
            progress(done)
        }
        return parts.joined(separator: "\n\n")
    }

    /// Copies a file picked in Files into the app's temporary folder.
    static func importCopy(of url: URL) -> URL? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension.isEmpty ? "pdf" : url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}
