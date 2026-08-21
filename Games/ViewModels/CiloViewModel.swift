import Foundation

/// One round's result: an automatic win/loss, or a "point" (the odd die out of a pair) that
/// stands as the round's score. Three dice all showing different values that aren't 4-5-6 or
/// 1-2-3 is a "no point" — traditionally rerolled until it resolves, capped here at 3 rolls.
enum CiloOutcome {
    case win(description: String)
    case lose
    case point(Int)

    static func classify(_ dice: [Int]) -> CiloOutcome? {
        let sorted = dice.sorted()
        if sorted == [4, 5, 6] { return .win(description: "4-5-6") }
        if sorted == [1, 2, 3] { return .lose }
        let counts = Dictionary(grouping: dice, by: { $0 })
        if let triple = counts.first(where: { $0.value.count == 3 })?.key {
            return .win(description: "Triple \(triple)s")
        }
        if let pairValue = counts.first(where: { $0.value.count == 2 })?.key,
           let odd = dice.first(where: { $0 != pairValue }) {
            return .point(odd)
        }
        return nil
    }
}

/// Cee-Lo (also spelled Cilo/Celo/Cielo/C-Lo): the classic 3-dice game. Each round rolls up to
/// 3 times (auto-rerolling only while the result is undecided) and resolves to a win, a loss,
/// or a point value. Non-gambling, non-banker version — a single player just plays out rounds
/// against no one, reusing the same roll-N-dice mechanic as the plain Dice game but fixed at 3
/// dice (no hold either — Cee-Lo has no hold/keep step) and tracking a running tally instead of
/// a bet.
@MainActor
final class CiloViewModel: ObservableObject {
    static let diceCount = 3
    static let maxRollsPerRound = 3

    @Published var dice: [Int] = [1, 1, 1]
    @Published var isRolling = false
    @Published var rollTrigger = 0
    @Published var resultText = "Roll to play"
    @Published var wins = 0
    @Published var losses = 0
    @Published var pointRounds = 0

    private var rollsThisRound = 0

    var canRoll: Bool { !isRolling }

    func roll() {
        guard canRoll else { return }
        isRolling = true
        rollsThisRound = 0
        resultText = "Rolling…"
        rollTrigger += 1
    }

    /// Called when dice start moving on their own — a phone fling or an on-screen flick —
    /// rather than via `roll()`. Same UI-facing effect (Rolling… text, disabled Roll button)
    /// without touching `rollTrigger`, since the coordinator has already set the dice in motion
    /// itself; incrementing it here would trigger a redundant second throw.
    func startRolling() {
        guard canRoll else { return }
        isRolling = true
        rollsThisRound = 0
        resultText = "Rolling…"
    }

    func applySettledResults(_ values: [Int]) {
        dice = values
        rollsThisRound += 1

        if let outcome = CiloOutcome.classify(values) {
            isRolling = false
            switch outcome {
            case .win(let description):
                wins += 1
                resultText = "\(description) — Win!"
            case .lose:
                losses += 1
                resultText = "1-2-3 — Lose"
            case .point(let point):
                pointRounds += 1
                resultText = "Point: \(point)"
            }
        } else if rollsThisRound >= Self.maxRollsPerRound {
            isRolling = false
            resultText = "No decision after 3 rolls — roll again"
        } else {
            resultText = "No point — rolling again…"
            rollTrigger += 1
        }
    }
}
