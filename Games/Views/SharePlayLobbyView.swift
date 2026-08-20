import SwiftUI

struct SharePlayLobbyView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject var coordinator: SharePlayCoordinator
    @Binding var path: NavigationPath

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "shareplay")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)

                Text(coordinator.isSessionActive ? "SharePlay Active" : "Start a SharePlay Session")
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                if coordinator.isSessionActive {
                    Text("\(coordinator.participantCount) \(coordinator.participantCount == 1 ? "person" : "people") connected")
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    Text("Start FaceTime first, then tap below to share Wavelength with everyone on the call.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                Spacer()

                if coordinator.isSessionActive {
                    NavigationLink(value: GameRoute.wavelengthSetup(.sharePlay)) {
                        Text("Continue")
                    }
                    .buttonStyle(.wavelengthPrimary)
                    .padding(.horizontal, 24)
                } else {
                    Button {
                        coordinator.startSharing()
                    } label: {
                        Text("Start SharePlay")
                    }
                    .buttonStyle(.wavelengthPrimary)
                    .padding(.horizontal, 24)
                }
            }
            .padding(.bottom, 32)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
