import SwiftUI

struct ModeSelectionView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 32) {
                VStack(spacing: 8) {
                    Text("GAMES")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Pick a game to play.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.top, 60)

                Spacer()

                // SharePlay mode is temporarily disabled: it needs the Group Activities
                // capability registered for this App ID before it can be reached.
                VStack(spacing: 16) {
                    NavigationLink(value: GameRoute.wavelengthSetup(.passAndPlay)) {
                        ModeButton(title: "Wavelength", subtitle: "Read each other's minds · Pass & Play", systemImage: "waveform", palette: .wavelength)
                    }
                    NavigationLink(value: GameRoute.pokerSetup) {
                        ModeButton(title: "Poker", subtitle: "Texas Hold'em · Pass & Play", systemImage: "suit.spade.fill", palette: .poker)
                    }
                    NavigationLink(value: GameRoute.acesUp) {
                        ModeButton(title: "Aces Up", subtitle: "Solo · Clear the deck", systemImage: "square.stack.fill", palette: .acesUp)
                    }
                    NavigationLink(value: GameRoute.pegHop) {
                        ModeButton(title: "Peg Hop", subtitle: "Solo · Jump the pegs", systemImage: "circle.grid.3x3.fill", palette: .pegHop)
                    }
                    NavigationLink(value: GameRoute.dice) {
                        ModeButton(title: "Dice", subtitle: "Solo · Roll the dice", systemImage: "die.face.5.fill", palette: .dice)
                    }
                    NavigationLink(value: GameRoute.yahtzee) {
                        ModeButton(title: "Yahtzee", subtitle: "Solo · Fill the scorecard", systemImage: "die.face.6.fill", palette: .yahtzee)
                    }
                    NavigationLink(value: GameRoute.cilo) {
                        ModeButton(title: "Cilo", subtitle: "Solo · Street dice", systemImage: "die.face.3.fill", palette: .cilo)
                    }
                }
                .padding(.horizontal, 24)

                Spacer()
            }
        }
        .navigationBarHidden(true)
    }
}

private struct ModeButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let palette: GamePalette

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(palette.iconGradient.opacity(0.35), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
        }
        .padding(20)
        .background(palette.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 20))
    }
}
