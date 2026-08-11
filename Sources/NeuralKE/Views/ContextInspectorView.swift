import SwiftUI
import AppKit

struct ContextInspectorView: View {
    @ObservedObject var state: AppState
    @ObservedObject var prefs: PreferencesStore

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    promptCard
                    retrievalCard
                }
                .padding(20)
            }
        }
    }

    private var header: some View {
        HStack {
            SectionHeader(
                title: "Context Inspector",
                subtitle: "Transparent retrieval · every chunk used for the last query",
                systemImage: "eyeglasses"
            )
            Spacer()
            if !state.lastRetrieval.isEmpty {
                StatusChip(
                    title: "\(state.lastRetrieval.count) chunks",
                    systemImage: "square.stack.3d.up.fill",
                    color: NKETheme.accent
                )
                .transition(Motion.chip)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background { GlassBarBackground() }
        .animation(Motion.panel, value: state.lastRetrieval.count)
    }

    // MARK: - Prompt

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Prompt Inspector", systemImage: "slider.horizontal.3")
                .font(.headline)
                .foregroundStyle(.primary)

            Text("SYSTEM PROMPT")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)

            TextEditor(text: $prefs.preferences.systemPrompt)
                .font(.system(.caption, design: .monospaced))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110, maxHeight: 160)
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        }
                }

            HStack {
                Button("Reset Default") {
                    Motion.run(.quick) { prefs.resetSystemPrompt() }
                }
                .buttonStyle(PremiumSecondaryButtonStyle())
                Spacer()
            }

            HStack(spacing: 18) {
                controlColumn(
                    title: "Temperature",
                    value: String(format: "%.2f", prefs.preferences.temperature)
                ) {
                    Slider(value: $prefs.preferences.temperature, in: 0...1, step: 0.05)
                        .tint(NKETheme.accent)
                }
                controlColumn(title: "Top-K", value: "\(prefs.preferences.topK)") {
                    Slider(
                        value: Binding(
                            get: { Double(prefs.preferences.topK) },
                            set: { prefs.preferences.topK = Int($0) }
                        ),
                        in: 2...16,
                        step: 1
                    )
                    .tint(NKETheme.accent)
                }
                controlColumn(
                    title: "Hybrid α",
                    value: String(format: "%.2f", prefs.preferences.hybridAlpha)
                ) {
                    Slider(value: $prefs.preferences.hybridAlpha, in: 0...1, step: 0.05)
                        .tint(NKETheme.accentSecondary)
                        .help("Weight for vector similarity vs keyword (BM25)")
                }
            }
        }
        .padding(16)
        .background { GlassCardBackground(emphasized: true) }
    }

    private func controlColumn<Content: View>(
        title: String,
        value: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(NKETheme.accent)
            }
            content()
        }
    }

    // MARK: - Retrieval

    private var retrievalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Retrieved Chunks", systemImage: "doc.text.magnifyingglass")
                .font(.headline)

            if state.lastRetrieval.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(NKETheme.accent.opacity(0.5))
                    Text("Run a query in Chat to populate the context window.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Retrieved passages appear here with similarity scores and source links.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ForEach(Array(state.lastRetrieval.enumerated()), id: \.element.id) { idx, hit in
                    ChunkCard(index: idx + 1, hit: hit)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
        }
        .padding(16)
        .background { GlassCardBackground() }
        .animation(Motion.panel, value: state.lastRetrieval.map(\.id))
    }
}

// MARK: - Chunk card

struct ChunkCard: View {
    let index: Int
    let hit: RetrievedChunk
    @ObservedObject private var expand = ChunkExpandState.shared

    private var expanded: Bool {
        expand.isExpanded(hit.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("#\(index)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background {
                        Capsule()
                            .fill(NKETheme.accent.opacity(0.14))
                            .overlay { Capsule().strokeBorder(NKETheme.accent.opacity(0.2), lineWidth: 0.5) }
                    }
                    .foregroundStyle(NKETheme.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.documentName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("chunk \(hit.chunk.chunkIndex) · \(hit.chunk.tokenEstimate) tokens")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if !hit.documentPath.isEmpty {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: hit.documentPath)])
                    }
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(PremiumIconButtonStyle())
                .help("Reveal source file")
            }

            HStack(spacing: 12) {
                ScoreBar(label: "Hybrid", value: hit.hybridScore, color: NKETheme.accent)
                ScoreBar(label: "Vector", value: hit.vectorScore, color: NKETheme.accentSecondary)
                ScoreBar(label: "Keyword", value: hit.keywordScore, color: NKETheme.warningAmber)
            }

            Text(
                expanded
                    ? hit.chunk.content
                    : String(hit.chunk.content.prefix(280)) + (hit.chunk.content.count > 280 ? "…" : "")
            )
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .lineSpacing(2)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            }
            .animation(Motion.panel, value: expanded)

            Button {
                expand.toggle(hit.id)
            } label: {
                Label(
                    expanded ? "Collapse" : "Expand full chunk",
                    systemImage: expanded ? "chevron.up" : "chevron.down"
                )
                .font(.caption.weight(.medium))
            }
            .buttonStyle(QuietButtonStyle())
            .foregroundStyle(NKETheme.accent)
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.025))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
        }
    }
}
