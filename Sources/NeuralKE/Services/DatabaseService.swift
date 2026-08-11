import Foundation
import SQLite3

/// Lightweight SQLite wrapper — zero network, pure local file storage.
final class DatabaseService {
    static let shared = DatabaseService()

    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.neuralke.database", qos: .userInitiated)

    private init() {
        open()
        migrate()
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    // MARK: - Open / Migrate

    private func open() {
        let path = AppPaths.databaseURL.path
        if sqlite3_open(path, &db) != SQLITE_OK {
            fatalError("Unable to open database at \(path)")
        }
        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA foreign_keys=ON;")
    }

    private func migrate() {
        exec("""
        CREATE TABLE IF NOT EXISTS workspaces (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS documents (
            id TEXT PRIMARY KEY,
            workspace_id TEXT NOT NULL,
            file_name TEXT NOT NULL,
            file_path TEXT NOT NULL,
            kind TEXT NOT NULL,
            byte_size INTEGER NOT NULL DEFAULT 0,
            chunk_count INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL DEFAULT 'pending',
            error_message TEXT,
            indexed_at REAL,
            created_at REAL NOT NULL,
            FOREIGN KEY(workspace_id) REFERENCES workspaces(id) ON DELETE CASCADE
        );
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS chunks (
            id TEXT PRIMARY KEY,
            document_id TEXT NOT NULL,
            workspace_id TEXT NOT NULL,
            chunk_index INTEGER NOT NULL,
            content TEXT NOT NULL,
            token_estimate INTEGER NOT NULL,
            start_offset INTEGER NOT NULL DEFAULT 0,
            end_offset INTEGER NOT NULL DEFAULT 0,
            heading_path TEXT,
            FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE,
            FOREIGN KEY(workspace_id) REFERENCES workspaces(id) ON DELETE CASCADE
        );
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS messages (
            id TEXT PRIMARY KEY,
            workspace_id TEXT NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL,
            context_json TEXT,
            model_name TEXT,
            used_local_llm INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY(workspace_id) REFERENCES workspaces(id) ON DELETE CASCADE
        );
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_docs_ws ON documents(workspace_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_chunks_ws ON chunks(workspace_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_chunks_doc ON chunks(document_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_msg_ws ON messages(workspace_id);")

        // FTS5 full-text index for BM25-style keyword search
        exec("""
        CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
            chunk_id UNINDEXED,
            content,
            document_name UNINDEXED,
            tokenize='porter unicode61'
        );
        """)
    }

    // MARK: - Workspaces

    func listWorkspaces() -> [Workspace] {
        queue.sync {
            var rows: [Workspace] = []
            let sql = """
            SELECT w.id, w.name, w.created_at, w.updated_at,
                   (SELECT COUNT(*) FROM documents d WHERE d.workspace_id = w.id) AS doc_count,
                   (SELECT COUNT(*) FROM chunks c WHERE c.workspace_id = w.id) AS chunk_count
            FROM workspaces w
            ORDER BY w.updated_at DESC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(Workspace(
                    id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
                    name: colText(stmt, 1),
                    createdAt: Date(timeIntervalSince1970: colDouble(stmt, 2)),
                    updatedAt: Date(timeIntervalSince1970: colDouble(stmt, 3)),
                    documentCount: Int(colInt(stmt, 4)),
                    chunkCount: Int(colInt(stmt, 5))
                ))
            }
            return rows
        }
    }

    func createWorkspace(name: String) -> Workspace {
        let ws = Workspace(name: name)
        queue.sync {
            exec("""
            INSERT INTO workspaces (id, name, created_at, updated_at)
            VALUES ('\(ws.id.uuidString)', \(sqlQuote(ws.name)), \(ws.createdAt.timeIntervalSince1970), \(ws.updatedAt.timeIntervalSince1970));
            """)
        }
        return ws
    }

    func renameWorkspace(id: UUID, name: String) {
        queue.sync {
            exec("""
            UPDATE workspaces SET name = \(sqlQuote(name)), updated_at = \(Date().timeIntervalSince1970)
            WHERE id = '\(id.uuidString)';
            """)
        }
    }

    func deleteWorkspace(id: UUID) {
        // Clean embedding files for all chunks in workspace
        let chunkIds = listChunkIds(workspaceId: id)
        for cid in chunkIds {
            try? FileManager.default.removeItem(at: AppPaths.embeddingFile(for: cid))
        }
        queue.sync {
            exec("DELETE FROM chunks_fts WHERE chunk_id IN (SELECT id FROM chunks WHERE workspace_id = '\(id.uuidString)');")
            exec("DELETE FROM messages WHERE workspace_id = '\(id.uuidString)';")
            exec("DELETE FROM chunks WHERE workspace_id = '\(id.uuidString)';")
            exec("DELETE FROM documents WHERE workspace_id = '\(id.uuidString)';")
            exec("DELETE FROM workspaces WHERE id = '\(id.uuidString)';")
        }
    }

    func touchWorkspace(id: UUID) {
        queue.sync {
            exec("UPDATE workspaces SET updated_at = \(Date().timeIntervalSince1970) WHERE id = '\(id.uuidString)';")
        }
    }

    // MARK: - Documents

    func listDocuments(workspaceId: UUID) -> [IndexedDocument] {
        queue.sync {
            var rows: [IndexedDocument] = []
            let sql = """
            SELECT id, workspace_id, file_name, file_path, kind, byte_size, chunk_count,
                   status, error_message, indexed_at, created_at
            FROM documents WHERE workspace_id = '\(workspaceId.uuidString)'
            ORDER BY created_at DESC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let indexedAt: Date? = sqlite3_column_type(stmt, 9) == SQLITE_NULL
                    ? nil
                    : Date(timeIntervalSince1970: colDouble(stmt, 9))
                rows.append(IndexedDocument(
                    id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
                    workspaceId: UUID(uuidString: colText(stmt, 1)) ?? workspaceId,
                    fileName: colText(stmt, 2),
                    filePath: colText(stmt, 3),
                    kind: DocumentKind(rawValue: colText(stmt, 4)) ?? .other,
                    byteSize: colInt(stmt, 5),
                    chunkCount: Int(colInt(stmt, 6)),
                    status: IndexStatus(rawValue: colText(stmt, 7)) ?? .pending,
                    errorMessage: sqlite3_column_type(stmt, 8) == SQLITE_NULL ? nil : colText(stmt, 8),
                    indexedAt: indexedAt,
                    createdAt: Date(timeIntervalSince1970: colDouble(stmt, 10))
                ))
            }
            return rows
        }
    }

    func insertDocument(_ doc: IndexedDocument) {
        queue.sync {
            let err = doc.errorMessage.map { sqlQuote($0) } ?? "NULL"
            let indexed = doc.indexedAt.map { String($0.timeIntervalSince1970) } ?? "NULL"
            exec("""
            INSERT INTO documents (id, workspace_id, file_name, file_path, kind, byte_size, chunk_count, status, error_message, indexed_at, created_at)
            VALUES (
                '\(doc.id.uuidString)',
                '\(doc.workspaceId.uuidString)',
                \(sqlQuote(doc.fileName)),
                \(sqlQuote(doc.filePath)),
                '\(doc.kind.rawValue)',
                \(doc.byteSize),
                \(doc.chunkCount),
                '\(doc.status.rawValue)',
                \(err),
                \(indexed),
                \(doc.createdAt.timeIntervalSince1970)
            );
            """)
        }
    }

    func updateDocument(_ doc: IndexedDocument) {
        queue.sync {
            let err = doc.errorMessage.map { sqlQuote($0) } ?? "NULL"
            let indexed = doc.indexedAt.map { String($0.timeIntervalSince1970) } ?? "NULL"
            exec("""
            UPDATE documents SET
                chunk_count = \(doc.chunkCount),
                status = '\(doc.status.rawValue)',
                error_message = \(err),
                indexed_at = \(indexed)
            WHERE id = '\(doc.id.uuidString)';
            """)
            exec("UPDATE workspaces SET updated_at = \(Date().timeIntervalSince1970) WHERE id = '\(doc.workspaceId.uuidString)';")
        }
    }

    func deleteDocument(id: UUID) {
        let chunkIds = listChunkIds(documentId: id)
        for cid in chunkIds {
            try? FileManager.default.removeItem(at: AppPaths.embeddingFile(for: cid))
        }
        queue.sync {
            exec("DELETE FROM chunks_fts WHERE chunk_id IN (SELECT id FROM chunks WHERE document_id = '\(id.uuidString)');")
            exec("DELETE FROM chunks WHERE document_id = '\(id.uuidString)';")
            exec("DELETE FROM documents WHERE id = '\(id.uuidString)';")
        }
    }

    func document(id: UUID) -> IndexedDocument? {
        listDocumentsAll().first { $0.id == id }
    }

    private func listDocumentsAll() -> [IndexedDocument] {
        queue.sync {
            var rows: [IndexedDocument] = []
            let sql = """
            SELECT id, workspace_id, file_name, file_path, kind, byte_size, chunk_count,
                   status, error_message, indexed_at, created_at FROM documents;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let indexedAt: Date? = sqlite3_column_type(stmt, 9) == SQLITE_NULL
                    ? nil
                    : Date(timeIntervalSince1970: colDouble(stmt, 9))
                rows.append(IndexedDocument(
                    id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
                    workspaceId: UUID(uuidString: colText(stmt, 1)) ?? UUID(),
                    fileName: colText(stmt, 2),
                    filePath: colText(stmt, 3),
                    kind: DocumentKind(rawValue: colText(stmt, 4)) ?? .other,
                    byteSize: colInt(stmt, 5),
                    chunkCount: Int(colInt(stmt, 6)),
                    status: IndexStatus(rawValue: colText(stmt, 7)) ?? .pending,
                    errorMessage: sqlite3_column_type(stmt, 8) == SQLITE_NULL ? nil : colText(stmt, 8),
                    indexedAt: indexedAt,
                    createdAt: Date(timeIntervalSince1970: colDouble(stmt, 10))
                ))
            }
            return rows
        }
    }

    // MARK: - Chunks

    func insertChunks(_ chunks: [DocumentChunk], documentName: String) {
        queue.sync {
            for c in chunks {
                exec("""
                INSERT INTO chunks (id, document_id, workspace_id, chunk_index, content, token_estimate, start_offset, end_offset, heading_path)
                VALUES (
                    '\(c.id.uuidString)',
                    '\(c.documentId.uuidString)',
                    '\(c.workspaceId.uuidString)',
                    \(c.chunkIndex),
                    \(sqlQuote(c.content)),
                    \(c.tokenEstimate),
                    \(c.startOffset),
                    \(c.endOffset),
                    \(c.headingPath.map { sqlQuote($0) } ?? "NULL")
                );
                """)
                // FTS insert
                exec("""
                INSERT INTO chunks_fts (chunk_id, content, document_name)
                VALUES ('\(c.id.uuidString)', \(sqlQuote(c.content)), \(sqlQuote(documentName)));
                """)
            }
        }
    }

    func listChunks(workspaceId: UUID) -> [DocumentChunk] {
        queue.sync {
            fetchChunks(where: "workspace_id = '\(workspaceId.uuidString)' ORDER BY document_id, chunk_index")
        }
    }

    func listChunks(documentId: UUID) -> [DocumentChunk] {
        queue.sync {
            fetchChunks(where: "document_id = '\(documentId.uuidString)' ORDER BY chunk_index")
        }
    }

    func chunks(ids: [UUID]) -> [DocumentChunk] {
        guard !ids.isEmpty else { return [] }
        let inList = ids.map { "'\($0.uuidString)'" }.joined(separator: ",")
        return queue.sync {
            fetchChunks(where: "id IN (\(inList))")
        }
    }

    private func fetchChunks(where clause: String) -> [DocumentChunk] {
        var rows: [DocumentChunk] = []
        let sql = """
        SELECT id, document_id, workspace_id, chunk_index, content, token_estimate,
               start_offset, end_offset, heading_path
        FROM chunks WHERE \(clause);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(DocumentChunk(
                id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
                documentId: UUID(uuidString: colText(stmt, 1)) ?? UUID(),
                workspaceId: UUID(uuidString: colText(stmt, 2)) ?? UUID(),
                chunkIndex: Int(colInt(stmt, 3)),
                content: colText(stmt, 4),
                tokenEstimate: Int(colInt(stmt, 5)),
                startOffset: Int(colInt(stmt, 6)),
                endOffset: Int(colInt(stmt, 7)),
                headingPath: sqlite3_column_type(stmt, 8) == SQLITE_NULL ? nil : colText(stmt, 8)
            ))
        }
        return rows
    }

    func listChunkIds(workspaceId: UUID) -> [UUID] {
        queue.sync {
            var ids: [UUID] = []
            let sql = "SELECT id FROM chunks WHERE workspace_id = '\(workspaceId.uuidString)';"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let u = UUID(uuidString: colText(stmt, 0)) { ids.append(u) }
            }
            return ids
        }
    }

    func listChunkIds(documentId: UUID) -> [UUID] {
        queue.sync {
            var ids: [UUID] = []
            let sql = "SELECT id FROM chunks WHERE document_id = '\(documentId.uuidString)';"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let u = UUID(uuidString: colText(stmt, 0)) { ids.append(u) }
            }
            return ids
        }
    }

    /// Keyword / BM25-ish search via FTS5. Returns (chunkId, rank) where lower rank is better in FTS5.
    func ftsSearch(workspaceId: UUID, query: String, limit: Int) -> [(UUID, Double)] {
        let tokens = TextMath.tokenize(query)
        guard !tokens.isEmpty else { return [] }
        // Build FTS query: token1 OR token2 …
        let ftsQuery = tokens.map { $0.replacingOccurrences(of: "\"", with: "") }.joined(separator: " OR ")
        return queue.sync {
            var results: [(UUID, Double)] = []
            // Restrict to workspace via join
            let sql = """
            SELECT f.chunk_id, bm25(chunks_fts) AS rank
            FROM chunks_fts f
            JOIN chunks c ON c.id = f.chunk_id
            WHERE chunks_fts MATCH \(sqlQuote(ftsQuery))
              AND c.workspace_id = '\(workspaceId.uuidString)'
            ORDER BY rank
            LIMIT \(limit);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let id = UUID(uuidString: colText(stmt, 0)) {
                    // bm25 returns more-negative for better matches; convert to positive score
                    let rank = colDouble(stmt, 1)
                    let score = max(0, -rank)
                    results.append((id, score))
                }
            }
            return results
        }
    }

    // MARK: - Messages

    func listMessages(workspaceId: UUID) -> [ChatMessage] {
        queue.sync {
            var rows: [ChatMessage] = []
            let sql = """
            SELECT id, workspace_id, role, content, created_at, context_json, model_name, used_local_llm
            FROM messages WHERE workspace_id = '\(workspaceId.uuidString)'
            ORDER BY created_at ASC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(ChatMessage(
                    id: UUID(uuidString: colText(stmt, 0)) ?? UUID(),
                    workspaceId: UUID(uuidString: colText(stmt, 1)) ?? workspaceId,
                    role: MessageRole(rawValue: colText(stmt, 2)) ?? .user,
                    content: colText(stmt, 3),
                    createdAt: Date(timeIntervalSince1970: colDouble(stmt, 4)),
                    contextJSON: sqlite3_column_type(stmt, 5) == SQLITE_NULL ? nil : colText(stmt, 5),
                    modelName: sqlite3_column_type(stmt, 6) == SQLITE_NULL ? nil : colText(stmt, 6),
                    usedLocalLLM: colInt(stmt, 7) != 0
                ))
            }
            return rows
        }
    }

    func insertMessage(_ msg: ChatMessage) {
        queue.sync {
            exec("""
            INSERT INTO messages (id, workspace_id, role, content, created_at, context_json, model_name, used_local_llm)
            VALUES (
                '\(msg.id.uuidString)',
                '\(msg.workspaceId.uuidString)',
                '\(msg.role.rawValue)',
                \(sqlQuote(msg.content)),
                \(msg.createdAt.timeIntervalSince1970),
                \(msg.contextJSON.map { sqlQuote($0) } ?? "NULL"),
                \(msg.modelName.map { sqlQuote($0) } ?? "NULL"),
                \(msg.usedLocalLLM ? 1 : 0)
            );
            """)
        }
    }

    func clearMessages(workspaceId: UUID) {
        queue.sync {
            exec("DELETE FROM messages WHERE workspace_id = '\(workspaceId.uuidString)';")
        }
    }

    // MARK: - Health

    func indexHealth(workspaceId: UUID?) -> IndexHealth {
        queue.sync {
            let docWhere: String
            let chunkWhere: String
            if let id = workspaceId {
                docWhere = "WHERE workspace_id = '\(id.uuidString)'"
                chunkWhere = "WHERE workspace_id = '\(id.uuidString)'"
            } else {
                docWhere = ""
                chunkWhere = ""
            }

            func count(_ sql: String) -> Int {
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
                defer { sqlite3_finalize(stmt) }
                return sqlite3_step(stmt) == SQLITE_ROW ? Int(colInt(stmt, 0)) : 0
            }
            func sumBytes() -> Int64 {
                var stmt: OpaquePointer?
                let sql = "SELECT COALESCE(SUM(byte_size),0) FROM documents \(docWhere);"
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
                defer { sqlite3_finalize(stmt) }
                return sqlite3_step(stmt) == SQLITE_ROW ? colInt(stmt, 0) : 0
            }

            let statusPrefix = docWhere.isEmpty ? "WHERE" : "\(docWhere) AND"

            return IndexHealth(
                documentCount: count("SELECT COUNT(*) FROM documents \(docWhere);"),
                chunkCount: count("SELECT COUNT(*) FROM chunks \(chunkWhere);"),
                readyDocuments: count("SELECT COUNT(*) FROM documents \(statusPrefix) status = 'ready';"),
                failedDocuments: count("SELECT COUNT(*) FROM documents \(statusPrefix) status = 'failed';"),
                pendingDocuments: count("SELECT COUNT(*) FROM documents \(statusPrefix) status IN ('pending','indexing');"),
                totalBytes: sumBytes(),
                embeddingDimension: EmbeddingService.shared.dimension,
                databasePath: AppPaths.databaseURL.path
            )
        }
    }

    // MARK: - SQL helpers

    private func exec(_ sql: String) {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            // FTS match errors etc. — log quietly for non-critical
            #if DEBUG
            print("SQLite error: \(message)\nSQL: \(sql.prefix(200))")
            #endif
        }
    }

    private func sqlQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "''") + "'"
    }

    private func colText(_ stmt: OpaquePointer?, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    private func colInt(_ stmt: OpaquePointer?, _ i: Int32) -> Int64 {
        sqlite3_column_int64(stmt, i)
    }

    private func colDouble(_ stmt: OpaquePointer?, _ i: Int32) -> Double {
        sqlite3_column_double(stmt, i)
    }
}
