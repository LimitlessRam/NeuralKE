import SwiftUI
import AppKit

@main
struct NeuralKEApp: App {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var prefs = PreferencesStore.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView(state: state, prefs: prefs)
                .frame(minWidth: 1000, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Workspace") {
                Button("Import Documents…") {
                    Motion.run(.layout) {
                        state.selectedSidebar = .documents
                    }
                    state.importFiles()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("New Workspace…") {
                    Motion.run(.layout) {
                        state.createWorkspace(name: "Workspace \(state.workspaces.count + 1)")
                    }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Clear Chat") {
                    Motion.run(.layout) {
                        state.clearChat()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }

            CommandMenu("Navigate") {
                Button("Chat") {
                    Motion.run(.layout) { state.selectedSidebar = .chat }
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("Documents") {
                    Motion.run(.layout) { state.selectedSidebar = .documents }
                }
                .keyboardShortcut("2", modifiers: [.command])

                Button("Context Inspector") {
                    Motion.run(.layout) { state.selectedSidebar = .inspector }
                }
                .keyboardShortcut("3", modifiers: [.command])

                Button("Index Audit") {
                    Motion.run(.layout) { state.selectedSidebar = .index }
                }
                .keyboardShortcut("4", modifiers: [.command])
            }
        }

        Settings {
            SettingsView(state: state, prefs: prefs)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        for window in NSApp.windows {
            polish(window)
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { note in
            if let window = note.object as? NSWindow {
                self.polish(window)
            }
        }
    }

    private func polish(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.hasShadow = true
        if #available(macOS 11.0, *) {
            window.toolbarStyle = .unified
        }
        // Production-smooth window resize feel
        window.animationBehavior = .documentWindow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
