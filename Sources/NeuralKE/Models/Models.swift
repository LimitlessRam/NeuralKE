import Foundation

// MARK: - Workspace

struct Workspace: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var documentCount: Int
    var chunkCount: Int

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(), updatedAt: Date = Date(), documentCount: Int = 0, chunkCount: Int = 0) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.documentCount = documentCount
        self.chunkCount = chunkCount
    }
}

// MARK: - Document

enum DocumentKind: String, Codable, CaseIterable {
    case pdf, docx, markdown, text, code, epub, other

    var systemImage: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .docx: return "doc.text"
        case .markdown: return "text.alignleft"
        case .text: return "doc.plaintext"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .epub: return "book"
        case .other: return "doc"
        }
    }

    static func detect(from url: URL) -> DocumentKind {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "pdf": return .pdf
        case "docx", "doc": return .docx
        case "md", "markdown": return .markdown
        case "txt", "rtf", "csv", "tsv", "log": return .text
        case "epub": return .epub
        case "swift", "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "kt",
             "c", "cpp", "h", "hpp", "m", "mm", "rb", "php", "cs", "scala",
             "sh", "bash", "zsh", "sql", "html", "css", "json", "yaml", "yml",
             "toml", "xml", "plist", "gradle", "cmake", "makefile":
            return .code
        default: return .other
        }
    }
}

enum IndexStatus: String, Codable {
    case pending, indexing, ready, failed
}

struct IndexedDocument: Identifiable, Hashable, Codable {
    let id: UUID
    var workspaceId: UUID
    var fileName: String
    var filePath: String
    var kind: DocumentKind
    var byteSize: Int64
    var chunkCount: Int
    var status: IndexStatus
    var errorMessage: String?
    var indexedAt: Date?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        workspaceId: UUID,
        fileName: String,
        filePath: String,
        kind: DocumentKind,
        byteSize: Int64 = 0,
        chunkCount: Int = 0,
        status: IndexStatus = .pending,
        errorMessage: String? = nil,
        indexedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.fileName = fileName
        self.filePath = filePath
        self.kind = kind
        self.byteSize = byteSize
        self.chunkCount = chunkCount
        self.status = status
        self.errorMessage = errorMessage
        self.indexedAt = indexedAt
        self.createdAt = createdAt
    }
}

// MARK: - Chunk

struct DocumentChunk: Identifiable, Hashable, Codable {
    let id: UUID
    var documentId: UUID
    var workspaceId: UUID
    var chunkIndex: Int
    var content: String
    var tokenEstimate: Int
    var startOffset: Int
    var endOffset: Int
    var headingPath: String?

    init(
        id: UUID = UUID(),
        documentId: UUID,
        workspaceId: UUID,
        chunkIndex: Int,
        content: String,
        tokenEstimate: Int = 0,
        startOffset: Int = 0,
        endOffset: Int = 0,
        headingPath: String? = nil
    ) {
        self.id = id
        self.documentId = documentId
        self.workspaceId = workspaceId
        self.chunkIndex = chunkIndex
        self.content = content
        self.tokenEstimate = tokenEstimate > 0 ? tokenEstimate : max(1, content.count / 4)
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.headingPath = headingPath
    }
}

// MARK: - Retrieval

struct RetrievedChunk: Identifiable, Hashable {
    let id: UUID
    let chunk: DocumentChunk
    let documentName: String
    let documentPath: String
    let vectorScore: Double
    let keywordScore: Double
    let hybridScore: Double

    init(chunk: DocumentChunk, documentName: String, documentPath: String, vectorScore: Double, keywordScore: Double, hybridScore: Double) {
        self.id = chunk.id
        self.chunk = chunk
        self.documentName = documentName
        self.documentPath = documentPath
        self.vectorScore = vectorScore
        self.keywordScore = keywordScore
        self.hybridScore = hybridScore
    }
}

// MARK: - Chat

enum MessageRole: String, Codable {
    case user, assistant, system
}

struct ChatMessage: Identifiable, Hashable, Codable {
    let id: UUID
    var workspaceId: UUID
    var role: MessageRole
    var content: String
    var createdAt: Date
    /// Serialized retrieval context for assistant messages
    var contextJSON: String?
    var modelName: String?
    var usedLocalLLM: Bool

    init(
        id: UUID = UUID(),
        workspaceId: UUID,
        role: MessageRole,
        content: String,
        createdAt: Date = Date(),
        contextJSON: String? = nil,
        modelName: String? = nil,
        usedLocalLLM: Bool = false
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.contextJSON = contextJSON
        self.modelName = modelName
        self.usedLocalLLM = usedLocalLLM
    }
}

// MARK: - Settings

enum InferenceBackend: String, Codable, CaseIterable, Identifiable {
    case auto
    case ollama
    case extractive

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto (Ollama if available)"
        case .ollama: return "Ollama (localhost)"
        case .extractive: return "Extractive (no LLM)"
        }
    }
}

struct AppPreferences: Codable {
    var chunkSizeTokens: Int = 768
    var chunkOverlapTokens: Int = 96
    var topK: Int = 6
    var hybridAlpha: Double = 0.65 // weight for vector vs keyword
    var systemPrompt: String = AppPreferences.defaultSystemPrompt
    var temperature: Double = 0.2
    var maxContextTokens: Int = 4096
    var inferenceBackend: InferenceBackend = .auto
    var ollamaBaseURL: String = "http://127.0.0.1:11434"
    var ollamaModel: String = "gemma4:e4b"
    var allowLocalhostOnly: Bool = true

    static let defaultSystemPrompt = """
    You are NeuralKE, an on-device research assistant. Answer ONLY using the provided context chunks from the user's local documents. \
    If the context is insufficient, say so clearly. Cite sources by file name and chunk index. Never invent facts outside the context. \
    Be precise, structured, and professional.

    Format every answer in clean Markdown:
    - Use ## / ### headings for sections
    - Use bullet or numbered lists for key points
    - Use **bold** for emphasis and `inline code` for identifiers
    - Use fenced code blocks (```) for multi-line code or excerpts
    - Use > blockquotes for direct quotes from sources
    - End with a short **Sources** list when citing documents
    """
}

// MARK: - Index Health

struct IndexHealth: Hashable {
    var documentCount: Int
    var chunkCount: Int
    var readyDocuments: Int
    var failedDocuments: Int
    var pendingDocuments: Int
    var totalBytes: Int64
    var embeddingDimension: Int
    var databasePath: String
}
