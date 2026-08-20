import SwiftUI

/// Public table state: safe to show no matter whose turn it is.
struct PokerTableView: View {
    @ObservedObject var viewModel: PokerViewModel

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("POT")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.5))
                Text("\(viewModel.potTotal)")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
            }

            HStack(spacing: 8) {
                ForEach(viewModel.communityCards) { card in
                    CardView(card: card, width: 40)
                }
                ForEach(0..<max(0, 5 - viewModel.communityCards.count), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        .frame(width: 40, height: 56)
                }
            }

            VStack(spacing: 8) {
                ForEach(Array(viewModel.players.enumerated()), id: \.element.id) { index, player in
                    PlayerRow(
                        player: player,
                        isDealer: index == viewModel.dealerIndex,
                        isSmallBlind: index == viewModel.smallBlindIndex,
                        isBigBlind: index == viewModel.bigBlindIndex,
                        isActing: index == viewModel.actingIndex && viewModel.phase == .playerTurn
                    )
                }
            }
        }
        .padding(16)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct PlayerRow: View {
    let player: PokerPlayer
    let isDealer: Bool
    let isSmallBlind: Bool
    let isBigBlind: Bool
    let isActing: Bool

    var body: some View {
        HStack {
            Text(player.name)
                .font(.subheadline.bold())
                .foregroundStyle(player.isFolded ? .white.opacity(0.35) : .white)
                .strikethrough(player.stack == 0 && player.isFolded)
                .lineLimit(1)

            if isDealer { Badge(text: "D") }
            if isSmallBlind { Badge(text: "SB") }
            if isBigBlind { Badge(text: "BB") }

            Spacer()

            if player.isFolded {
                Text("Folded")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.4))
            } else if player.isAllIn {
                Text("All-In")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.accent)
            } else if player.streetBet > 0 {
                Text("Bet \(player.streetBet)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }

            Text("\(player.stack)")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.8))
                .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(isActing ? Theme.accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.white.opacity(0.8), in: Capsule())
    }
}
