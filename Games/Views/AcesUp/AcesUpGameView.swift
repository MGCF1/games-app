import SwiftUI

struct AcesUpGameView: View {
    @ObservedObject var viewModel: AcesUpViewModel
    @Binding var path: NavigationPath

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 24) {
                HStack {
                    Text("ACES UP")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Stock: \(viewModel.stock.count)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                Spacer(minLength: 0)

                HStack(alignment: .top, spacing: 16) {
                    ForEach(0..<4, id: \.self) { index in
                        PileView(
                            pile: viewModel.piles[index],
                            isSelected: viewModel.selectedPileIndex == index,
                            isDiscardable: viewModel.isDiscardable(index)
                        ) {
                            viewModel.tapPile(index)
                        }
                    }
                }

                if viewModel.outcome == .inProgress {
                    Text("Tap a pile to discard it under a higher card of the same suit. Tap a full pile then an empty one to move a card and dig deeper.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                Spacer(minLength: 0)

                if viewModel.outcome == .inProgress {
                    HStack(spacing: 16) {
                        Button {
                            viewModel.dealNextRow()
                        } label: {
                            Text("Deal Next Row")
                        }
                        .buttonStyle(.wavelengthPrimary)
                        .disabled(viewModel.stock.isEmpty)

                        Button("Give Up") { viewModel.giveUp() }
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                } else {
                    outcomeCard
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if viewModel.piles.allSatisfy({ $0.isEmpty }) {
                viewModel.startGame()
            }
        }
    }

    private var outcomeCard: some View {
        VStack(spacing: 16) {
            Text(viewModel.outcome == .won ? "You cleared the deck!" : "Stuck — \(viewModel.cardsRemaining) cards left")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button("Play Again") { viewModel.startGame() }
                    .buttonStyle(.wavelengthPrimary)

                Button("Back to Menu") {
                    viewModel.reset()
                    path = NavigationPath()
                }
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
    }
}

private struct PileView: View {
    let pile: [Card]
    let isSelected: Bool
    let isDiscardable: Bool
    let onTap: () -> Void

    private let cardWidth: CGFloat = 56
    private var cardHeight: CGFloat { cardWidth * 1.4 }
    private var stackOffset: CGFloat { pile.count > 9 ? 14 : 20 }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .top) {
                if pile.isEmpty {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        .frame(width: cardWidth, height: cardHeight)
                } else {
                    ForEach(Array(pile.enumerated()), id: \.element.id) { index, card in
                        CardView(card: card, width: cardWidth)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(index == pile.count - 1 ? borderColor : .clear, lineWidth: 3)
                            )
                            .offset(y: CGFloat(index) * stackOffset)
                    }
                }
            }
            .frame(
                width: cardWidth,
                height: cardHeight + CGFloat(max(0, pile.count - 1)) * stackOffset,
                alignment: .top
            )
        }
        .buttonStyle(.plain)
    }

    private var borderColor: Color {
        if isSelected { return Theme.accent }
        if isDiscardable { return Theme.innerZone }
        return .clear
    }
}
