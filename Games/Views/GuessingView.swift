import SwiftUI

struct GuessingView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        VStack(spacing: 24) {
            if !viewModel.clueText.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("\u{201C}\(viewModel.clueText)\u{201D}")
                    .font(.title3.italic())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            SpectrumDialView(
                markerPosition: Binding(
                    get: { viewModel.markerPosition },
                    set: { viewModel.updateMarker($0) }
                ),
                target: nil,
                card: viewModel.currentCard,
                isInteractive: true
            )
            .aspectRatio(1.2, contentMode: .fit)
            .frame(maxWidth: 420)

            Text("\(viewModel.guessingTeam?.name ?? "Your team"), drag the marker to your guess.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)

            Button {
                viewModel.lockGuess()
            } label: {
                Text("Lock In Guess")
            }
            .buttonStyle(.wavelengthPrimary)
        }
    }
}
