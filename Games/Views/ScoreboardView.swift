import SwiftUI

struct ScoreboardView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(viewModel.teams.enumerated()), id: \.element.id) { index, team in
                VStack(spacing: 4) {
                    Text(team.name)
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                    Text("\(team.score)")
                        .font(.title2.bold())
                        .foregroundStyle(index == viewModel.activePsychicTeamIndex ? Theme.accent : .white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(.horizontal, 20)
    }
}
