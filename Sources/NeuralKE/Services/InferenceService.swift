import Foundation

/// Local inference backends. Network is restricted to loopback (Ollama) only.
final class InferenceService {
    static let shared = InferenceService()

    private init() {}

    struct GenerationResult {
        let text: String
        let modelName: String
        let usedLocalLLM: Bool
    }

    enum InferenceError: LocalizedError {
        case ollamaUnavailable(String)
        case networkBlocked
        case emptyResponse(String)
        case modelNotFound(String)

        var errorDescription: String? {
            switch self {
            case .ollamaUnavailable(let s): return s
            case .networkBlocked: return "Network blocked — only localhost is permitted"
            case .emptyResponse(let s): return "Model returned an empty response (\(s))"
            case .modelNotFound(let s): return "Model not found: \(s)"
            }
        }
    }

    func generate(
        query: String,
        context: [RetrievedChunk],
        preferences: AppPreferences
    ) async throws -> GenerationResult {
        let backend = await resolveBackend(preferences)

        switch backend {
        case .ollama:
            do {
                return try await callOllama(query: query, context: context, preferences: preferences)
            } catch {
                // Graceful fallback to extractive — keep the error accurate
                let extractive = extractiveAnswer(query: query, context: context)
                return GenerationResult(
                    text: extractive + "\n\n---\n_Note: Local LLM call failed (\(error.localizedDescription)). Showing retrieved chunks only._",
                    modelName: "extractive-fallback",
                    usedLocalLLM: false
                )
            }
        case .extractive, .auto:
            return GenerationResult(
                text: extractiveAnswer(query: query, context: context),
                modelName: "extractive",
                usedLocalLLM: false
            )
        }
    }

