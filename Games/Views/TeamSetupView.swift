import SwiftUI

struct TeamSetupView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject var coordinator: SharePlayCoordinator
    let mode: PlayMode
    @Binding var path: NavigationPath

    @State private var teamOneName = "Team 1"
    @State private var teamTwoName = "Team 2"

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 28) {
                Text("Name Your Teams")
                    .font(.title.bold())
                    .foregroundStyle(.white)
                    .padding(.top, 40)

                VStack(spacing: 16) {
                    TeamNameField(name: $teamOneName, color: Theme.accent)
                    TeamNameField(name: $teamTwoName, color: Theme.accentSecondary)
                }
                .padding(.horizontal, 24)

                Spacer()

                Button {
                    viewModel.mode = mode
                    if mode == .sharePlay {
                        coordinator.attach(to: viewModel)
                    }
                    viewModel.startGame(teamNames: [teamOneName, teamTwoName])
                    path.append(GameRoute.wavelengthGame)
                } label: {
                    Text("Start Game")
                }
                .buttonStyle(.wavelengthPrimary)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .disabled(
                    teamOneName.trimmingCharacters(in: .whitespaces).isEmpty ||
                    teamTwoName.trimmingCharacters(in: .whitespaces).isEmpty
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TeamNameField: View {
    @Binding var name: String
    let color: Color

    var body: some View {
        HStack {
            Circle().fill(color).frame(width: 12, height: 12)
            TextField("Team name", text: $name)
                .foregroundStyle(.white)
                .textInputAutocapitalization(.words)
        }
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}
