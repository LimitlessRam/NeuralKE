import SwiftUI
import AppKit
import Combine

// MARK: - Motion preferences (accessibility)

@MainActor
final class MotionPreferences: ObservableObject {
    static let shared = MotionPreferences()

    @Published private(set) var reduceMotion: Bool

    private var observer: NSObjectProtocol?

    private init() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}

// MARK: - Named curves (avoid SwiftUI Animation.snappy collisions)

enum Motion {
    /// Production curves — use `Motion.run(.quick) { }` / `Motion.anim(.layout)`.
    enum Curve: String, Sendable {
        /// Buttons, chips, send control
        case quick
        /// Default interactive chrome
        case touch
        /// Pane / sidebar / list structure
        case layout
        /// Message insert, soft content
        case settle
        /// Opacity fades
        case fade
        case fadeIn
        case fadeOut
        /// Status text, progress
        case crossfade
        /// Press feedback only
        case press

        fileprivate var base: Animation {
            switch self {
            case .quick:
                return .spring(response: 0.26, dampingFraction: 0.88, blendDuration: 0.08)
            case .touch:
                return .spring(response: 0.32, dampingFraction: 0.86, blendDuration: 0.1)
            case .layout:
                return .spring(response: 0.40, dampingFraction: 0.90, blendDuration: 0.12)
            case .settle:
                return .spring(response: 0.48, dampingFraction: 0.92, blendDuration: 0.15)
            case .fade:
                return .easeOut(duration: 0.22)
            case .fadeIn:
                return .easeOut(duration: 0.28)
            case .fadeOut:
                return .easeIn(duration: 0.16)
            case .crossfade:
                return .easeInOut(duration: 0.24)
            case .press:
                return .easeOut(duration: 0.12)
            }
        }

        func resolved(reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeOut(duration: 0.01) : base
        }
    }

    /// Resolved Animation for `.animation(..., value:)` modifiers.
    /// Always pass `reduceMotion` from a view's `MotionPreferences` observation.
    static func anim(_ curve: Curve, reduceMotion: Bool) -> Animation {
        curve.resolved(reduceMotion: reduceMotion)
    }

    /// Prefer this over raw `withAnimation`.
    @MainActor
    static func run(_ curve: Curve = .touch, _ body: () -> Void) {
        let reduce = MotionPreferences.shared.reduceMotion
        withAnimation(curve.resolved(reduceMotion: reduce), body)
    }

    /// Convenience when reduceMotion is already known (views).
    @MainActor
    static func anim(_ curve: Curve) -> Animation {
        curve.resolved(reduceMotion: MotionPreferences.shared.reduceMotion)
    }

    @MainActor
    static func instant(_ body: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, body)
    }

    // Convenience (legacy call sites) — Animation values, not Curve
    static var interactive: Animation { Curve.touch.base }
    static var snappy: Animation { Curve.quick.base }
    static var panel: Animation { Curve.layout.base }
    static var soft: Animation { Curve.settle.base }
    static var fade: Animation { Curve.fade.base }
    static var fadeIn: Animation { Curve.fadeIn.base }
    static var fadeOut: Animation { Curve.fadeOut.base }
    static var gentle: Animation { Curve.crossfade.base }
    static var press: Animation { Curve.press.base }

    // MARK: - Transitions

    static var pane: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6)),
            removal: .opacity
        )
    }

    static var messageInUser: AnyTransition {
        .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.98, anchor: .trailing))
                .combined(with: .offset(x: 8)),
            removal: .opacity
        )
    }

    static var messageInAssistant: AnyTransition {
        .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.98, anchor: .leading))
                .combined(with: .offset(x: -8)),
            removal: .opacity
        )
    }

    static var toast: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.96)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
        )
    }

    static var chip: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.94))
    }

    static var expand: AnyTransition {
        .opacity.combined(with: .move(edge: .top))
    }

    static var dropOverlay: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.99))
    }
}

// MARK: - View helpers

extension View {
    func motion(_ curve: Motion.Curve, value: some Equatable) -> some View {
        modifier(MotionCurveModifier(curve: curve, value: AnyEquatable(value)))
    }

    func noImplicitAnimation() -> some View {
        transaction { $0.animation = nil }
    }
}

private struct AnyEquatable: Equatable {
    private let equals: (Any) -> Bool
    private let value: Any

    init<T: Equatable>(_ value: T) {
        self.value = value
        self.equals = { other in
            guard let o = other as? T else { return false }
            return o == value
        }
    }

    static func == (lhs: AnyEquatable, rhs: AnyEquatable) -> Bool {
        lhs.equals(rhs.value)
    }
}

private struct MotionCurveModifier: ViewModifier {
    let curve: Motion.Curve
    let value: AnyEquatable
    @ObservedObject private var prefs = MotionPreferences.shared

    func body(content: Content) -> some View {
        content.animation(curve.resolved(reduceMotion: prefs.reduceMotion), value: value)
    }
}

// MARK: - Backward-compatible aliases

extension NKETheme {
    static var spring: Animation { Motion.interactive }
    static var softSpring: Animation { Motion.soft }
    static var snappy: Animation { Motion.snappy }
    static var gentle: Animation { Motion.gentle }
}
