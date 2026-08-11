import SwiftUI
import AppKit

// MARK: - Design tokens

enum NKETheme {
    // Brand
    static let accent = Color(red: 0.38, green: 0.52, blue: 0.98)
    static let accentSecondary = Color(red: 0.42, green: 0.82, blue: 0.76)
    static let accentTertiary = Color(red: 0.62, green: 0.45, blue: 0.98)
    static let privacyGreen = Color(red: 0.28, green: 0.80, blue: 0.52)
    static let warningAmber = Color(red: 0.96, green: 0.72, blue: 0.28)
    static let danger = Color(red: 0.94, green: 0.36, blue: 0.38)

    // Layout
    static let sidebarWidth: CGFloat = 240
    static let inspectorWidth: CGFloat = 320
    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
    static let bubbleRadius: CGFloat = 18

    // Motion tokens live in Motion.swift (NKETheme.spring etc. are aliases)

    static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentSecondary, accentTertiary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var softBrandGradient: LinearGradient {
        LinearGradient(
            colors: [accent.opacity(0.9), accentSecondary.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Glass surfaces

struct GlassWindowBackground: View {
    var body: some View {
        ZStack {
            // Ambient brand wash
            LinearGradient(
                colors: [
                    NKETheme.accent.opacity(0.14),
                    NKETheme.accentSecondary.opacity(0.07),
                    NKETheme.accentTertiary.opacity(0.10),
                    Color(nsColor: .windowBackgroundColor).opacity(0.55)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft orbs
            Circle()
                .fill(NKETheme.accent.opacity(0.18))
                .frame(width: 420, height: 420)
                .blur(radius: 80)
                .offset(x: -220, y: -180)

            Circle()
                .fill(NKETheme.accentSecondary.opacity(0.14))
                .frame(width: 360, height: 360)
                .blur(radius: 70)
                .offset(x: 260, y: 200)

            Circle()
                .fill(NKETheme.accentTertiary.opacity(0.10))
                .frame(width: 280, height: 280)
                .blur(radius: 60)
                .offset(x: 180, y: -240)

            Rectangle()
                .fill(.ultraThinMaterial)

            LinearGradient(
                colors: [
                    Color.white.opacity(0.10),
                    Color.clear,
                    Color.black.opacity(0.03)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

struct GlassCardBackground: View {
    var cornerRadius: CGFloat = NKETheme.cardRadius
    var emphasized: Bool = false
    var tint: Color? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(emphasized ? 0.16 : 0.08),
                                Color.white.opacity(0.02)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay {
                if let tint {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(tint.opacity(0.08))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.48),
                                Color.white.opacity(0.10),
                                Color.primary.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.07), radius: 14, x: 0, y: 5)
            .shadow(color: Color.black.opacity(0.03), radius: 2, x: 0, y: 1)
    }
}

struct GlassBarBackground: View {
    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.white.opacity(0.22), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(height: 0.5)
            }
    }
}

// MARK: - Shared chrome

struct PrivacyBadge: View {
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(NKETheme.privacyGreen)
                .symbolRenderingMode(.hierarchical)
            if !compact {
                Text("100% Local")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, compact ? 8 : 11)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(.thinMaterial)
                .overlay {
                    Capsule().fill(NKETheme.privacyGreen.opacity(0.12))
                }
                .overlay {
                    Capsule().strokeBorder(NKETheme.privacyGreen.opacity(0.22), lineWidth: 0.5)
                }
        }
        .help("All document parsing, embedding, retrieval, and inference run on this Mac. No cloud APIs.")
    }
}

struct StatusChip: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.bold))
            Text(title)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(.thinMaterial)
                .overlay { Capsule().fill(color.opacity(0.14)) }
                .overlay { Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.5) }
        }
        .foregroundStyle(color)
    }
}

struct ScoreBar: View {
    let label: String
    let value: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f%%", value * 100))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.07))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.85), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, geo.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 5)
             .motion(.settle, value: value)
        }
    }
}

struct BrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(NKETheme.softBrandGradient)
                .shadow(color: NKETheme.accent.opacity(0.35), radius: 8, x: 0, y: 3)
            Image(systemName: "brain.head.profile")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: size, height: size)
    }
}

struct SectionHeader: View {
    let title: String
    let subtitle: String
    var systemImage: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NKETheme.softBrandGradient)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct EmptyStatePanel: View {
    let icon: String
    let title: String
    let message: String
    var primaryTitle: String? = nil
    var primaryAction: (() -> Void)? = nil
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(NKETheme.accent.opacity(0.12))
                    .frame(width: 96, height: 96)
                    .blur(radius: 2)
                Image(systemName: icon)
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(NKETheme.softBrandGradient)
                    .symbolRenderingMode(.hierarchical)
            }

            VStack(spacing: 8) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380)
            }

            if primaryTitle != nil || secondaryTitle != nil {
                HStack(spacing: 12) {
                    if let primaryTitle, let primaryAction {
                        Button(action: primaryAction) {
                            Label(primaryTitle, systemImage: "plus.rectangle.on.folder")
                        }
                        .buttonStyle(PremiumPrimaryButtonStyle())
                    }
                    if let secondaryTitle, let secondaryAction {
                        Button(action: secondaryAction) {
                            Label(secondaryTitle, systemImage: "text.bubble")
                        }
                        .buttonStyle(PremiumSecondaryButtonStyle())
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(36)
        // Cap on wide panes; parent width clamps it on narrow resizes
        .frame(maxWidth: 520)
        .background { GlassCardBackground(emphasized: true) }
    }
}

// MARK: - Button styles

struct PremiumPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(NKETheme.softBrandGradient)
                    .shadow(
                        color: NKETheme.accent.opacity(configuration.isPressed ? 0.12 : 0.30),
                        radius: configuration.isPressed ? 3 : 8,
                        y: configuration.isPressed ? 1 : 3
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct PremiumSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.thinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    }
            }
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct PremiumIconButtonStyle: ButtonStyle {
    var isDestructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(isDestructive ? NKETheme.danger : .secondary)
            .frame(width: 32, height: 32)
            .background {
                Circle()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.10 : 0.05))
            }
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Typing indicator (TimelineView — no Timer leaks)

struct TypingDotsView: View {
    @ObservedObject private var motionPrefs = MotionPreferences.shared

    var body: some View {
        if motionPrefs.reduceMotion {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(NKETheme.accent.opacity(0.55))
                        .frame(width: 7, height: 7)
                }
            }
            .opacity(0.85)
        } else {
            TimelineView(.animation(minimumInterval: 0.12, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = (t * 2.4) + Double(i) * 0.45
                        let y = sin(phase) * 3.2
                        let o = 0.45 + 0.45 * (sin(phase) * 0.5 + 0.5)
                        Circle()
                            .fill(NKETheme.accent.opacity(o))
                            .frame(width: 7, height: 7)
                            .offset(y: y)
                    }
                }
            }
        }
    }
}

// MARK: - Window glass configurator

extension View {
    func glassCard(
        cornerRadius: CGFloat = NKETheme.cardRadius,
        emphasized: Bool = false,
        tint: Color? = nil
    ) -> some View {
        background {
            GlassCardBackground(cornerRadius: cornerRadius, emphasized: emphasized, tint: tint)
        }
    }

    func enableGlassWindow() -> some View {
        background(WindowConfigurator())
    }
}

private struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView) }
    }

    private func configure(_ view: NSView) {
        guard let window = view.window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.hasShadow = true
        if #available(macOS 11.0, *) {
            window.toolbarStyle = .unified
        }
    }
}

struct VibrancyBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}
