import SwiftUI

struct PokerGameOverView: View {
    @ObservedObject var viewModel: PokerViewModel
    @Binding var path: NavigationPath

    private var standings: [PokerPlayer] {
        viewModel.players.sorted { $0.stack > $1.stack }
    }

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 56))
                .foregroundStyle(.yellow)

            if let winnerName = viewModel.winnerName {
                Text("\(winnerName) Wins!")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 8) {
                ForEach(standings) { player in
                    HStack {
                        Text(player.name).foregroundStyle(.white)
                        Spacer()
                        Text("\(player.stack) chips").foregroundStyle(.white.opacity(0.7))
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
