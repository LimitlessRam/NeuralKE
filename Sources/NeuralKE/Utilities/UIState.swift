import Foundation
import Combine
import SwiftUI

/// Class-based UI state — avoids SwiftUI `@State` macros which are unavailable on CLT-only toolchains.
@MainActor
final class ChatUIState: ObservableObject {
    static let shared = ChatUIState()
    @Published var draft = ""
    @Published var composerFocused = false
    @Published var showClearConfirm = false
    @Published var rawViewMessageIds: Set<UUID> = []
    @Published var expandedSourcesIds: Set<UUID> = []
    @Published var toastMessage: String?
    @Published var hoveredMessageId: UUID?
    /// Live chat column width (inside horizontal padding). Used so bubbles reflow consistently on window resize.
    @Published var chatColumnWidth: CGFloat = 640

    private var toastToken = UUID()

    func updateChatColumnWidth(_ width: CGFloat) {
        guard width > 1, abs(width - chatColumnWidth) > 0.5 else { return }
        chatColumnWidth = width
    }

    func toggleRaw(_ id: UUID) {
        Motion.run(.quick) {
            if rawViewMessageIds.contains(id) {
                rawViewMessageIds.remove(id)
            } else {
                rawViewMessageIds.insert(id)
            }
        }
    }

    func toggleSources(_ id: UUID) {
        Motion.run(.layout) {
            if expandedSourcesIds.contains(id) {
                expandedSourcesIds.remove(id)
            } else {
                expandedSourcesIds.insert(id)
            }
        }
    }

    func showToast(_ message: String) {
        let token = UUID()
        toastToken = token
        Motion.run(.quick) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.toastToken == token else { return }
            Motion.run(.fadeOut) {
                self.toastMessage = nil
            }
        }
    }
}

@MainActor
final class SidebarUIState: ObservableObject {
    static let shared = SidebarUIState()
    @Published var newWorkspaceName = ""
    @Published var showNewWorkspace = false
    @Published var renameText = ""
    @Published var showRename = false
    @Published var hoveredNav: AppState.SidebarItem?
    @Published var hoveredWorkspaceId: UUID?
}

@MainActor
final class DocumentsUIState: ObservableObject {
    static let shared = DocumentsUIState()
    @Published var isTargeted = false
    @Published var hoveredDocId: UUID?
}

@MainActor
final class ChunkExpandState: ObservableObject {
    static let shared = ChunkExpandState()
    @Published var expandedIds: Set<UUID> = []

    func isExpanded(_ id: UUID) -> Bool {
        expandedIds.contains(id)
    }

    func toggle(_ id: UUID) {
        Motion.run(.layout) {
            if expandedIds.contains(id) {
                expandedIds.remove(id)
            } else {
                expandedIds.insert(id)
            }
        }
    }
}
