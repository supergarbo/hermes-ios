import SwiftUI

// Central visual language for the iOS app. Dark, calm, terminal-adjacent, but
// native iOS (SF Pro, system materials, rounded cards). One place to tune so the
// whole app stays consistent and aesthetic.
enum HermesTheme {
    static let accent = Color(red: 0.36, green: 0.72, blue: 0.94)      // hermes cyan-blue
    static let accentSoft = Color(red: 0.36, green: 0.72, blue: 0.94).opacity(0.16)
    static let success = Color(red: 0.30, green: 0.78, blue: 0.52)
    static let warning = Color(red: 0.95, green: 0.68, blue: 0.30)
    static let danger = Color(red: 0.93, green: 0.42, blue: 0.42)

    static let bg = Color(red: 0.07, green: 0.08, blue: 0.10)
    static let surface = Color(red: 0.11, green: 0.12, blue: 0.15)
    static let surfaceElevated = Color(red: 0.14, green: 0.15, blue: 0.19)
    static let hairline = Color.white.opacity(0.08)

    static let textPrimary = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.36)

    static let cardCorner: CGFloat = 14
    static let monoFont = Font.system(.body, design: .monospaced)
}

// Reusable card container used across every section for a consistent surface.
struct HermesCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HermesTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous)
                    .stroke(HermesTheme.hairline, lineWidth: 1)
            )
    }
}

// Status pill (running/paused/error etc.) reused by cron, kanban, sessions.
struct StatusPill: View {
    let text: String
    var color: Color = HermesTheme.accent

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

extension View {
    // Standard section background applied at the screen root.
    func hermesScreenBackground() -> some View {
        self.background(HermesTheme.bg.ignoresSafeArea())
    }
}
