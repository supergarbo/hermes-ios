import SwiftUI

// Shared iOS UI kit. These components define the app's look so every section is
// visually consistent: dark calm surfaces, hairline-bordered cards, a single
// accent, generous touch targets. iPhone-first (no hover, no split views).

// Screen scaffold: applies the app background + standard content insets, and
// hosts an async loadable's phase (loading / error / empty / content).
struct HermesScreen<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(HermesTheme.bg.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

// Generic loadable phase used by every data screen.
enum LoadPhase<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(String)
}

// Section subheader used inside a screen (e.g. "3 sessions").
struct HermesSectionHeader: View {
    let title: String
    var count: Int?
    var accessory: AnyView?

    init(_ title: String, count: Int? = nil, accessory: AnyView? = nil) {
        self.title = title
        self.count = count
        self.accessory = accessory
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
                .foregroundStyle(HermesTheme.textPrimary)
            if let count {
                Text("\(count)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HermesTheme.textTertiary)
            }
            Spacer()
            if let accessory { accessory }
        }
    }
}

// Loading placeholder: a calm centered spinner with label.
struct HermesLoading: View {
    var label: String = "Loading"
    var body: some View {
        VStack(spacing: 12) {
            ProgressView().tint(HermesTheme.accent)
            Text(label).font(.subheadline).foregroundStyle(HermesTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

// Empty state: icon + title + optional message, consistent across sections.
struct HermesEmpty: View {
    var systemImage: String
    var title: String
    var message: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(HermesTheme.textTertiary)
            Text(title)
                .font(.headline)
                .foregroundStyle(HermesTheme.textSecondary)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(HermesTheme.textTertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 24)
    }
}

// Error state with a retry affordance.
struct HermesErrorState: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(HermesTheme.warning)
            Text("Something went wrong")
                .font(.headline)
                .foregroundStyle(HermesTheme.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(HermesTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let retry {
                Button(action: retry) {
                    Text("Try Again").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(HermesButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }
}

// Primary button style: accent fill, rounded, comfortable tap target.
struct HermesButtonStyle: ButtonStyle {
    var prominent: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? Color.black.opacity(0.85) : HermesTheme.accent)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(prominent ? HermesTheme.accent : HermesTheme.accentSoft)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// A tappable list row card. Consistent left content + chevron affordance.
struct HermesRow<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(HermesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: HermesTheme.cardCorner, style: .continuous)
                .stroke(HermesTheme.hairline, lineWidth: 1)
        )
    }
}

// Labeled value used in detail/inspector layouts.
struct HermesField: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HermesTheme.textTertiary)
            Text(value)
                .font(mono ? HermesTheme.monoFont : .body)
                .foregroundStyle(HermesTheme.textPrimary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
