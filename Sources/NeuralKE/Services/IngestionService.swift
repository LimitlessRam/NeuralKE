import Foundation

/// Orchestrates parse → chunk → embed → store for local documents.
@MainActor
final class IngestionService: ObservableObject {
    static let shared = IngestionService()

    @Published var isIndexing = false
    @Published var progressLabel = ""
    @Published var progressValue: Double = 0

    private let db = DatabaseService.shared
    private let embedder = EmbeddingService.shared

    private init() {}

    func ingest(urls: [URL], workspaceId: UUID, preferences: AppPreferences) async {
        guard !urls.isEmpty else { return }
        isIndexing = true
        defer {
            isIndexing = false
            progressLabel = ""
            progressValue = 0
        }

        let total = Double(urls.count)
        for (i, url) in urls.enumerated() {
            progressValue = Double(i) / total
            progressLabel = "Indexing \(url.lastPathComponent)…"
            await ingestOne(url: url, workspaceId: workspaceId, preferences: preferences)
        }
        progressValue = 1
        progressLabel = "Done"
    }

    private func ingestOne(url: URL, workspaceId: UUID, preferences: AppPreferences) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        var doc = IndexedDocument(
            workspaceId: workspaceId,
            fileName: url.lastPathComponent,
            filePath: url.path,
            kind: DocumentKind.detect(from: url),
            byteSize: size,
            status: .indexing
        )
        db.insertDocument(doc)

        do {
            let text = try DocumentParser.extractText(from: url)
            let chunks = SemanticChunker.chunk(
                text: text,
                documentId: doc.id,
                workspaceId: workspaceId,
                targetTokens: preferences.chunkSizeTokens,
                overlapTokens: preferences.chunkOverlapTokens
            )

            // Embed on background
            let embedder = self.embedder
            try await Task.detached(priority: .userInitiated) {
                for chunk in chunks {
                    let vec = embedder.embed(chunk.content)
                    try embedder.saveEmbedding(vec, chunkId: chunk.id)
                }
            }.value

            db.insertChunks(chunks, documentName: doc.fileName)
            doc.chunkCount = chunks.count
            doc.status = .ready
            doc.indexedAt = Date()
            doc.errorMessage = nil
            db.updateDocument(doc)
        } catch {
            doc.status = .failed
            doc.errorMessage = error.localizedDescription
            db.updateDocument(doc)
        }
    }

    func reindexDocument(id: UUID, preferences: AppPreferences) async {
        guard let doc = db.document(id: id) else { return }
        let url = URL(fileURLWithPath: doc.filePath)
        db.deleteDocument(id: id)
        await ingest(urls: [url], workspaceId: doc.workspaceId, preferences: preferences)
    }
}
