import SwiftUI
import AppKit

struct ChatView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var ui = ChatUIState.shared
    @ObservedObject private var motionPrefs = MotionPreferences.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                // Composer as safe-area inset so messages never sit under the input bar
                messageArea
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        composer
                    }
            }

            if let toast = ui.toastMessage {
                toastBanner(toast)
                    .padding(.bottom, 88)
                    .transition(Motion.toast)
                    .zIndex(10)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.selectedWorkspace?.name ?? "Workspace")
                    .font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    statusPulse
                    Text(state.statusMessage)
                        .font(Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .animation(Motion.anim(.crossfade, reduceMotion: motionPrefs.reduceMotion), value: state.statusMessage)
                }
            }

            Spacer()

            Group {
                if state.ollamaAvailable {
                    StatusChip(title: "Ollama", systemImage: "cpu", color: NKETheme.accent)
                } else {
                    StatusChip(title: "Extractive", systemImage: "doc.text.magnifyingglass", color: NKETheme.warningAmber)
                        .help("Install Ollama for generative answers. Retrieval still works fully offline.")
                }
            }
            .animation(Motion.anim(.fade, reduceMotion: motionPrefs.reduceMotion), value: state.ollamaAvailable)

            PrivacyBadge(compact: true)

            Button {
                ui.showClearConfirm = true
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(PremiumIconButtonStyle(isDestructive: true))
            .help("Clear chat history")
            .disabled(state.messages.isEmpty)
            .opacity(state.messages.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background { GlassBarBackground() }
        .alert("Clear chat history?", isPresented: $ui.showClearConfirm) {
            Button("Clear", role: .destructive) {
                Motion.run(.layout) { state.clearChat() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Messages in this workspace will be removed. Documents stay indexed.")
        }
    }

    private var statusPulse: some View {
        Circle()
            .fill(state.isGenerating ? NKETheme.accent : NKETheme.privacyGreen)
            .frame(width: 6, height: 6)
            .overlay {
                if state.isGenerating && !motionPrefs.reduceMotion {
                    Circle()
                        .stroke(NKETheme.accent.opacity(0.45), lineWidth: 1.5)
                        .scaleEffect(1.9)
                        .opacity(0.0)
                        .modifier(PulseModifier())
                }
            }
            .animation(Motion.anim(.crossfade, reduceMotion: motionPrefs.reduceMotion), value: state.isGenerating)
    }

    // MARK: - Messages

    private var messageArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if state.messages.isEmpty && !state.isGenerating {
                        emptyState
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                            .transition(.opacity)
                    }

                    ForEach(state.messages) { msg in
                        MessageBubble(
                            message: msg,
                            columnWidth: ui.chatColumnWidth,
                            onCopy: { copyMessage(msg) },
                            onCopyMarkdown: { copyMarkdown(msg) },
                            onRegenerate: { state.regenerate(from: msg) },
                            onEdit: { state.editUserMessage(msg) },
                            onShowInContext: {
                                if msg.contextJSON != nil {
                                    Motion.run(.layout) {
                                        state.selectedSidebar = .inspector
                                    }
                                }
                            }
                        )
                        .id(msg.id)
                        .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
                        .transition(
                            motionPrefs.reduceMotion
                                ? .opacity
                                : (msg.role == .user ? Motion.messageInUser : Motion.messageInAssistant)
                        )
                    }

                    if state.isGenerating {
                        thinkingRow
                            .id("generating")
                            .transition(motionPrefs.reduceMotion ? .opacity : Motion.expand)
                    }

                    // Anchor so scroll-to-end clears the last bubble fully
                    Color.clear
                        .frame(height: 8)
                        .id("chat-end")
                }
                .padding(.horizontal, ChatBubbleLayout.contentPaddingH)
                .padding(.top, 16)
                .padding(.bottom, 12)
                // Measure the column so every bubble uses the same adaptive max width while resizing
                .background {
                    GeometryReader { geo in
                        Color.clear
                            .preference(key: ChatColumnWidthKey.self, value: geo.size.width)
                    }
                }
            }
            .scrollIndicators(.automatic)
            .onPreferenceChange(ChatColumnWidthKey.self) { width in
                ui.updateChatColumnWidth(width)
            }
            .onChange(of: state.messages.count) { _, _ in
                scrollToBottom(proxy, animated: true)
            }
            .onChange(of: state.isGenerating) { _, generating in
                if generating { scrollToBottom(proxy, animated: true) }
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            if state.isGenerating {
                proxy.scrollTo("generating", anchor: .bottom)
            } else {
                proxy.scrollTo("chat-end", anchor: .bottom)
            }
        }
        // Two ticks: layout expands (sources / markdown) before scrolling
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                if animated && !motionPrefs.reduceMotion {
                    withAnimation(Motion.anim(.settle)) { action() }
                } else {
                    action()
                }
            }
        }
    }

    private var thinkingRow: some View {
        let maxCol = ChatBubbleLayout.columnMax(isUser: false, columnWidth: ui.chatColumnWidth)
        return HStack(alignment: .top, spacing: ChatBubbleLayout.avatarSpacing) {
            avatar(systemImage: "brain.head.profile", gradient: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("NeuralKE")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    TypingDotsView()
                    Text("Thinking on-device…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: NKETheme.bubbleRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: NKETheme.bubbleRadius, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5)
                        }
                }
            }
            .frame(maxWidth: maxCol, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        EmptyStatePanel(
            icon: "brain.head.profile",
            title: "Ask your private knowledge base",
            message: "Import contracts, research, or code. Answers render as formatted markdown with sources — nothing leaves this Mac.",
            primaryTitle: "Import Documents",
            primaryAction: {
                Motion.run(.layout) {
                    state.selectedSidebar = .documents
                }
                state.importFiles()
            },
            secondaryTitle: "Try a query",
            secondaryAction: {
                Motion.run(.quick) {
                    ui.draft = "Summarize the key points across my indexed documents."
                }
            }
        )
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)

            VStack(alignment: .leading, spacing: 6) {
                if ui.draft.isEmpty && !state.isGenerating && !state.messages.isEmpty {
                    suggestionChips
                        .transition(Motion.chip)
                }

                HStack(alignment: .center, spacing: 8) {
                    HStack(alignment: .center, spacing: 6) {
                        TextField("Ask your local knowledge base…", text: $ui.draft, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.callout)
                            .lineLimit(1...4)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !ui.draft.isEmpty {
                            Button {
                                Motion.run(.quick) { ui.draft = "" }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .transition(Motion.chip)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .frame(minHeight: 32)
                    .frame(maxWidth: .infinity)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                            }
                    }
                    .onSubmit { send() }

                    sendButton
                }

                HStack {
                    Text("⌘↵ send")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                    Spacer(minLength: 8)
                    Text("\(state.documents.filter { $0.status == .ready }.count) docs")
                        .font(Font.caption2.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Solid enough that chat text never shows through
            .background {
                Rectangle()
                    .fill(.regularMaterial)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.04))
                            .frame(height: 0.5)
                    }
            }
            .animation(
                Motion.anim(.layout, reduceMotion: motionPrefs.reduceMotion),
                value: ui.draft.isEmpty
            )
        }
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("Summarize") {
                    Motion.run(.quick) {
                        ui.draft = "Summarize the key points across my indexed documents."
                    }
                }
                chip("Sources") {
                    Motion.run(.quick) {
                        ui.draft = "What documents do I have indexed and what are they about?"
                    }
                }
                chip("Risks") {
                    Motion.run(.quick) {
                        ui.draft = "What risks, obligations, or compliance issues appear in the documents?"
                    }
                }
                chip("Explain simply") {
                    Motion.run(.quick) {
                        ui.draft = "Explain the main ideas in simple plain language."
                    }
                }
            }
        }
        .frame(height: 26)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background {
                    Capsule()
                        .fill(Color.primary.opacity(0.05))
                        .overlay {
                            Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                        }
                }
        }
        .buttonStyle(QuietButtonStyle())
        .foregroundStyle(.secondary)
    }

    private var sendButton: some View {
        let canSend = !ui.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.isGenerating
        return Button {
            send()
        } label: {
            ZStack {
                Circle()
                    .fill(canSend ? AnyShapeStyle(NKETheme.softBrandGradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                    .frame(width: 30, height: 30)
                    .shadow(color: canSend ? NKETheme.accent.opacity(0.28) : .clear, radius: 4, y: 1)

                if state.isGenerating {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(canSend ? .white : Color.secondary.opacity(0.4))
                }
            }
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(!canSend)
        .keyboardShortcut(.return, modifiers: [.command])
        .animation(Motion.anim(.quick, reduceMotion: motionPrefs.reduceMotion), value: canSend)
        .animation(Motion.anim(.quick, reduceMotion: motionPrefs.reduceMotion), value: state.isGenerating)
        .help("Send (⌘↵)")
    }

    private func send() {
        let text = ui.draft
        Motion.run(.quick) { ui.draft = "" }
        // Message list insertion animates via transition when messages updates
        state.sendQuery(text)
    }

    private func copyMessage(_ msg: ChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(msg.content, forType: .string)
        ui.showToast("Copied to clipboard")
    }

    private func copyMarkdown(_ msg: ChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(msg.content, forType: .string)
        ui.showToast("Markdown copied")
    }

    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(NKETheme.privacyGreen)
            Text(text)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            Capsule()
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }

    private func avatar(systemImage: String, gradient: Bool) -> some View {
        ZStack {
            Circle()
                .fill(gradient ? AnyShapeStyle(NKETheme.softBrandGradient) : AnyShapeStyle(NKETheme.accent.opacity(0.15)))
                .frame(width: 30, height: 30)
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(gradient ? .white : NKETheme.accent)
        }
    }
}

// MARK: - Status pulse

private struct PulseModifier: ViewModifier {
    @ObservedObject private var motionPrefs = MotionPreferences.shared

    func body(content: Content) -> some View {
        if motionPrefs.reduceMotion {
            content.opacity(0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let cycle = (sin(t * 2.6) + 1) / 2 // 0...1
                content
                    .scaleEffect(1.4 + cycle * 0.9)
                    .opacity(0.35 * (1 - cycle))
            }
        }
    }
}

// MARK: - Adaptive chat layout (resize-stable)

/// Single source of truth for bubble sizing so every message reflows the same way when the window resizes.
enum ChatBubbleLayout {
    static let contentPaddingH: CGFloat = 20
    static let avatar: CGFloat = 30
    static let avatarSpacing: CGFloat = 10
    /// Hard caps on wide panes (ChatGPT-style readable measure).
    static let userCap: CGFloat = 400
    static let assistantCap: CGFloat = 540
    static let minColumn: CGFloat = 160

    /// Max width of the message column (bubble + sources + actions), derived from live column width.
    static func columnMax(isUser: Bool, columnWidth: CGFloat) -> CGFloat {
        let chrome = avatar + avatarSpacing
        let usable = max(minColumn, columnWidth - chrome)
        // Opposite-side gutter scales with width; never locks at a rigid 120pt that breaks narrow layouts
        let gutterRatio: CGFloat = isUser ? 0.14 : 0.10
        let gutter = min(max(20, usable * gutterRatio), usable * 0.32)
        let available = max(minColumn, usable - gutter)
        let cap = isUser ? userCap : assistantCap
        return min(cap, available)
    }
}

private struct ChatColumnWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 640
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Message bubble

struct MessageBubble: View {
    let message: ChatMessage
    /// Live width of the chat column (from GeometryReader). Keeps max width consistent across resizes.
    var columnWidth: CGFloat
    var onCopy: () -> Void
    var onCopyMarkdown: () -> Void
    var onRegenerate: () -> Void
    var onEdit: () -> Void
    var onShowInContext: () -> Void

    @ObservedObject private var ui = ChatUIState.shared
    @ObservedObject private var motionPrefs = MotionPreferences.shared

    private var isUser: Bool { message.role == .user }
    private var showRaw: Bool { ui.rawViewMessageIds.contains(message.id) }
    private var sourcesExpanded: Bool { ui.expandedSourcesIds.contains(message.id) }
    private var sources: [SourceItem] { SourceItem.parse(message.contextJSON) }

    /// Adaptive max for this role + current window — recalculates every layout pass.
    private var columnMax: CGFloat {
        ChatBubbleLayout.columnMax(isUser: isUser, columnWidth: columnWidth)
    }

    var body: some View {
        HStack(alignment: .top, spacing: ChatBubbleLayout.avatarSpacing) {
            if isUser {
                Spacer(minLength: 0)
            }

            if !isUser {
                avatarAssistant
            }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
                if !isUser {
                    metaRow
                }

                messageBubble

                if !isUser && !sources.isEmpty {
                    sourcesPanel
                }

                actionBar

                Text(message.createdAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
            }
            // Constrain column only — children hug or fill within this cap
            .frame(maxWidth: columnMax, alignment: isUser ? .trailing : .leading)
            .layoutPriority(1)

            if isUser {
                avatarUser
            }

            if !isUser {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    /// User: hug short text, wrap at columnMax. Assistant: fill column for a stable markdown column.
    @ViewBuilder
    private var messageBubble: some View {
        Group {
            if isUser {
                Text(message.content)
                    .font(.callout)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background { bubbleBackground }
                    .modifier(ChatBubbleWidth(maxWidth: columnMax))
            } else if showRaw {
                Text(message.content)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: columnMax, alignment: .leading)
                    .background { bubbleBackground }
            } else {
                MarkdownView(markdown: message.content)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: columnMax, alignment: .leading)
                    .background { bubbleBackground }
            }
        }
        .animation(
            Motion.anim(.fade, reduceMotion: motionPrefs.reduceMotion),
            value: showRaw
        )
    }

    private var metaRow: some View {
        HStack(spacing: 5) {
            Text("NeuralKE")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let model = message.modelName {
                Text("· \(model)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if message.usedLocalLLM {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(NKETheme.privacyGreen)
                    .help("Generated via local LLM")
            }
            if !showRaw {
                Text("· Markdown")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 3) {
            actionButton(icon: "doc.on.doc", tip: "Copy", action: onCopy)

            if !isUser {
                actionButton(
                    icon: showRaw ? "text.badge.checkmark" : "chevron.left.forwardslash.chevron.right",
                    tip: showRaw ? "Rendered view" : "Raw markdown"
                ) {
                    ui.toggleRaw(message.id)
                }

                actionButton(icon: "arrow.clockwise", tip: "Regenerate", action: onRegenerate)

                if !sources.isEmpty {
                    actionButton(
                        icon: sourcesExpanded ? "link.circle.fill" : "link.circle",
                        tip: "Sources (\(sources.count))"
                    ) {
                        ui.toggleSources(message.id)
                    }

                    actionButton(icon: "eyeglasses", tip: "Open Context Inspector", action: onShowInContext)
                }
            } else {
                actionButton(icon: "pencil", tip: "Edit & resend", action: onEdit)
            }

            Menu {
                Button("Copy as Markdown", action: onCopyMarkdown)
                Button("Copy Plain Text", action: onCopy)
                if !isUser {
                    Divider()
                    Button("Regenerate Response", action: onRegenerate)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .frame(width: 22)
            .help("More")
        }
    }

    private func actionButton(icon: String, tip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background {
                    Circle().fill(Color.primary.opacity(0.05))
                }
                .contentShape(Circle())
        }
        .buttonStyle(QuietButtonStyle())
        .help(tip)
    }

    /// Chip when collapsed; expanded list tracks the same adaptive column as the answer bubble.
    private var sourcesPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                ui.toggleSources(message.id)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "link")
                        .font(.caption2.weight(.bold))
                    Text("\(sources.count) source\(sources.count == 1 ? "" : "s")")
                        .font(.caption2.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(sourcesExpanded ? 90 : 0))
                        .animation(Motion.anim(.quick, reduceMotion: motionPrefs.reduceMotion), value: sourcesExpanded)
                }
                .foregroundStyle(NKETheme.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background {
                    Capsule()
                        .fill(NKETheme.accent.opacity(0.12))
                        .overlay {
                            Capsule().strokeBorder(NKETheme.accent.opacity(0.18), lineWidth: 0.5)
                        }
                }
            }
            .buttonStyle(QuietButtonStyle())

            if sourcesExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(sources) { src in
                        sourceRow(src)
                    }
                }
                // Match answer column — maxWidth (not fixed width) so it shrinks with the window
                .frame(maxWidth: columnMax, alignment: .leading)
                .transition(Motion.expand)
            }
        }
        .frame(maxWidth: columnMax, alignment: .leading)
        .animation(
            Motion.anim(.layout, reduceMotion: motionPrefs.reduceMotion),
            value: sourcesExpanded
        )
    }

    private func sourceRow(_ src: SourceItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("#\(src.chunkIndex)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(NKETheme.accent)
                .frame(width: 36, alignment: .center)
                .padding(.vertical, 2)
                .background {
                    Capsule().fill(NKETheme.accent.opacity(0.12))
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(src.documentName)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !src.path.isEmpty {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: src.path)])
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .buttonStyle(QuietButtonStyle())
                        .foregroundStyle(.secondary)
                        .help("Reveal in Finder")
                    }
                }
                Text(src.preview)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: "hybrid %.0f%%", src.hybridScore * 100))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
        }
    }

    private var avatarAssistant: some View {
        ZStack {
            Circle()
                .fill(NKETheme.softBrandGradient)
                .frame(width: ChatBubbleLayout.avatar, height: ChatBubbleLayout.avatar)
                .shadow(color: NKETheme.accent.opacity(0.25), radius: 4, y: 2)
            Image(systemName: "brain.head.profile")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private var avatarUser: some View {
        ZStack {
            Circle()
                .fill(NKETheme.accent.opacity(0.15))
                .frame(width: ChatBubbleLayout.avatar, height: ChatBubbleLayout.avatar)
            Image(systemName: "person.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NKETheme.accent)
        }
    }

    @ViewBuilder
    private var bubbleBackground: some View {
        let radius = NKETheme.bubbleRadius
        if isUser {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [NKETheme.accent.opacity(0.18), NKETheme.accent.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(NKETheme.accent.opacity(0.18), lineWidth: 0.5)
                }
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.primary.opacity(0.02))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.35), Color.primary.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.5
                        )
                }
                .shadow(color: Color.black.opacity(0.04), radius: 8, y: 2)
        }
    }
}

