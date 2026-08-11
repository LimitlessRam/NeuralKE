import Foundation
import PDFKit
import UniformTypeIdentifiers

enum DocumentParserError: LocalizedError {
    case unreadable(String)
    case unsupported(String)
    case emptyContent

    var errorDescription: String? {
        switch self {
        case .unreadable(let s): return "Could not read file: \(s)"
        case .unsupported(let s): return "Unsupported format: \(s)"
        case .emptyContent: return "Document produced no extractable text"
        }
    }
}

/// Multiformat local extractors — PDF, DocX, Markdown, text, code, ePub.
enum DocumentParser {
    static func extractText(from url: URL) throws -> String {
        let kind = DocumentKind.detect(from: url)
        let text: String
        switch kind {
        case .pdf:
            text = try extractPDF(url)
        case .docx:
            text = try extractDocX(url)
        case .epub:
            text = try extractEpub(url)
        case .markdown, .text, .code, .other:
            text = try extractPlain(url)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DocumentParserError.emptyContent }
        return trimmed
    }

    // MARK: - PDF

    private static func extractPDF(_ url: URL) throws -> String {
        guard let doc = PDFDocument(url: url) else {
            throw DocumentParserError.unreadable(url.lastPathComponent)
        }
        var parts: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let s = page.string else { continue }
            parts.append(s)
        }
        return parts.joined(separator: "\n\n")
    }

    // MARK: - Plain / Markdown / Code

    private static func extractPlain(_ url: URL) throws -> String {
        // Try UTF-8 then Latin-1
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        if let s = try? String(contentsOf: url, encoding: .isoLatin1) { return s }
        throw DocumentParserError.unreadable(url.lastPathComponent)
    }

    // MARK: - DocX (OOXML zip → word/document.xml)

    private static func extractDocX(_ url: URL) throws -> String {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("neuralke-docx-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-qq", url.path, "word/document.xml", "-d", tmp.path]
        let pipe = Pipe()
        proc.standardError = pipe
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            // Fallback: try reading as zip via Foundation if unzip fails
            throw DocumentParserError.unreadable("DocX extract failed for \(url.lastPathComponent)")
        }
        let xmlURL = tmp.appendingPathComponent("word/document.xml")
        let xml = try String(contentsOf: xmlURL, encoding: .utf8)
        return stripXML(xml)
    }

    // MARK: - ePub (zip of XHTML)

    private static func extractEpub(_ url: URL) throws -> String {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("neuralke-epub-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-qq", url.path, "-d", tmp.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw DocumentParserError.unreadable(url.lastPathComponent)
        }

        var texts: [String] = []
        if let enumerator = FileManager.default.enumerator(at: tmp, includingPropertiesForKeys: nil) {
            for case let file as URL in enumerator {
                let ext = file.pathExtension.lowercased()
                if ext == "xhtml" || ext == "html" || ext == "htm" {
                    if let raw = try? String(contentsOf: file, encoding: .utf8) {
                        texts.append(stripXML(raw))
                    }
                }
            }
        }
        return texts.joined(separator: "\n\n")
    }

    /// Crude but effective XML/HTML → text.
    private static func stripXML(_ xml: String) -> String {
        var s = xml
        // Drop scripts/styles
        s = s.replacingOccurrences(of: #"<script[^>]*>[\s\S]*?</script>"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<style[^>]*>[\s\S]*?</style>"#, with: " ", options: .regularExpression)
        // Paragraph / break tags → newlines
        s = s.replacingOccurrences(of: #"</(p|div|tr|li|h[1-6]|br)[^>]*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        // Remove remaining tags
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        // Entities
        let entities: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&apos;": "'", "&#39;": "'", "&nbsp;": " "
        ]
        for (k, v) in entities {
            s = s.replacingOccurrences(of: k, with: v)
        }
        // Collapse whitespace
        s = s.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s
    }
}

// MARK: - Semantic Chunker

