import SwiftUI

/// SharePlay only: shown on every device at the start of a round until one
/// participant taps "I'm the Psychic" for that round.
struct AwaitingPsychicClaimView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject var coordinator: SharePlayCoordinator

    var body: some View {
        VStack(spacing: 20) {
            if let card = viewModel.currentCard {
                SpectrumCardView(card: card)
            }

            Text("\(viewModel.activePsychicTeam?.name ?? "Someone") is up")
                .font(.headline)
                .foregroundStyle(.white)

            Text("Whoever is the Psychic this round, claim it below. Everyone else will land on the guessing screen.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                let id = coordinator.localParticipantID ?? UUID().uuidString
                viewModel.claimPsychicRole(participantID: id)
            } label: {
                Text("I'm the Psychic")
            }
            .buttonStyle(.wavelengthPrimary)
            .padding(.horizontal, 24)
        }
    }
}
