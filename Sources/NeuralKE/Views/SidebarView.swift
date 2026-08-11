import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    var namespace: Namespace.ID
    @ObservedObject private var ui = SidebarUIState.shared
    @ObservedObject private var motionPrefs = MotionPreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            brandHeader
                .padding(.top, 14)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

            navSection
                .padding(.horizontal, 10)

            Divider()
                .opacity(0.45)
                .padding(.vertical, 12)
                .padding(.horizontal, 16)

            workspaceSection

            Spacer(minLength: 8)

            footer
        }
        .alert("New Workspace", isPresented: $ui.showNewWorkspace) {
            TextField("Name", text: $ui.newWorkspaceName)
            Button("Create") {
                let name = ui.newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    Motion.run(.layout) {
                        state.createWorkspace(name: name)
                    }
                }
                ui.newWorkspaceName = ""
            }
            Button("Cancel", role: .cancel) { ui.newWorkspaceName = "" }
        } message: {
            Text("Workspaces isolate document indexes and chat history.")
        }
        .alert("Rename Workspace", isPresented: $ui.showRename) {
            TextField("Name", text: $ui.renameText)
            Button("Save") {
                let name = ui.renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    state.renameSelectedWorkspace(name: name)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Brand

    private var brandHeader: some View {
        HStack(spacing: 11) {
            BrandMark(size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("NeuralKE")
                    .font(.headline.weight(.bold))
                Text("On-Device RAG")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Nav

    private var navSection: some View {
        VStack(spacing: 2) {
            ForEach(AppState.SidebarItem.allCases) { item in
                navRow(item)
            }
        }
    }

    private func navRow(_ item: AppState.SidebarItem) -> some View {
        let selected = state.selectedSidebar == item
        let hovered = ui.hoveredNav == item && !selected

        return Button {
            guard state.selectedSidebar != item else { return }
            Motion.run(.layout) {
                state.selectedSidebar = item
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 20)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(selected ? NKETheme.accent : .secondary)

                Text(item.title)
                    .font(.callout.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .primary : .secondary)

                Spacer(minLength: 0)

                if selected {
                    Circle()
                        .fill(NKETheme.accent)
                        .frame(width: 6, height: 6)
                        .transition(Motion.chip)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                ZStack {
                    if selected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.thinMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(NKETheme.accent.opacity(0.12))
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(NKETheme.accent.opacity(0.16), lineWidth: 0.5)
                            }
                            .matchedGeometryEffect(id: "nav-pill", in: namespace)
                            .shadow(color: NKETheme.accent.opacity(0.10), radius: 6, y: 2)
                    } else if hovered {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .onHover { hovering in
            Motion.run(.press) {
                ui.hoveredNav = hovering ? item : (ui.hoveredNav == item ? nil : ui.hoveredNav)
            }
        }
        .help(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Workspaces

    private var workspaceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("WORKSPACES")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.6)
                Spacer()
                Button {
                    ui.showNewWorkspace = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(PremiumIconButtonStyle())
                .help("New workspace")
            }
            .padding(.horizontal, 16)

            ScrollView {
                VStack(spacing: 1) {
                    ForEach(state.workspaces) { ws in
                        workspaceRow(ws)
                    }
                }
                .padding(.horizontal, 10)
                .animation(
                    Motion.anim(.layout, reduceMotion: motionPrefs.reduceMotion),
                    value: state.workspaces.map(\.id)
                )
            }
        }
    }

    private func workspaceRow(_ ws: Workspace) -> some View {
        let selected = state.selectedWorkspaceId == ws.id
        let hovered = ui.hoveredWorkspaceId == ws.id && !selected

        return Button {
            guard state.selectedWorkspaceId != ws.id else { return }
            Motion.run(.layout) {
                state.selectWorkspace(ws.id)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "folder.fill" : "folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? NKETheme.accent : .secondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 2) {
                    Text(ws.name)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Text("\(ws.documentCount) docs · \(ws.chunkCount) chunks")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        selected
                            ? Color.primary.opacity(0.06)
                            : (hovered ? Color.primary.opacity(0.035) : Color.clear)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .onHover { hovering in
            Motion.run(.press) {
                ui.hoveredWorkspaceId = hovering ? ws.id : (ui.hoveredWorkspaceId == ws.id ? nil : ui.hoveredWorkspaceId)
            }
        }
        .contextMenu {
            Button("Rename…") {
                ui.renameText = ws.name
                state.selectWorkspace(ws.id)
                ui.showRename = true
            }
            Button("Delete", role: .destructive) {
                Motion.run(.layout) {
                    state.deleteWorkspace(id: ws.id)
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 10) {
            Divider().opacity(0.45).padding(.horizontal, 16)

            Button {
                ui.showNewWorkspace = true
            } label: {
                Label("New Workspace", systemImage: "plus.circle.fill")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(QuietButtonStyle())
            .foregroundStyle(NKETheme.accent)

            PrivacyBadge()
                .padding(.bottom, 14)
        }
    }
}

/// Minimal button style — no system highlight flash, subtle press only.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}
