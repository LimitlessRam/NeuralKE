import Foundation

/// Hybrid retrieval: dense vector similarity + FTS5 keyword (BM25) fusion.
final class SearchService {
    static let shared = SearchService()

    private let db = DatabaseService.shared
    private let embedder = EmbeddingService.shared

    private init() {}

    func search(
        query: String,
        workspaceId: UUID,
        topK: Int = 6,
        alpha: Double = 0.65
    ) -> [RetrievedChunk] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let candidateLimit = max(topK * 8, 40)
        let qVec = embedder.embed(trimmed)

        // --- Vector path: brute-force cosine over workspace chunks ---
        let allChunks = db.listChunks(workspaceId: workspaceId)
        guard !allChunks.isEmpty else { return [] }

        var vectorScores: [UUID: Double] = [:]
        for chunk in allChunks {
            guard let v = embedder.loadEmbedding(chunkId: chunk.id) else { continue }
            let sim = TextMath.cosineSimilarity(qVec, v)
            vectorScores[chunk.id] = max(0, sim)
        }

        // --- Keyword path: FTS5 ---
        let ftsHits = db.ftsSearch(workspaceId: workspaceId, query: trimmed, limit: candidateLimit)
        var keywordScores: [UUID: Double] = [:]
        if let maxKW = ftsHits.map(\.1).max(), maxKW > 0 {
            for (id, score) in ftsHits {
                keywordScores[id] = score / maxKW
            }
        } else {
            // Fallback lexical overlap if FTS returns nothing
            let qTokens = Set(TextMath.tokenize(trimmed))
            for chunk in allChunks {
                let cTokens = Set(TextMath.tokenize(chunk.content))
                let inter = qTokens.intersection(cTokens).count
                if inter > 0 {
                    keywordScores[chunk.id] = Double(inter) / Double(max(1, qTokens.count))
                }
            }
        }

        // Normalize vector scores to [0,1]
        let maxVec = vectorScores.values.max() ?? 0
        if maxVec > 0 {
            for (k, v) in vectorScores {
                vectorScores[k] = v / maxVec
            }
        }

        // Fuse
        var hybrid: [UUID: (v: Double, k: Double, h: Double)] = [:]
        let allIds = Set(vectorScores.keys).union(keywordScores.keys)
        for id in allIds {
            let v = vectorScores[id] ?? 0
            let k = keywordScores[id] ?? 0
            let h = alpha * v + (1 - alpha) * k
            hybrid[id] = (v, k, h)
        }

        let ranked = hybrid.sorted { $0.value.h > $1.value.h }.prefix(topK)
        let chunkMap = Dictionary(uniqueKeysWithValues: allChunks.map { ($0.id, $0) })
        let docs = db.listDocuments(workspaceId: workspaceId)
        let docMap = Dictionary(uniqueKeysWithValues: docs.map { ($0.id, $0) })

        return ranked.compactMap { id, scores in
            guard let chunk = chunkMap[id] else { return nil }
            let doc = docMap[chunk.documentId]
            return RetrievedChunk(
                chunk: chunk,
                documentName: doc?.fileName ?? "Unknown",
                documentPath: doc?.filePath ?? "",
                vectorScore: scores.v,
                keywordScore: scores.k,
                hybridScore: scores.h
            )
        }
    }
}
