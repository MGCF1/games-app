import SwiftUI

struct PokerGameView: View {
    @ObservedObject var viewModel: PokerViewModel
    @Binding var path: NavigationPath

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 20) {
                if viewModel.phase != .gameOver {
                    HStack {
                        Text("Hand \(viewModel.handNumber)")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Button("End Game") { viewModel.endGameManually() }
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }

                Spacer(minLength: 0)

                Group {
                    switch viewModel.phase {
                    case .setup:
                        ProgressView().tint(.white)

                    case .passToPlayer:
                        PassDeviceView(
                            title: "Pass to \(viewModel.actingPlayer?.name ?? "the next player")",
                            message: "Make sure no one else can see the screen.",
                            buttonTitle: "I'm \(viewModel.actingPlayer?.name ?? "Ready")"
                        ) {
                            viewModel.revealCurrentHand()
                        }

                    case .playerTurn:
                        PokerActionView(viewModel: viewModel)

                    case .showdown:
                        PokerShowdownView(viewModel: viewModel)

                    case .gameOver:
                        PokerGameOverView(viewModel: viewModel, path: $path)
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
