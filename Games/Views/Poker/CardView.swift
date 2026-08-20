import SwiftUI

struct CardView: View {
    let card: Card
    var width: CGFloat = 44

    private var height: CGFloat { width * 1.4 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Big centered suit glyph, standard playing-card decoration.
            Text(card.suit.symbol)
                .font(.system(size: width * 0.46))
                .frame(width: width, height: height)

            // Corner index (rank + suit) so a card peeks legibly out from under
            // whatever's stacked on top of it, not just the fully-visible top card.
            Text("\(card.rank.label)\(card.suit.symbol)")
                .font(.system(size: width * 0.22, weight: .bold, design: .rounded))
                .padding(.top, width * 0.06)
                .padding(.leading, width * 0.08)
        }
        .foregroundStyle(card.suit.isRed ? Color.red : Color.black)
        .frame(width: width, height: height)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.15), lineWidth: 1))
    }
}

struct CardBackView: View {
    var width: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(
                LinearGradient(colors: [Theme.accentSecondary, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.4), lineWidth: 1))
            .frame(width: width, height: width * 1.4)
    }
}

#Preview {
    HStack {
        CardView(card: Card(rank: .ace, suit: .spades))
        CardView(card: Card(rank: .king, suit: .hearts))
        CardBackView()
    }
    .padding()
    .background(Theme.backgroundGradient)
}
