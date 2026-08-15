import SwiftUI

struct GameView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject var coordinator: SharePlayCoordinator
    @Binding var path: NavigationPath

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 20) {
                ScoreboardView(viewModel: viewModel)
                    .padding(.top, 8)

                if viewModel.currentCard != nil, viewModel.phase != .gameOver {
                    Text("Round \(viewModel.roundNumber)")
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.5))
                }

                Spacer(minLength: 0)

                Group {
                    switch viewModel.phase {
                    case .setup:
                        ProgressView().tint(.white)

                    case .awaitingPsychicClaim:
                        AwaitingPsychicClaimView(viewModel: viewModel, coordinator: coordinator)

                    case .passToPsychic:
                        PassDeviceView(
                            title: "Pass to \(viewModel.activePsychicTeam?.name ?? "the Psychic")",
                            message: "You're the Psychic this round. Don't let the other team see!",
                            buttonTitle: "I'm the Psychic"
                        ) {
                            viewModel.phase = .psychicViewing
                        }

                    case .psychicViewing:
                        PsychicView(viewModel: viewModel)

                    case .passToGuessers:
                        PassDeviceView(
                            title: "Pass to Everyone Guessing",
                            message: "Hide the target, then pass the device to the guessers.",
                            buttonTitle: "We're Ready to Guess"
                        ) {
                            viewModel.guessersReady()
                        }

                    case .guessing:
                        GuessingView(viewModel: viewModel)

                    case .bonusGuessing:
                        BonusGuessView(viewModel: viewModel)

                    case .revealed:
                        RevealView(viewModel: viewModel)

                    case .gameOver:
                        GameOverView(viewModel: viewModel, path: $path)
                    }
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 0)
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
    }
}
