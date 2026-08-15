import SwiftUI

struct ModeSelectionView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 32) {
                VStack(spacing: 8) {
                    Text("WAVELENGTH")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(colors: [Theme.accent, Theme.accentSecondary], startPoint: .leading, endPoint: .trailing)
                        )
                    Text("Read each other's minds.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.top, 60)

                Spacer()

                // SharePlay mode is temporarily disabled: it needs the Group Activities
                // capability registered for this App ID before it can be reached.
                VStack(spacing: 16) {
                    NavigationLink(value: GameRoute.teamSetup(.passAndPlay)) {
                        ModeButton(title: "Pass & Play", subtitle: "One device, take turns", systemImage: "iphone.gen3")
                    }
                }
                .padding(.horizontal, 24)

                Spacer()
            }
        }
        .navigationBarHidden(true)
    }
}

private struct ModeButton: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Theme.accent.opacity(0.3), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
        }
        .padding(20)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
    }
}
