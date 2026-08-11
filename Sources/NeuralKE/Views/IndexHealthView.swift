import SwiftUI
import AppKit

struct IndexHealthView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let health = state.indexHealth {
                        metricsGrid(health)
                        databaseCard(health)
                        runtimeCard
                        privacyCard
                    } else {
                        HStack {
                            Spacer()
                            ProgressView("Loading index health…")
                                .padding(40)
                            Spacer()
                        }
                    }
                }
                .padding(20)
            }
        }
        .onAppear {
            state.refreshHealth()
        }
    }

    private var header: some View {
        HStack {
            SectionHeader(
                title: "Index Audit",
                subtitle: "Vector index health · local storage · rebuild controls",
                systemImage: "cylinder.split.1x2.fill"
            )
            Spacer()
            Button {
                Motion.run(.quick) {
                    state.refreshHealth()
                }
                Task { await state.refreshOllamaStatus() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(PremiumSecondaryButtonStyle())
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background { GlassBarBackground() }
    }

    private func metricsGrid(_ health: IndexHealth) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
            spacing: 12
        ) {
            metric("Documents", "\(health.documentCount)", "doc.on.doc.fill", NKETheme.accent)
            metric("Chunks", "\(health.chunkCount)", "square.stack.3d.up.fill", NKETheme.accentSecondary)
            metric("Ready", "\(health.readyDocuments)", "checkmark.seal.fill", NKETheme.privacyGreen)
            metric("Failed", "\(health.failedDocuments)", "exclamationmark.triangle.fill", NKETheme.danger)
            metric("Pending", "\(health.pendingDocuments)", "clock.fill", NKETheme.warningAmber)
            metric(
                "Storage",
                ByteCountFormatter.string(fromByteCount: health.totalBytes, countStyle: .file),
                "internaldrive.fill",
                NKETheme.accentTertiary
            )
            metric("Embed dim", "\(health.embeddingDimension)", "point.3.connected.trianglepath.dotted", NKETheme.accent)
            metric(
                "Embedding",
                EmbeddingService.shared.isAvailable ? "NL (Apple)" : "Hashing",
                "cpu.fill",
                NKETheme.accentSecondary
            )
        }
    }

    private func metric(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 28, height: 28)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(color.opacity(0.12))
                    }
                Spacer()
            }
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassCardBackground(cornerRadius: 14, tint: color) }
    }

    private func databaseCard(_ health: IndexHealth) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Local Database", systemImage: "cylinder.fill")
                .font(.headline)

            Text(health.databasePath)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                }

            HStack(spacing: 10) {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: health.databasePath)])
                }
                .buttonStyle(PremiumSecondaryButtonStyle())

                Button("Open Support Folder") {
                    NSWorkspace.shared.open(AppPaths.applicationSupport)
                }
                .buttonStyle(PremiumSecondaryButtonStyle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassCardBackground() }
    }

    private var runtimeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Inference Runtime", systemImage: "bolt.horizontal.circle.fill")
                .font(.headline)

            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill((state.ollamaAvailable ? NKETheme.privacyGreen : NKETheme.warningAmber).opacity(0.2))
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(state.ollamaAvailable ? NKETheme.privacyGreen : NKETheme.warningAmber)
                        .frame(width: 7, height: 7)
                }

                Text(state.ollamaAvailable
                     ? "Ollama reachable on localhost"
                     : "Ollama not detected — using extractive mode")
                    .font(.callout)
            }

            if !state.ollamaModels.isEmpty {
                FlowChips(items: state.ollamaModels)
            } else {
                Text("Install Ollama and run `ollama pull gemma4:e4b` for generative answers. Traffic stays on 127.0.0.1.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassCardBackground() }
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Privacy Guarantees", systemImage: "lock.shield.fill")
                .font(.headline)
                .foregroundStyle(NKETheme.privacyGreen)

            VStack(alignment: .leading, spacing: 8) {
                bullet("Document parsing runs entirely in-process (PDFKit, local unzip).")
                bullet("Embeddings via Apple NaturalLanguage — never leave this Mac.")
                bullet("Vector + FTS indexes stored in Application Support SQLite.")
                bullet("Optional LLM: Ollama on loopback only; non-local hosts are blocked.")
                bullet("No telemetry, no cloud accounts, no external model APIs.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassCardBackground(tint: NKETheme.privacyGreen) }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(NKETheme.privacyGreen)
                .font(.caption)
                .padding(.top, 2)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Simple horizontal wrap of model chips.
struct FlowChips: View {
    let items: [String]

    var body: some View {
        // Adaptive grid keeps layout clean without complex flow layout
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption2.weight(.semibold).monospaced())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background {
                        Capsule()
                            .fill(NKETheme.accent.opacity(0.12))
                            .overlay {
                                Capsule().strokeBorder(NKETheme.accent.opacity(0.2), lineWidth: 0.5)
                            }
                    }
                    .foregroundStyle(NKETheme.accent)
            }
        }
    }
}
