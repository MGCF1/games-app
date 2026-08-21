import Foundation

/// Standard 5-dice Yahtzee: up to 3 rolls per turn with the ability to hold dice between rolls,
/// then file the turn's dice into one of the 13 scorecard categories. Reuses the same
/// roll-N-dice physics mechanic as the plain Dice game — tap a die to hold it (see
/// `DiceSceneView.onDieTapped`), or drag/flick the tray itself for a reroll exactly like the
/// plain Dice game, gated by `canRoll` (see `DiceSceneView.canRoll`) so it can't exceed the
/// 3-rolls-per-turn rule the Reroll button already enforces.
@MainActor
final class YahtzeeViewModel: ObservableObject {
    static let diceCount = 5
    static let maxRollsPerTurn = 3

    @Published var dice: [Int] = Array(repeating: 1, count: diceCount)
    @Published var heldIndices: Set<Int> = []
    @Published var rollsUsedThisTurn = 0
    @Published var isRolling = false
    @Published var rollTrigger = 0
    @Published var scores: [YahtzeeCategory: Int] = [:]
    /// Count of extra Yahtzees rolled after the Yahtzee box is already filled with 50 — each is
    /// worth a 100-point bonus on top of whatever category that turn's dice end up scored into.
    @Published var yahtzeeBonusCount = 0

    var hasRolledThisTurn: Bool { rollsUsedThisTurn > 0 }
    var rollsRemaining: Int { Self.maxRollsPerTurn - rollsUsedThisTurn }
    var isGameOver: Bool { scores.count == YahtzeeCategory.allCases.count }
    var canRoll: Bool { !isRolling && rollsRemaining > 0 && !isGameOver }

    var upperSectionTotal: Int {
        YahtzeeCategory.allCases.filter(\.isUpperSection).reduce(0) { $0 + (scores[$1] ?? 0) }
    }
    var upperBonus: Int { upperSectionTotal >= 63 ? 35 : 0 }
    var lowerSectionTotal: Int {
        YahtzeeCategory.allCases.filter { !$0.isUpperSection }.reduce(0) { $0 + (scores[$1] ?? 0) }
    }
    var grandTotal: Int { upperSectionTotal + upperBonus + lowerSectionTotal + yahtzeeBonusCount * 100 }

    func roll() {
        guard canRoll else { return }
        isRolling = true
        rollTrigger += 1
    }

    /// Called when a reroll starts on its own (an on-screen flick, layered onto the tap-to-hold
    /// tray — see `DiceSceneView.canRoll`) rather than via `roll()`. Same UI-facing effect
    /// (disables the Reroll button, "Rolling…" state) without touching `rollTrigger`, which the
    /// coordinator has already started throwing for itself.
    func startRolling() {
        guard canRoll else { return }
        isRolling = true
    }

    func toggleHold(at index: Int) {
        guard hasRolledThisTurn, !isRolling, !isGameOver else { return }
        if heldIndices.contains(index) {
            heldIndices.remove(index)
        } else {
            heldIndices.insert(index)
        }
    }

    func applySettledResults(_ values: [Int]) {
        dice = values
        isRolling = false
        rollsUsedThisTurn += 1
        if Set(values).count == 1, scores[.yahtzee] == 50 {
            yahtzeeBonusCount += 1
        }
    }

    func score(category: YahtzeeCategory) {
        guard hasRolledThisTurn, scores[category] == nil, !isRolling else { return }
        scores[category] = category.score(for: dice)
        startNewTurn()
    }

    func resetGame() {
        scores = [:]
        yahtzeeBonusCount = 0
        startNewTurn()
    }

    private func startNewTurn() {
        heldIndices = []
        rollsUsedThisTurn = 0
    }
}