    func checkOllama(baseURL: String) async -> (available: Bool, models: [String]) {
        guard isLocalhost(baseURL) else { return (false, []) }
        guard let url = URL(string: normalizedBase(baseURL) + "/api/tags") else {
            return (false, [])
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return (false, [])
            }
            struct Tags: Decodable {
                struct Model: Decodable { let name: String }
                let models: [Model]?
            }
            let tags = try JSONDecoder().decode(Tags.self, from: data)
            return (true, tags.models?.map(\.name) ?? [])
        } catch {
            return (false, [])
        }
    }

    // MARK: - Backend resolution

    private func resolveBackend(_ prefs: AppPreferences) async -> InferenceBackend {
        switch prefs.inferenceBackend {
        case .extractive:
            return .extractive
        case .ollama:
            return .ollama
        case .auto:
            let status = await checkOllama(baseURL: prefs.ollamaBaseURL)
            return status.available ? .ollama : .extractive
        }
    }

    // MARK: - Ollama

    private func callOllama(
        query: String,
        context: [RetrievedChunk],
        preferences: AppPreferences
    ) async throws -> GenerationResult {
        guard isLocalhost(preferences.ollamaBaseURL) else {
            throw InferenceError.networkBlocked
        }

        // Resolve model: prefer configured name; if missing, first installed model.
        let model = try await resolveModel(preferences: preferences)

        let contextBlock = formatContext(context, maxTokens: preferences.maxContextTokens)
        let system = preferences.systemPrompt
        let userPrompt = """
        ## Retrieved Context
        \(contextBlock.isEmpty ? "(no chunks retrieved)" : contextBlock)

        ## Question
        \(query)

        ## Instructions
        Answer using only the context above. Cite sources as [filename #chunkIndex]. \
        If context is insufficient, say so. Be concise and structured.

        Respond in Markdown: headings, bullet lists, **bold**, `code`, and fenced code blocks when useful.
        """

        // Prefer /api/chat; fall back to /api/generate if content is empty.
        do {
            let text = try await chatCompletion(
                baseURL: preferences.ollamaBaseURL,
                model: model,
                system: system,
                user: userPrompt,
                temperature: preferences.temperature
            )
            return GenerationResult(text: text, modelName: model, usedLocalLLM: true)
        } catch InferenceError.emptyResponse {
            let text = try await generateCompletion(
                baseURL: preferences.ollamaBaseURL,
                model: model,
                system: system,
                user: userPrompt,
                temperature: preferences.temperature
            )
            return GenerationResult(text: text, modelName: model, usedLocalLLM: true)
        }
    }

    private func resolveModel(preferences: AppPreferences) async throws -> String {
        let status = await checkOllama(baseURL: preferences.ollamaBaseURL)
        guard status.available else {
            throw InferenceError.ollamaUnavailable("Ollama is not reachable at \(preferences.ollamaBaseURL)")
        }
        let requested = preferences.ollamaModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if status.models.contains(requested) {
            return requested
        }
        // Allow tag-less match: "gemma4" matches "gemma4:e4b"
        if let fuzzy = status.models.first(where: {
            $0 == requested
                || $0.hasPrefix(requested + ":")
                || $0.split(separator: ":").first.map(String.init) == requested
        }) {
            return fuzzy
        }
        if let first = status.models.first {
            return first
        }
        throw InferenceError.modelNotFound(
            "No models installed. Run: ollama pull gemma4:e4b  (or llama3.2)"
        )
    }

    // MARK: - /api/chat

    private func chatCompletion(
        baseURL: String,
        model: String,
        system: String,
        user: String,
        temperature: Double
    ) async throws -> String {
        guard let url = URL(string: normalizedBase(baseURL) + "/api/chat") else {
            throw InferenceError.ollamaUnavailable("Invalid base URL")
        }

        // `think: false` is critical for thinking models (gemma4, qwen3, etc.):
        // otherwise tokens can be spent on message.thinking with empty message.content.
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "stream": false,
            "think": false,
            "options": [
                "temperature": temperature,
                "num_predict": 2048
            ] as [String: Any]
        ]

        let data = try await postJSON(url: url, body: body)
        return try extractChatText(from: data)
    }

    // MARK: - /api/generate fallback

    private func generateCompletion(
        baseURL: String,
        model: String,
        system: String,
        user: String,
        temperature: Double
    ) async throws -> String {
        guard let url = URL(string: normalizedBase(baseURL) + "/api/generate") else {
            throw InferenceError.ollamaUnavailable("Invalid base URL")
        }

        let prompt = """
        ### System
        \(system)

        ### User
        \(user)

        ### Assistant
        """

        let body: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "system": system,
            "stream": false,
            "think": false,
            "options": [
                "temperature": temperature,
                "num_predict": 2048
            ] as [String: Any]
        ]

        let data = try await postJSON(url: url, body: body)
        return try extractGenerateText(from: data)
    }

    // MARK: - HTTP

    private func postJSON(url: URL, body: [String: Any]) async throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: body, options: [])
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 600
        request.httpBody = json

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw InferenceError.ollamaUnavailable("Request failed: \(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw InferenceError.ollamaUnavailable("No HTTP response from Ollama")
        }

        // Ollama returns JSON errors with 404/500
        if http.statusCode != 200 {
            let errText = String(data: data, encoding: .utf8) ?? ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? String {
                if err.localizedCaseInsensitiveContains("not found") {
                    throw InferenceError.modelNotFound(err)
                }
                throw InferenceError.ollamaUnavailable("HTTP \(http.statusCode): \(err)")
            }
            throw InferenceError.ollamaUnavailable("HTTP \(http.statusCode): \(errText.prefix(300))")
        }

        // Some builds embed error in 200 body
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String, !err.isEmpty {
            if err.localizedCaseInsensitiveContains("not found") {
                throw InferenceError.modelNotFound(err)
            }
            throw InferenceError.ollamaUnavailable(err)
        }

        return data
    }

    // MARK: - Response parsing

    private func extractChatText(from data: Data) throws -> String {
        // Flexible parse — thinking models may put answer in message.thinking
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InferenceError.emptyResponse("invalid JSON")
        }

        var candidates: [String] = []

        if let message = root["message"] as? [String: Any] {
            if let content = message["content"] as? String {
                candidates.append(content)
            }
            // Thinking models (gemma4, deepseek-r1, qwen3, …)
            if let thinking = message["thinking"] as? String {
                candidates.append(thinking)
            }
            if let reasoning = message["reasoning"] as? String {
                candidates.append(reasoning)
            }
        }
        if let response = root["response"] as? String {
            candidates.append(response)
        }

        // Prefer non-empty content first, then thinking
        if let message = root["message"] as? [String: Any],
           let content = message["content"] as? String,
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for c in candidates {
            let t = c.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                // If we only have thinking, strip "Thinking Process:" scaffolding when possible
                return sanitizeThinkingFallback(t)
            }
        }

        let preview = String(data: data, encoding: .utf8).map { String($0.prefix(200)) } ?? "no body"
        throw InferenceError.emptyResponse(preview)
    }

    private func extractGenerateText(from data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InferenceError.emptyResponse("invalid JSON")
        }
        if let response = root["response"] as? String,
           !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return response.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Some models put thinking at top level
        if let thinking = root["thinking"] as? String,
           !thinking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return sanitizeThinkingFallback(thinking)
        }
        let preview = String(data: data, encoding: .utf8).map { String($0.prefix(200)) } ?? "no body"
        throw InferenceError.emptyResponse(preview)
    }

    private func sanitizeThinkingFallback(_ text: String) -> String {
        // If the model dumped a chain-of-thought without a final answer, still show it
        // but prefer text after a common delimiter.
        let markers = ["Final Answer:", "### Answer", "## Answer", "Answer:"]
        for marker in markers {
            if let range = text.range(of: marker, options: .caseInsensitive) {
                let after = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !after.isEmpty { return String(after) }
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Context formatting

    private func formatContext(_ context: [RetrievedChunk], maxTokens: Int) -> String {
        guard !context.isEmpty else { return "" }
        var used = 0
        var parts: [String] = []
        for (i, hit) in context.enumerated() {
            let block = """
            [Source \(i + 1)] file=\(hit.documentName) chunk=\(hit.chunk.chunkIndex) score=\(String(format: "%.3f", hit.hybridScore))
            \(hit.chunk.content)
            """
            let tokens = TextMath.estimateTokens(block)
            if used + tokens > maxTokens && !parts.isEmpty {
                break
            }
            parts.append(block)
            used += tokens
        }
        return parts.joined(separator: "\n\n---\n\n")
    }

    // MARK: - Extractive fallback (always offline)

    private func extractiveAnswer(query: String, context: [RetrievedChunk]) -> String {
        guard !context.isEmpty else {
            return "No relevant passages found in the local index. Try adding more documents or rephrasing your question."
        }

        var lines: [String] = []
        lines.append("**Local synthesis** from \(context.count) retrieved passage\(context.count == 1 ? "" : "s") (extractive mode — no generative model):")
        lines.append("")
        lines.append("### Answer sketch")
        lines.append("Based on your indexed documents, the most relevant material for **“\(query)”** is:")
        lines.append("")

        for (i, hit) in context.enumerated() {
            let score = String(format: "%.0f%%", hit.hybridScore * 100)
            let snippet = hit.chunk.content
                .replacingOccurrences(of: "\n+", with: " ", options: .regularExpression)
            let clipped = snippet.count > 420 ? String(snippet.prefix(420)) + "…" : snippet
            lines.append("**\(i + 1). [\(hit.documentName) #\(hit.chunk.chunkIndex)]** · hybrid \(score)")
            lines.append("> \(clipped)")
            lines.append("")
        }

        lines.append("### Sources")
        for hit in context {
            lines.append("- `\(hit.documentName)` chunk \(hit.chunk.chunkIndex) · vector \(String(format: "%.2f", hit.vectorScore)) · keyword \(String(format: "%.2f", hit.keywordScore))")
        }

        lines.append("")
        lines.append("_Tip: Ensure Ollama is running (`ollama serve`) with a pulled model. NeuralKE will use it automatically on localhost._")

        return lines.joined(separator: "\n")
    }

    private func normalizedBase(_ baseURL: String) -> String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func isLocalhost(_ baseURL: String) -> Bool {
        guard let url = URL(string: baseURL), let host = url.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }
}
