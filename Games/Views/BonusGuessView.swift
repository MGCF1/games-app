import SwiftUI

struct BonusGuessView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        VStack(spacing: 24) {
            SpectrumDialView(
                markerPosition: .constant(viewModel.lockedGuessPosition ?? viewModel.markerPosition),
                target: nil,
                card: viewModel.currentCard,
                isInteractive: false
            )
            .aspectRatio(1.2, contentMode: .fit)
            .frame(maxWidth: 420)

            Text("\(viewModel.guessingTeam?.name ?? "The other team") locked in their guess.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))

            Text("Bonus: is the real target Left or Right of the marker?")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            HStack(spacing: 16) {
                BonusButton(title: "Left", systemImage: "arrow.left") {
                    viewModel.submitBonusGuess(.left)
                }
                BonusButton(title: "Right", systemImage: "arrow.right") {
                    viewModel.submitBonusGuess(.right)
                }
            }

            Button {
                viewModel.submitBonusGuess(nil)
            } label: {
                Text("Skip Bonus")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

private struct BonusButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage).font(.title2)
                Text(title).font(.headline)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
