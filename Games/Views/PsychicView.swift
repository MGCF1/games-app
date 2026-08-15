import SwiftUI

struct PsychicView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        VStack(spacing: 24) {
            Text("Only you can see the target")
                .font(.caption.bold())
                .foregroundStyle(Theme.accent)

            SpectrumDialView(
                markerPosition: .constant(viewModel.targetPosition),
                target: viewModel.targetPosition,
                card: viewModel.currentCard,
                isInteractive: false
            )
            .aspectRatio(1.2, contentMode: .fit)
            .frame(maxWidth: 420)

            VStack(alignment: .leading, spacing: 8) {
                Text("Your Clue")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.6))
                TextField("Give a clue for the target's position", text: Binding(
                    get: { viewModel.clueText },
                    set: { viewModel.updateClue($0) }
                ))
                .foregroundStyle(.white)
                .padding()
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
            }

            Button {
                viewModel.psychicReadyToPass()
            } label: {
                Text(viewModel.mode == .passAndPlay ? "Hide & Pass Device" : "Ready for Guesses")
            }
            .buttonStyle(.wavelengthPrimary)
        }
    }
}
