import SwiftUI

struct PokerPlayerSetupView: View {
    @ObservedObject var viewModel: PokerViewModel
    @Binding var path: NavigationPath

    @State private var names: [String] = ["Player 1", "Player 2", "Player 3", "Player 4"]

    private let minPlayers = 2
    private let maxPlayers = 8

    private var trimmedNames: [String] {
        names.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var canStart: Bool {
        trimmedNames.count >= minPlayers && trimmedNames.allSatisfy { !$0.isEmpty }
    }

    var body: some View {
        ZStack {
            BackgroundView()
            VStack(spacing: 24) {
                Text("Who's Playing?")
                    .font(.title.bold())
                    .foregroundStyle(.white)
                    .padding(.top, 40)

                Text("1000 chips each · 10/20 blinds")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))

                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(names.indices, id: \.self) { index in
                            PlayerNameField(
                                name: $names[index],
                                color: playerColor(index),
                                canRemove: names.count > minPlayers
                            ) {
                                names.remove(at: index)
                            }
                        }

                        if names.count < maxPlayers {
                            Button {
                                names.append("Player \(names.count + 1)")
                            } label: {
                                Label("Add Player", systemImage: "plus.circle.fill")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 24)
                }

                Spacer()

                Button {
                    viewModel.startGame(playerNames: trimmedNames)
                    path.append(GameRoute.pokerGame)
                } label: {
                    Text("Deal Cards")
                }
                .buttonStyle(.wavelengthPrimary)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .disabled(!canStart)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func playerColor(_ index: Int) -> Color {
        let palette: [Color] = [Theme.accent, Theme.accentSecondary, Theme.innerZone, Theme.bullseyeZone]
        return palette[index % palette.count]
    }
}

private struct PlayerNameField: View {
    @Binding var name: String
    let color: Color
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack {
            Circle().fill(color).frame(width: 12, height: 12)
            TextField("Player name", text: $name)
                .foregroundStyle(.white)
                .textInputAutocapitalization(.words)
            if canRemove {
                Button(action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
        }
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}
