import SwiftUI

struct YahtzeeView: View {
    @StateObject private var viewModel = YahtzeeViewModel()
    @State private var showScorecard = false

    var body: some View {
        DiceSceneView(
            diceCount: YahtzeeViewModel.diceCount,
            results: viewModel.dice,
            rollTrigger: viewModel.rollTrigger,
            heldIndices: viewModel.heldIndices,
            heldColor: GamePalette.yahtzee.primary,
            onSettled: { values in viewModel.applySettledResults(values) },
            onRollStarted: { viewModel.startRolling() },
            onDieTapped: { index in viewModel.toggleHold(at: index) },
            canRoll: { viewModel.canRoll }
        )
        .ignoresSafeArea()
        .navigationTitle("Yahtzee")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
        .overlay(alignment: .top) {
            if viewModel.hasRolledThisTurn && !viewModel.isGameOver {
                Text("Tap dice to hold, then reroll or score")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 60)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    showScorecard = true
                } label: {
                    VStack(spacing: 0) {
                        Text("Scorecard").font(.caption2)
                        Text("\(viewModel.grandTotal) pts").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                }

                Spacer()

                Button(rollButtonTitle) {
                    viewModel.roll()
                }
                .disabled(!viewModel.canRoll)
            }
        }
        .sheet(isPresented: $showScorecard) {
            YahtzeeScorecardView(viewModel: viewModel) { category in
                viewModel.score(category: category)
                showScorecard = false
            }
        }
        .onChange(of: viewModel.rollsRemaining) { _, remaining in
            if remaining == 0 { showScorecard = true }
        }
        .onChange(of: viewModel.isGameOver) { _, gameOver in
            if gameOver { showScorecard = true }
        }
    }

    private var rollButtonTitle: String {
        if viewModel.isGameOver { return "Game Over" }
        if !viewModel.hasRolledThisTurn { return "Roll" }
        return "Reroll (\(viewModel.rollsRemaining) left)"
    }
}

private struct YahtzeeScorecardView: View {
    @ObservedObject var viewModel: YahtzeeViewModel
    let onCategoryTapped: (YahtzeeCategory) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Upper Section") {
                    ForEach(YahtzeeCategory.allCases.filter(\.isUpperSection)) { row(for: $0) }
                    HStack {
                        Text("Bonus (63+ → +35)")
                        Spacer()
                        Text("\(viewModel.upperBonus)")
                    }
                    .foregroundStyle(.secondary)
                }

                Section("Lower Section") {
                    ForEach(YahtzeeCategory.allCases.filter { !$0.isUpperSection }) { row(for: $0) }
                    if viewModel.yahtzeeBonusCount > 0 {
                        HStack {
                            Text("Yahtzee Bonus ×\(viewModel.yahtzeeBonusCount)")
                            Spacer()
                            Text("+\(viewModel.yahtzeeBonusCount * 100)")
                        }
                        .foregroundStyle(.secondary)
                    }
                }

                Section {
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text("\(viewModel.grandTotal)").font(.headline)
                    }
                }

                if viewModel.isGameOver {
                    Section {
                        Button("New Game") {
                            viewModel.resetGame()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(viewModel.isGameOver ? "Game Over" : "Scorecard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for category: YahtzeeCategory) -> some View {
        let filledScore = viewModel.scores[category]
        Button {
            onCategoryTapped(category)
        } label: {
            HStack {
                Text(category.displayName)
                Spacer()
                if let filledScore {
                    Text("\(filledScore)")
                } else if viewModel.hasRolledThisTurn {
                    Text("\(category.score(for: viewModel.dice))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
        }
        .disabled(filledScore != nil || !viewModel.hasRolledThisTurn)
        .foregroundStyle(.primary)
    }
}
