import Foundation
import NaturalLanguage

/// On-device dense embeddings via Apple NaturalLanguage (sentence or word vectors).
/// Fully offline — never leaves device unified memory.
final class EmbeddingService {
    static let shared = EmbeddingService()

    private(set) var dimension: Int = 512
    private var sentenceEmbedding: NLEmbedding?
    private var wordEmbedding: NLEmbedding?
    private let lock = NSLock()

    private init() {
        if let sent = NLEmbedding.sentenceEmbedding(for: .english) {
            sentenceEmbedding = sent
            dimension = sent.dimension
        }
        if let word = NLEmbedding.wordEmbedding(for: .english) {
            wordEmbedding = word
            if sentenceEmbedding == nil {
                dimension = word.dimension
            }
        }
    }

    var isAvailable: Bool {
        sentenceEmbedding != nil || wordEmbedding != nil
    }

    /// Produce a normalized dense vector for arbitrary text.
    func embed(_ text: String) -> [Float] {
        lock.lock()
        defer { lock.unlock() }

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return [Float](repeating: 0, count: dimension)
        }

        if let sent = sentenceEmbedding {
            // Sentence embedding works best on shorter spans; average windows for long text.
            let maxChars = 2000
            if cleaned.count <= maxChars {
                if let v = sent.vector(for: cleaned) {
                    return TextMath.l2Normalize(v.map { Float($0) })
                }
            } else {
                var acc = [Float](repeating: 0, count: dimension)
                var count = 0
                var start = cleaned.startIndex
                while start < cleaned.endIndex {
                    let end = cleaned.index(start, offsetBy: maxChars, limitedBy: cleaned.endIndex) ?? cleaned.endIndex
                    let window = String(cleaned[start..<end])
                    if let v = sent.vector(for: window) {
                        for i in 0..<min(dimension, v.count) {
                            acc[i] += Float(v[i])
                        }
                        count += 1
                    }
                    if end == cleaned.endIndex { break }
                    start = cleaned.index(start, offsetBy: maxChars / 2, limitedBy: cleaned.endIndex) ?? cleaned.endIndex
                }
                if count > 0 {
                    acc = acc.map { $0 / Float(count) }
                    return TextMath.l2Normalize(acc)
                }
            }
        }

        // Fallback: average word vectors
        if let word = wordEmbedding {
            let tokens = TextMath.tokenize(cleaned)
            var acc = [Float](repeating: 0, count: dimension)
            var count = 0
            for t in tokens {
                if let v = word.vector(for: t) {
                    for i in 0..<min(dimension, v.count) {
                        acc[i] += Float(v[i])
                    }
                    count += 1
                }
            }
            if count > 0 {
                acc = acc.map { $0 / Float(count) }
                return TextMath.l2Normalize(acc)
            }
        }

        // Last resort: hashing trick bag-of-words (always available)
        return hashingEmbed(cleaned, dim: dimension)
    }

    func saveEmbedding(_ vector: [Float], chunkId: UUID) throws {
        let url = AppPaths.embeddingFile(for: chunkId)
        let data = vector.withUnsafeBufferPointer { Data(buffer: $0) }
        try data.write(to: url, options: .atomic)
    }

    func loadEmbedding(chunkId: UUID) -> [Float]? {
        let url = AppPaths.embeddingFile(for: chunkId)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let count = data.count / MemoryLayout<Float>.size
        guard count > 0 else { return nil }
        return data.withUnsafeBytes { buf in
            Array(buf.bindMemory(to: Float.self).prefix(count))
        }
    }

    // MARK: - Hashing embed fallback

    private func hashingEmbed(_ text: String, dim: Int) -> [Float] {
        var v = [Float](repeating: 0, count: dim)
        for token in TextMath.tokenize(text) {
            var hash: UInt64 = 5381
            for b in token.utf8 {
                hash = ((hash << 5) &+ hash) &+ UInt64(b)
            }
            let idx = Int(hash % UInt64(dim))
            let sign: Float = (hash & 1) == 0 ? 1 : -1
            v[idx] += sign
        }
        return TextMath.l2Normalize(v)
    }
}