enum SemanticChunker {
    /// Break text into overlapping token windows while respecting paragraph boundaries.
    static func chunk(
        text: String,
        documentId: UUID,
        workspaceId: UUID,
        targetTokens: Int = 768,
        overlapTokens: Int = 96
    ) -> [DocumentChunk] {
        let paragraphs = splitPreservingStructure(text)
        var chunks: [DocumentChunk] = []
        var buffer = ""
        var bufferTokens = 0
        var globalOffset = 0
        var chunkStart = 0
        var index = 0
        var currentHeading: String?

        func flush() {
            let content = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else {
                buffer = ""
                bufferTokens = 0
                return
            }
            let end = chunkStart + content.count
            chunks.append(DocumentChunk(
                documentId: documentId,
                workspaceId: workspaceId,
                chunkIndex: index,
                content: content,
                tokenEstimate: TextMath.estimateTokens(content),
                startOffset: chunkStart,
                endOffset: end,
                headingPath: currentHeading
            ))
            index += 1

            // Overlap: keep tail of buffer
            if overlapTokens > 0 {
                let words = content.split(separator: " ")
                let keep = min(words.count, max(1, overlapTokens / 2))
                let tail = words.suffix(keep).joined(separator: " ")
                buffer = tail + "\n"
                bufferTokens = TextMath.estimateTokens(buffer)
                chunkStart = max(0, end - tail.count)
            } else {
                buffer = ""
                bufferTokens = 0
                chunkStart = end
            }
        }

        for para in paragraphs {
            // Track markdown-style headings
            if para.hasPrefix("#") {
                currentHeading = para.trimmingCharacters(in: .whitespaces)
            }

            let paraTokens = TextMath.estimateTokens(para)

            // Oversized single paragraph → hard split
            if paraTokens > targetTokens {
                if bufferTokens > 0 { flush() }
                let hard = hardSplit(para, maxTokens: targetTokens)
                for piece in hard {
                    let content = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !content.isEmpty else { continue }
                    chunks.append(DocumentChunk(
                        documentId: documentId,
                        workspaceId: workspaceId,
                        chunkIndex: index,
                        content: content,
                        tokenEstimate: TextMath.estimateTokens(content),
                        startOffset: globalOffset,
                        endOffset: globalOffset + content.count,
                        headingPath: currentHeading
                    ))
                    index += 1
                    globalOffset += content.count + 1
                }
                buffer = ""
                bufferTokens = 0
                chunkStart = globalOffset
                continue
            }

            if bufferTokens + paraTokens > targetTokens && bufferTokens > 0 {
                flush()
            }

            if buffer.isEmpty {
                chunkStart = globalOffset
            }
            if !buffer.isEmpty { buffer += "\n\n" }
            buffer += para
            bufferTokens = TextMath.estimateTokens(buffer)
            globalOffset += para.count + 2
        }

        if bufferTokens > 0 { flush() }
        return chunks
    }

    private static func splitPreservingStructure(_ text: String) -> [String] {
        // Prefer double-newline paragraphs; also split on markdown headers and code fences boundaries
        let raw = text.components(separatedBy: "\n\n")
        var result: [String] = []
        for block in raw {
            let t = block.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            // Further split very long blocks on single newlines if needed
            if TextMath.estimateTokens(t) > 1500 {
                result.append(contentsOf: t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            } else {
                result.append(t)
            }
        }
        return result
    }

    private static func hardSplit(_ text: String, maxTokens: Int) -> [String] {
        let maxChars = maxTokens * 4
        var parts: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: maxChars, limitedBy: text.endIndex) ?? text.endIndex
            var sliceEnd = end
            // Prefer break at whitespace
            if end < text.endIndex {
                let window = text[start..<end]
                if let space = window.lastIndex(where: { $0.isWhitespace }) {
                    sliceEnd = space
                }
            }
            parts.append(String(text[start..<sliceEnd]))
            start = sliceEnd
            while start < text.endIndex && text[start].isWhitespace {
                start = text.index(after: start)
            }
        }
        return parts
    }
}
