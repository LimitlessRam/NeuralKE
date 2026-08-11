import Foundation

enum TextMath {
    /// Rough token estimate (~4 chars / token for English-ish text).
    static func estimateTokens(_ text: String) -> Int {
        max(1, text.utf8.count / 4)
    }

    static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        var na: Float = 0
        var nb: Float = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        let denom = sqrt(Double(na)) * sqrt(Double(nb))
        guard denom > 1e-12 else { return 0 }
        return Double(dot) / denom
    }

    static func l2Normalize(_ v: [Float]) -> [Float] {
        var sum: Float = 0
        for x in v { sum += x * x }
        let norm = sqrt(sum)
        guard norm > 1e-12 else { return v }
        return v.map { $0 / norm }
    }

    /// Simple word tokenization for BM25.
    static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 }
    }
}
