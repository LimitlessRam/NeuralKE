import Foundation
import Combine
import AppKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var workspaces: [Workspace] = []
    @Published var selectedWorkspaceId: UUID?
    @Published var documents: [IndexedDocument] = []
    @Published var messages: [ChatMessage] = []
    @Published var lastRetrieval: [RetrievedChunk] = []
    @Published var isGenerating = false
    @Published var statusMessage: String = "Ready — all processing is local"
    @Published var ollamaAvailable = false
    @Published var ollamaModels: [String] = []
    @Published var indexHealth: IndexHealth?
    @Published var selectedSidebar: SidebarItem = .chat

    enum SidebarItem: String, CaseIterable, Identifiable {
        case chat, documents, inspector, index

        var id: String { rawValue }

        var title: String {
            switch self {
            case .chat: return "Chat"
            case .documents: return "Documents"
            case .inspector: return "Context"
            case .index: return "Index"
            }
        }

        var systemImage: String {
            switch self {
            case .chat: return "bubble.left.and.bubble.right"
            case .documents: return "doc.on.doc"
            case .inspector: return "eyeglasses"
            case .index: return "cylinder.split.1x2"
            }
        }
    }

    private let db = DatabaseService.shared
    let ingestion = IngestionService.shared
    let preferencesStore = PreferencesStore.shared

    private init() {
        reloadWorkspaces()
        if selectedWorkspaceId == nil, let first = workspaces.first {
            selectWorkspace(first.id)
        } else if workspaces.isEmpty {
            let ws = db.createWorkspace(name: "Default Workspace")
            reloadWorkspaces()
            selectWorkspace(ws.id)
        }
        Task { await refreshOllamaStatus() }
    }

    var selectedWorkspace: Workspace? {
        workspaces.first { $0.id == selectedWorkspaceId }
    }

    // MARK: - Workspaces

    func reloadWorkspaces() {
        workspaces = db.listWorkspaces()
    }

    func createWorkspace(name: String) {
        let ws = db.createWorkspace(name: name)
        reloadWorkspaces()
        selectWorkspace(ws.id)
    }

    func renameSelectedWorkspace(name: String) {
        guard let id = selectedWorkspaceId else { return }
        db.renameWorkspace(id: id, name: name)
        reloadWorkspaces()
    }

    func deleteWorkspace(id: UUID) {
        db.deleteWorkspace(id: id)
        reloadWorkspaces()
        if selectedWorkspaceId == id {
            selectedWorkspaceId = workspaces.first?.id
            if let sid = selectedWorkspaceId {
                selectWorkspace(sid)
            } else {
                let ws = db.createWorkspace(name: "Default Workspace")
                reloadWorkspaces()
                selectWorkspace(ws.id)
            }
        }
    }

    func selectWorkspace(_ id: UUID) {
        selectedWorkspaceId = id
        documents = db.listDocuments(workspaceId: id)
        messages = db.listMessages(workspaceId: id)
        lastRetrieval = []
        refreshHealth()
    }

    // MARK: - Documents

    func importFiles() {
        guard let workspaceId = selectedWorkspaceId else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Select documents or folders to index locally"
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true

        guard panel.runModal() == .OK else { return }
        Task {
            var files: [URL] = []
            for url in panel.urls {
                if url.hasDirectoryPath {
                    files.append(contentsOf: expandDirectory(url))
                } else {
                    files.append(url)
                }
            }
            await ingestion.ingest(
                urls: files,
                workspaceId: workspaceId,
                preferences: preferencesStore.preferences
            )
            documents = db.listDocuments(workspaceId: workspaceId)
            reloadWorkspaces()
            refreshHealth()
            statusMessage = "Indexed \(files.count) item(s) — zero network calls"
        }
    }

    func importDroppedURLs(_ urls: [URL]) {
        guard let workspaceId = selectedWorkspaceId else { return }
        Task {
            var files: [URL] = []
            for url in urls {
                if url.hasDirectoryPath {
                    files.append(contentsOf: expandDirectory(url))
                } else {
                    files.append(url)
                }
            }
            await ingestion.ingest(
                urls: files,
                workspaceId: workspaceId,
                preferences: preferencesStore.preferences
            )
            documents = db.listDocuments(workspaceId: workspaceId)
            reloadWorkspaces()
            refreshHealth()
        }
    }

    func removeDocument(_ doc: IndexedDocument) {
        db.deleteDocument(id: doc.id)
        if let id = selectedWorkspaceId {
            documents = db.listDocuments(workspaceId: id)
            reloadWorkspaces()
            refreshHealth()
        }
    }

    func reindex(_ doc: IndexedDocument) {
        Task {
            await ingestion.reindexDocument(id: doc.id, preferences: preferencesStore.preferences)
            if let id = selectedWorkspaceId {
                documents = db.listDocuments(workspaceId: id)
                reloadWorkspaces()
                refreshHealth()
            }
        }
    }

    private func expandDirectory(_ dir: URL) -> [URL] {
        let allowed = Set([
            "pdf", "docx", "doc", "md", "markdown", "txt", "rtf", "csv", "tsv",
            "swift", "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "kt",
            "c", "cpp", "h", "hpp", "m", "mm", "rb", "php", "cs", "sql",
            "html", "css", "json", "yaml", "yml", "toml", "xml", "epub", "log"
        ])
        var result: [URL] = []
        if let enumr = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let file as URL in enumr {
                if allowed.contains(file.pathExtension.lowercased()) {
                    result.append(file)
                }
            }
        }
        return result
    }

    // MARK: - Chat / RAG

    func sendQuery(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let workspaceId = selectedWorkspaceId else { return }
        guard !isGenerating else { return }

        let userMsg = ChatMessage(workspaceId: workspaceId, role: .user, content: trimmed)
        db.insertMessage(userMsg)
        Motion.run(.settle) {
            messages.append(userMsg)
            isGenerating = true
        }
        statusMessage = "Retrieving local context…"

        Task {
            // Refresh model list so a newly pulled Ollama model is picked up
            await refreshOllamaStatus()
            let prefs = preferencesStore.preferences
            let hits = SearchService.shared.search(
                query: trimmed,
                workspaceId: workspaceId,
                topK: prefs.topK,
                alpha: prefs.hybridAlpha
            )
            lastRetrieval = hits
            let modelHint = ollamaAvailable ? prefs.ollamaModel : "extractive"
            statusMessage = hits.isEmpty
                ? "No chunks matched — answering via \(modelHint)…"
                : "Generating with \(hits.count) chunk(s) via \(modelHint)…"

            do {
                let result = try await InferenceService.shared.generate(
                    query: trimmed,
                    context: hits,
                    preferences: preferencesStore.preferences
                )

                let contextPayload = encodeContext(hits)
                let assistant = ChatMessage(
                    workspaceId: workspaceId,
                    role: .assistant,
                    content: result.text,
                    contextJSON: contextPayload,
                    modelName: result.modelName,
                    usedLocalLLM: result.usedLocalLLM
                )
                db.insertMessage(assistant)
                Motion.run(.settle) {
                    messages.append(assistant)
                    isGenerating = false
                }
                statusMessage = result.usedLocalLLM
                    ? "Answered via local Ollama · \(result.modelName)"
                    : "Answered extractively · 100% offline"
            } catch {
                let err = ChatMessage(
                    workspaceId: workspaceId,
                    role: .assistant,
                    content: "Error: \(error.localizedDescription)",
                    modelName: "error"
                )
                db.insertMessage(err)
                Motion.run(.settle) {
                    messages.append(err)
                    isGenerating = false
                }
                statusMessage = "Error during generation"
            }

            if isGenerating {
                Motion.run(.fade) { isGenerating = false }
            }
            db.touchWorkspace(id: workspaceId)
            reloadWorkspaces()
        }
    }

    func clearChat() {
        guard let id = selectedWorkspaceId else { return }
        db.clearMessages(workspaceId: id)
        messages = []
        lastRetrieval = []
    }

    /// Re-run the user query that preceded an assistant message (or the message itself if user).
    func regenerate(from message: ChatMessage) {
        guard !isGenerating else { return }
        var query: String?
        if message.role == .user {
            query = message.content
        } else if let idx = messages.firstIndex(where: { $0.id == message.id }) {
            // Walk backward for nearest user message
            var i = idx - 1
            while i >= 0 {
                if messages[i].role == .user {
                    query = messages[i].content
                    break
                }
                i -= 1
            }
        }
        guard let query, !query.isEmpty else { return }
        sendQuery(query)
    }

    /// Put a user message back into the composer for editing.
    func editUserMessage(_ message: ChatMessage) {
        guard message.role == .user else { return }
        ChatUIState.shared.draft = message.content
        selectedSidebar = .chat
    }

    private func encodeContext(_ hits: [RetrievedChunk]) -> String? {
        struct Payload: Codable {
            struct Item: Codable {
                let documentName: String
                let path: String
                let chunkIndex: Int
                let hybridScore: Double
                let vectorScore: Double
                let keywordScore: Double
                let preview: String
            }
            let items: [Item]
        }
        let payload = Payload(items: hits.map {
            .init(
                documentName: $0.documentName,
                path: $0.documentPath,
                chunkIndex: $0.chunk.chunkIndex,
                hybridScore: $0.hybridScore,
                vectorScore: $0.vectorScore,
                keywordScore: $0.keywordScore,
                preview: String($0.chunk.content.prefix(500))
            )
        })
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Status

    func refreshOllamaStatus() async {
        let prefs = preferencesStore.preferences
        let result = await InferenceService.shared.checkOllama(baseURL: prefs.ollamaBaseURL)
        ollamaAvailable = result.available
        ollamaModels = result.models
        if result.available && !result.models.isEmpty {
            let current = prefs.ollamaModel
            let exact = result.models.contains(current)
            let fuzzy = result.models.contains {
                $0.hasPrefix(current + ":")
                    || $0.split(separator: ":").first.map(String.init) == current
            }
            if !exact && !fuzzy {
                preferencesStore.preferences.ollamaModel = result.models[0]
            }
        }
    }

    func refreshHealth() {
        indexHealth = db.indexHealth(workspaceId: selectedWorkspaceId)
    }
}