// MARK: - Bubble width: hug short text, wrap long text (resize-stable)

/// Custom layout: proposes `maxWidth` for wrapping, then sizes to the child’s ideal
/// width (capped). Re-runs on every parent proposal so window resize always reflows.
private struct ChatBubbleWidth: ViewModifier {
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        HugBubbleLayout(maxWidth: maxWidth) {
            content
        }
    }
}

/// Layout that keeps short bubbles tight and long ones wrapped — and stays correct
/// when the available max width changes during live window resize.
private struct HugBubbleLayout: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cap = resolvedMax(proposal: proposal)
        // Propose the cap so text wraps; then take ideal width up to that cap
        let size = child.sizeThatFits(ProposedViewSize(width: cap, height: proposal.height))
        return CGSize(width: min(max(size.width, 0), cap), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let cap = resolvedMax(proposal: proposal)
        let size = child.sizeThatFits(ProposedViewSize(width: cap, height: bounds.height))
        let width = min(max(size.width, 0), cap)
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: width, height: bounds.height)
        )
    }

    private func resolvedMax(proposal: ProposedViewSize) -> CGFloat {
        let proposed = proposal.width ?? maxWidth
        // Never exceed the adaptive cap; also respect a tighter parent proposal
        return max(1, min(maxWidth, proposed.isFinite ? proposed : maxWidth))
    }
}

// MARK: - Source items

struct SourceItem: Identifiable {
    let id: String
    let documentName: String
    let path: String
    let chunkIndex: Int
    let hybridScore: Double
    let preview: String

    static func parse(_ json: String?) -> [SourceItem] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        struct Payload: Decodable {
            struct Item: Decodable {
                let documentName: String
                let path: String
                let chunkIndex: Int
                let hybridScore: Double
                let preview: String
            }
            let items: [Item]
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return payload.items.enumerated().map { idx, item in
            SourceItem(
                id: "\(item.documentName)-\(item.chunkIndex)-\(idx)",
                documentName: item.documentName,
                path: item.path,
                chunkIndex: item.chunkIndex,
                hybridScore: item.hybridScore,
                preview: item.preview
            )
        }
    }
}
