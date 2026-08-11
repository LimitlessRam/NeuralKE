import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct DocumentsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var ui = DocumentsUIState.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { ui.isTargeted },
            set: { newValue in
                Motion.run(.quick) { ui.isTargeted = newValue }
            }
        )) { providers in
            handleDrop(providers)
        }
        .overlay {
            if ui.isTargeted {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        NKETheme.softBrandGradient,
                        style: StrokeStyle(lineWidth: 2.5, dash: [10, 6])
                    )
                    .padding(14)
                    .background {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(NKETheme.accent.opacity(0.07))
                            .padding(14)
                    }
                    .transition(Motion.dropOverlay)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            SectionHeader(
                title: "Documents",
                subtitle: "Local ingestion · PDF, DocX, Markdown, code, ePub",
                systemImage: "doc.on.doc.fill"
            )

            Spacer()

            if state.ingestion.isIndexing {
                VStack(alignment: .trailing, spacing: 4) {
                    ProgressView(value: state.ingestion.progressValue)
                        .frame(width: 160)
                        .tint(NKETheme.accent)
                        .animation(Motion.gentle, value: state.ingestion.progressValue)
                    Text(state.ingestion.progressLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
                .transition(Motion.chip)
            }

            Button {
                state.importFiles()
            } label: {
                Label("Import…", systemImage: "plus")
            }
            .buttonStyle(PremiumPrimaryButtonStyle())
            .disabled(state.ingestion.isIndexing)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background { GlassBarBackground() }
        .animation(Motion.panel, value: state.ingestion.isIndexing)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if state.documents.isEmpty {
            dropZone
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(state.documents) { doc in
                        DocumentCard(doc: doc) {
                            Motion.run(.layout) {
                                state.removeDocument(doc)
                            }
                        } onReindex: {
                            state.reindex(doc)
                        } onReveal: {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: doc.filePath)])
                        }
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 8)),
                                removal: .opacity.combined(with: .scale(scale: 0.98))
                            )
                        )
                    }
                }
                .padding(20)
                .animation(Motion.panel, value: state.documents.map(\.id))
            }
        }
    }

    private var dropZone: some View {
        VStack {
            Spacer()
            EmptyStatePanel(
                icon: "arrow.down.doc.fill",
                title: "Drop files or folders here",
                message: "Supported: PDF, Word (.docx), Markdown, plain text, source code, ePub. Everything stays on this Mac.",
                primaryTitle: "Choose Files…",
                primaryAction: { state.importFiles() }
            )
            Spacer()
        }
        .padding(24)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    urls.append(url)
                } else if let url = item as? URL {
                    urls.append(url)
                }
            }
        }
        group.notify(queue: .main) {
            state.importDroppedURLs(urls)
        }
        return true
    }
}

// MARK: - Document card

struct DocumentCard: View {
    let doc: IndexedDocument
    var onDelete: () -> Void
    var onReindex: () -> Void
    var onReveal: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            // Kind glyph
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(NKETheme.accent.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: doc.kind.systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(NKETheme.softBrandGradient)
                    .symbolRenderingMode(.hierarchical)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(doc.fileName)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    statusChip
                    metaPill(ByteCountFormatter.string(fromByteCount: doc.byteSize, countStyle: .file))
                    if doc.chunkCount > 0 {
                        metaPill("\(doc.chunkCount) chunks")
                    }
                }

                if let err = doc.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(NKETheme.danger)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Menu {
                Button("Reveal in Finder", action: onReveal)
                Button("Re-index", action: onReindex)
                Divider()
                Button("Remove from Index", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .frame(width: 32)
        }
        .padding(14)
        .background { GlassCardBackground(cornerRadius: 14) }
    }

    @ViewBuilder
    private var statusChip: some View {
        let (label, color, icon): (String, Color, String) = {
            switch doc.status {
            case .ready: return ("Ready", NKETheme.privacyGreen, "checkmark.circle.fill")
            case .indexing: return ("Indexing", NKETheme.accent, "arrow.triangle.2.circlepath")
            case .pending: return ("Pending", .secondary, "clock")
            case .failed: return ("Failed", NKETheme.danger, "exclamationmark.triangle.fill")
            }
        }()
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(label)
                .font(.caption2.weight(.bold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background {
            Capsule()
                .fill(color.opacity(0.14))
                .overlay { Capsule().strokeBorder(color.opacity(0.2), lineWidth: 0.5) }
        }
        .foregroundStyle(color)
    }

    private func metaPill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background { Capsule().fill(Color.primary.opacity(0.05)) }
    }
}
