import SwiftUI

/// Reusable "cover screen" shown in Pass & Play between turns so the next
/// person can take the device without seeing the hidden target early.
struct PassDeviceView: View {
    let title: String
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 48))
                .foregroundStyle(Theme.accent)

            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button(action: action) {
                Text(buttonTitle)
            }
            .buttonStyle(.wavelengthPrimary)
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
    }
}
