import SwiftUI

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var prefs: PreferencesStore
    @ObservedObject private var motionPrefs = MotionPreferences.shared
    @Namespace private var sidebarNamespace

    var body: some View {
        ZStack {
            GlassWindowBackground()
                .allowsHitTesting(false)

            HStack(spacing: 0) {
                SidebarView(state: state, namespace: sidebarNamespace)
                    .frame(width: NKETheme.sidebarWidth)
                    .background {
                        Rectangle()
                            .fill(.ultraThinMaterial)
                            .overlay(alignment: .trailing) {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(width: 0.5)
                            }
                    }
                    .zIndex(1)

                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .zIndex(0)
            }
        }
        .enableGlassWindow()
    }

    @ViewBuilder
    private var detailPane: some View {
        // Identity-based swap + controlled transition (no flashy opacity hacks)
        Group {
            switch state.selectedSidebar {
            case .chat:
                ChatView(state: state)
            case .documents:
                DocumentsView(state: state)
            case .inspector:
                ContextInspectorView(state: state, prefs: prefs)
            case .index:
                IndexHealthView(state: state)
            }
        }
        .id(state.selectedSidebar)
        .transition(motionPrefs.reduceMotion ? .opacity : Motion.pane)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(
            Motion.anim(.layout, reduceMotion: motionPrefs.reduceMotion),
            value: state.selectedSidebar
        )
    }
}
