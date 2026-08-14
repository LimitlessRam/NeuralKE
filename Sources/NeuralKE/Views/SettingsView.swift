import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var prefs: PreferencesStore

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            promptsTab
                .tabItem { Label("Prompts", systemImage: "text.quote") }

            aboutTab
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 540, height: 460)
        .onAppear {
            Task { await state.refreshOllamaStatus() }
        }
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section {
                Picker("Backend", selection: $prefs.preferences.inferenceBackend) {
                    ForEach(InferenceBackend.allCases) { b in
                        Text(b.displayName).tag(b)
                    }
                }

                TextField("Ollama Base URL", text: $prefs.preferences.ollamaBaseURL)
                    .textFieldStyle(.roundedBorder)

                if state.ollamaModels.isEmpty {
                    TextField("Model name", text: $prefs.preferences.ollamaModel)
                        .textFieldStyle(.roundedBorder)
                } else {
                    Picker("Model", selection: $prefs.preferences.ollamaModel) {
                        ForEach(state.ollamaModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                }

                HStack {
                    Button("Check Ollama Status") {
                        Task { await state.refreshOllamaStatus() }
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(state.ollamaAvailable ? NKETheme.privacyGreen : Color.secondary)
                            .frame(width: 8, height: 8)
                        Text(state.ollamaAvailable ? "Connected" : "Not available")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Inference Backend")
            } footer: {
                Text("Only localhost is allowed. NeuralKE never calls external cloud APIs.")
            }

            Section("Chunking") {
                Stepper(
                    "Chunk size: \(prefs.preferences.chunkSizeTokens) tokens",
                    value: $prefs.preferences.chunkSizeTokens,
                    in: 256...2048,
                    step: 64
                )
                Stepper(
                    "Overlap: \(prefs.preferences.chunkOverlapTokens) tokens",
                    value: $prefs.preferences.chunkOverlapTokens,
                    in: 0...512,
                    step: 16
                )
            }

            Section("Retrieval") {
                Stepper("Top-K: \(prefs.preferences.topK)", value: $prefs.preferences.topK, in: 1...20)
                HStack {
                    Text("Hybrid alpha")
                    Slider(value: $prefs.preferences.hybridAlpha, in: 0...1)
                        .tint(NKETheme.accent)
                    Text(String(format: "%.2f", prefs.preferences.hybridAlpha))
                        .monospacedDigit()
                        .frame(width: 40)
                }
            }

            Section("Security") {
                Toggle("Allow localhost only (recommended)", isOn: $prefs.preferences.allowLocalhostOnly)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Prompts

    private var promptsTab: some View {
        Form {
            Section("System Prompt") {
                TextEditor(text: $prefs.preferences.systemPrompt)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 200)
                Button("Reset to Default") {
                    prefs.resetSystemPrompt()
                }
            }
            Section("Sampling") {
                HStack {
                    Text("Temperature")
                    Slider(value: $prefs.preferences.temperature, in: 0...1.5, step: 0.05)
                        .tint(NKETheme.accent)
                    Text(String(format: "%.2f", prefs.preferences.temperature))
                        .monospacedDigit()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - About

    private var aboutTab: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    BrandMark(size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Neural Knowledge Engine")
                            .font(.headline)
                        Text("On-device RAG for Apple Silicon")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Details") {
                LabeledContent("Version", value: "0.1.0-beta")
                LabeledContent("Platform", value: "macOS 14+ · Apple Silicon")
                LabeledContent("Data location") {
                    Text(AppPaths.applicationSupport.path)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }

            Section("Architecture") {
                Text("SwiftUI · SQLite + FTS5 · Apple NaturalLanguage · Optional Ollama (loopback)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
