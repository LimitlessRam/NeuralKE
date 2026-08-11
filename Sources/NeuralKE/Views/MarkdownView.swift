import SwiftUI
import AppKit

// MARK: - Block model

enum MarkdownBlock: Identifiable, Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, code: String)
    case bullet(String)
    case numbered(Int, String)
    case quote(String)
    case divider
    case table(headers: [String], rows: [[String]])

    var id: String {
        switch self {
        case .heading(let l, let t): return "h\(l)-\(t.hashValue)"
        case .paragraph(let t): return "p-\(t.hashValue)"
        case .code(let lang, let c): return "code-\(lang ?? "")-\(c.hashValue)"
        case .bullet(let t): return "b-\(t.hashValue)"
        case .numbered(let n, let t): return "n\(n)-\(t.hashValue)"
        case .quote(let t): return "q-\(t.hashValue)"
        case .divider: return "hr-\(UUID().uuidString)"
        case .table(let h, let r): return "t-\(h.joined().hashValue)-\(r.count)"
        }
    }
}

// MARK: - Parser

enum MarkdownParser {
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var blocks: [MarkdownBlock] = []
        let lines = normalized.components(separatedBy: "\n")
        var i = 0
        var paragraphBuffer: [String] = []

        func flushParagraph() {
            let text = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                blocks.append(.paragraph(text))
            }
            paragraphBuffer = []
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code block
            if trimmed.hasPrefix("```") {
                flushParagraph()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                i += 1
                var codeLines: [String] = []
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 } // closing ```
                blocks.append(.code(language: lang.isEmpty ? nil : lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Table (simple GFM pipe tables)
            if trimmed.contains("|") && trimmed.hasPrefix("|") || (trimmed.contains("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1])) {
                let headerLine = trimmed
                if i + 1 < lines.count && isTableSeparator(lines[i + 1].trimmingCharacters(in: .whitespaces)) {
                    flushParagraph()
                    let headers = splitTableRow(headerLine)
                    i += 2
                    var rows: [[String]] = []
                    while i < lines.count {
                        let rowTrim = lines[i].trimmingCharacters(in: .whitespaces)
                        if rowTrim.isEmpty || !rowTrim.contains("|") { break }
                        rows.append(splitTableRow(rowTrim))
                        i += 1
                    }
                    blocks.append(.table(headers: headers, rows: rows))
                    continue
                }
            }

            // Heading
            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                i += 1
                continue
            }

            // Horizontal rule
            if isHorizontalRule(trimmed) {
                flushParagraph()
                blocks.append(.divider)
                i += 1
                continue
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoteLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(">") {
                        var content = String(t.dropFirst())
                        if content.hasPrefix(" ") { content = String(content.dropFirst()) }
                        quoteLines.append(content)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(quoteLines.joined(separator: "\n")))
                continue
            }

            // Unordered list
            if let bullet = parseBullet(trimmed) {
                flushParagraph()
                blocks.append(.bullet(bullet))
                i += 1
                continue
            }

            // Ordered list
            if let ordered = parseOrdered(trimmed) {
                flushParagraph()
                blocks.append(.numbered(ordered.0, ordered.1))
                i += 1
                continue
            }

            // Empty line → paragraph break
            if trimmed.isEmpty {
                flushParagraph()
                i += 1
                continue
            }

            paragraphBuffer.append(line)
            i += 1
        }

        flushParagraph()
        return blocks.isEmpty ? [.paragraph(markdown)] : blocks
    }

