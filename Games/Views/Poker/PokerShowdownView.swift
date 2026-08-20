import SwiftUI

struct PokerShowdownView: View {
    @ObservedObject var viewModel: PokerViewModel

    var body: some View {
        VStack(spacing: 20) {
            PokerTableView(viewModel: viewModel)

            if viewModel.wonByFold, let award = viewModel.potAwards.first {
                Text("\(award.winnerNames.first ?? "") wins \(award.amount) — everyone else folded")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            } else {
                VStack(spacing: 10) {
                    ForEach(viewModel.showdownReveals.filter { !$0.folded }) { reveal in
                        HStack(spacing: 12) {
                            Text(reveal.name)
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .frame(width: 90, alignment: .leading)

                            HStack(spacing: 6) {
                                ForEach(reveal.cards) { card in
                                    CardView(card: card, width: 36)
                                }
                            }

                            Spacer()

                            if let label = reveal.handLabel {
                                Text(label)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(10)
                        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                    }
                }

                ForEach(viewModel.potAwards) { award in
                    Text("\(award.winnerNames.joined(separator: " & ")) win\(award.winnerNames.count == 1 ? "s" : "") \(award.amount)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.accent)
                }
            }

            Button {
                viewModel.proceedAfterShowdown()
            } label: {
                Text("Next Hand")
            }
            .buttonStyle(.wavelengthPrimary)
        }
    }
}
