import SwiftUI

struct RevealView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        VStack(spacing: 24) {
            SpectrumDialView(
                markerPosition: .constant(viewModel.lockedGuessPosition ?? viewModel.markerPosition),
                target: viewModel.targetPosition,
                card: viewModel.currentCard,
                isInteractive: false
            )
            .aspectRatio(1.2, contentMode: .fit)
            .frame(maxWidth: 420)

            VStack(spacing: 6) {
                Text(viewModel.lastZone.label)
                    .font(.title.bold())
                    .foregroundStyle(.white)
                Text("+\(viewModel.lastScoreAwarded) pts for \(viewModel.activePsychicTeam?.name ?? "the team")")
                    .foregroundStyle(.white.opacity(0.7))

                if let direction = viewModel.bonusDirection {
                    Text(viewModel.bonusCorrect
                         ? "Bonus correct! +1 pt for \(viewModel.guessingTeam?.name ?? "the other team")"
                         : "Bonus guess (\(direction == .left ? "Left" : "Right")) was wrong")
                        .font(.subheadline)
                        .foregroundStyle(viewModel.bonusCorrect ? .green : .white.opacity(0.5))
                }
            }

            if viewModel.phase == .revealed {
                Button {
                    viewModel.advanceToNextRound()
                } label: {
                    Text("Next Round")
                }
                .buttonStyle(.wavelengthPrimary)
            }
        }
    }
}
