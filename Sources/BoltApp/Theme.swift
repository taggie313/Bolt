import SwiftUI

/// A committed dark palette — this is a tool that lives next to photo apps.
enum Theme {
    static let accent      = Color(red: 1.00, green: 0.62, blue: 0.09)
    static let accentDim   = Color(red: 0.72, green: 0.42, blue: 0.04)
    static let good        = Color(red: 0.30, green: 0.82, blue: 0.53)
    static let bad         = Color(red: 0.98, green: 0.36, blue: 0.36)

    static let ink         = Color(white: 0.97)
    static let inkMuted    = Color(white: 0.72)
    static let inkFaint    = Color(white: 0.59)

    static let surface     = Color(white: 0.11)
    static let surfaceHi   = Color(white: 0.15)
    static let hairline    = Color(white: 1.0).opacity(0.09)

    static let background = LinearGradient(
        colors: [Color(white: 0.09), Color(white: 0.05)],
        startPoint: .top, endPoint: .bottom)

    static func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .default))
            .tracking(1.1)
            .foregroundStyle(Theme.inkFaint)
    }
}

/// Card container used for the device and firmware panels.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1))
            )
    }
}

struct Pill: View {
    let text: String
    var tint: Color = Theme.good
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.14)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 1))
    }
}

/// The primary call to action.
struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(enabled ? Color.black.opacity(0.9) : Theme.inkFaint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(enabled
                          ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentDim],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Theme.surfaceHi))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(enabled ? 0.18 : 0.06), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.surfaceHi))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
