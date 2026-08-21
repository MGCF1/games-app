import Foundation

/// Solo dice roller: pick how many dice to roll, roll them, see the results.
@MainActor
final class DiceViewModel: ObservableObject {
    static let diceRange = 1...6

    @Published var diceCount: Int = 2
    @Published var results: [Int] = []
    @Published var isRolling = false
    /// Increments on every roll — the one unambiguous "throw the dice now" signal for the 3D
    /// dice view to key its throw off of.
    @Published var rollTrigger: Int = 0

    var total: Int { results.reduce(0, +) }

    /// Triggers the throw; the actual values come from where physics lands the dice, reported
    /// back through `applySettledResults`.
    func roll() {
        results = []
        isRolling = true
        rollTrigger += 1
    }

    func applySettledResults(_ values: [Int]) {
        results = values
        isRolling = false
    }

    /// Called when the dice start moving on their own (a phone fling) rather than via `roll()`
    /// — same UI-facing effect (clears the stale total, shows "Rolling…", disables controls)
    /// without touching `rollTrigger`, which is reserved for the explicit button press.
    func startRolling() {
        results = []
        isRolling = true
    }
}
