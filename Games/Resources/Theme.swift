import SwiftUI

enum Theme {
    static let backgroundTop = Color(red: 0.05, green: 0.02, blue: 0.15)
    static let backgroundBottom = Color(red: 0.14, green: 0.03, blue: 0.28)
    static let accent = Color(red: 0.98, green: 0.25, blue: 0.55)
    static let accentSecondary = Color(red: 0.35, green: 0.55, blue: 1.0)
    static let bullseyeZone = Color(red: 1.0, green: 0.35, blue: 0.4)
    static let innerZone = Color(red: 1.0, green: 0.65, blue: 0.3)
    static let outerZone = Color(red: 0.95, green: 0.85, blue: 0.35)
    static let cardBackground = Color.white.opacity(0.08)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
    }
}

struct BackgroundView: View {
    var body: some View {
        Theme.backgroundGradient.ignoresSafeArea()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding()
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var wavelengthPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
