import SwiftUI

struct GameOverView: View {
    @ObservedObject var viewModel: GameViewModel
    @Binding var path: NavigationPath

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 56))
                .foregroundStyle(.yellow)

            if let winnerIndex = viewModel.winningTeamIndex, viewModel.teams.indices.contains(winnerIndex) {
                Text("\(viewModel.teams[winnerIndex].name) Wins!")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 8) {
                ForEach(viewModel.teams) { team in
                    HStack {
                        Text(team.name).foregroundStyle(.white)
                        Spacer()
                        Text("\(team.score) pts").foregroundStyle(.white.opacity(0.7))
                    }
                    .padding()
                    .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 24)

            Button {
                viewModel.resetGame()
                path = NavigationPath()
            } label: {
                Text("Back to Menu")
            }
            .buttonStyle(.wavelengthPrimary)
            .padding(.horizontal, 24)
        }
    }
}