    private static func parseHeading(_ line: String) -> MarkdownBlock? {
        guard line.hasPrefix("#") else { return nil }
        var level = 0
        for ch in line {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let rest = line.dropFirst(level)
        guard rest.isEmpty || rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return .heading(level: level, text: text)
    }

    private static func parseBullet(_ line: String) -> String? {
        let prefixes = ["- ", "* ", "+ ", "• "]
        for p in prefixes where line.hasPrefix(p) {
            return String(line.dropFirst(p.count))
        }
        return nil
    }

    private static func parseOrdered(_ line: String) -> (Int, String)? {
        // e.g. "1. item" or "12. item"
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let numPart = line[line.startIndex..<dot]
        guard let n = Int(numPart), n >= 0 else { return nil }
        var rest = line[line.index(after: dot)...]
        if rest.hasPrefix(" ") { rest = rest.dropFirst() }
        return (n, String(rest))
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let s = line.replacingOccurrences(of: " ", with: "")
        return s.count >= 3 && (s.allSatisfy { $0 == "-" } || s.allSatisfy { $0 == "*" } || s.allSatisfy { $0 == "_" })
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let s = line.replacingOccurrences(of: " ", with: "")
        guard s.contains("|") || s.contains("-") else { return false }
        let cleaned = s.replacingOccurrences(of: "|", with: "")
        return !cleaned.isEmpty && cleaned.allSatisfy { $0 == "-" || $0 == ":" }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s = String(s.dropFirst()) }
        if s.hasSuffix("|") { s = String(s.dropLast()) }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

// MARK: - Inline attributed text

enum InlineMarkdown {
    /// Parse **bold**, *italic*, `code`, [links](url), ~~strike~~
    static func attributed(_ text: String, baseFont: Font = .body) -> AttributedString {
        // Prefer Foundation markdown first for standard inline syntax
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        if let attr = try? AttributedString(markdown: text, options: options) {
            return attr
        }

        // Fallback: plain
        return AttributedString(text)
    }
}

// MARK: - SwiftUI renderer

struct MarkdownView: View {
    let markdown: String
    var isUser: Bool = false

    private var blocks: [MarkdownBlock] {
        MarkdownParser.parse(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
                    // Each block respects the bubble column; prevents horizontal overflow on resize
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(InlineMarkdown.attributed(text))
                .font(headingFont(level))
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .padding(.top, level <= 2 ? 4 : 0)

        case .paragraph(let text):
            Text(InlineMarkdown.attributed(text))
                .font(.body)
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

        case .code(let language, let code):
            CodeBlockView(language: language, code: code)

        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                    .font(.body.weight(.bold))
                    .foregroundStyle(NKETheme.accent)
                    .frame(width: 14, alignment: .center)
                Text(InlineMarkdown.attributed(text))
                    .font(.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .numbered(let n, let text):
            HStack(alignment: .top, spacing: 8) {
                Text("\(n).")
                    .font(.body.monospacedDigit().weight(.semibold))
                    .foregroundStyle(NKETheme.accent)
                    .frame(width: 22, alignment: .trailing)
                Text(InlineMarkdown.attributed(text))
                    .font(.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .quote(let text):
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(NKETheme.accent.opacity(0.7))
                    .frame(width: 3)
                Text(InlineMarkdown.attributed(text))
                    .font(.body)
                    .italic()
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
                    .padding(.vertical, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

        case .divider:
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(height: 1)
                .padding(.vertical, 6)

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2
        case 2: return .title3
        case 3: return .headline
        default: return .body.weight(.semibold)
        }
    }
}

// MARK: - Code block

struct CodeBlockView: View {
    let language: String?
    let code: String
    @ObservedObject private var flash = CopyFlashStore.shared

    private var flashKey: String { "code-\(code.hashValue)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let language, !language.isEmpty {
                    Text(language.uppercased())
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(.secondary)
                } else {
                    Text("CODE")
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: flash.isFlashing(flashKey) ? "checkmark" : "doc.on.doc")
                        Text(flash.isFlashing(flashKey) ? "Copied" : "Copy")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(flash.isFlashing(flashKey) ? NKETheme.privacyGreen : .secondary)
                }
                .buttonStyle(.plain)
                .help("Copy code")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.06))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func copyCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        flash.flash(flashKey)
    }
}

// MARK: - Table

struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                    Text(InlineMarkdown.attributed(h))
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
            }
            .background(NKETheme.accent.opacity(0.1))

            ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                HStack(spacing: 0) {
                    ForEach(Array(headers.indices), id: \.self) { cIdx in
                        let cell = cIdx < row.count ? row[cIdx] : ""
                        Text(InlineMarkdown.attributed(cell))
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                }
                .background(rIdx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.03))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Copy flash helper (no @State)

@MainActor
final class CopyFlashStore: ObservableObject {
    static let shared = CopyFlashStore()
    @Published private var keys: Set<String> = []

    func isFlashing(_ key: String) -> Bool {
        keys.contains(key)
    }

    func flash(_ key: String, duration: TimeInterval = 1.4) {
        keys.insert(key)
        objectWillChange.send()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            self?.keys.remove(key)
            self?.objectWillChange.send()
        }
    }
}
