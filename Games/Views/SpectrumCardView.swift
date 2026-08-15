import SwiftUI

struct SpectrumCardView: View {
    let card: SpectrumCard

    var body: some View {
        HStack {
            Text(card.left.uppercased())
                .font(.headline)
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: 8)

            Image(systemName: "arrow.left.and.right")
                .foregroundStyle(.white.opacity(0.4))

            Spacer(minLength: 8)

            Text(card.right.uppercased())
                .font(.headline)
                .foregroundStyle(Theme.accentSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
    }
}
