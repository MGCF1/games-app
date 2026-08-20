import Foundation

struct PokerPlayer: Identifiable, Hashable {
    let id: UUID
    var name: String
    var stack: Int
    var holeCards: [Card] = []
    /// Chips put in during the current betting street (resets each street).
    var streetBet: Int = 0
    /// Total chips put in during the current hand (used for side-pot math).
    var handContribution: Int = 0
    var isFolded: Bool = false
    var isAllIn: Bool = false

    init(id: UUID = UUID(), name: String, stack: Int) {
        self.id = id
        self.name = name
        self.stack = stack
    }

    var isInHand: Bool { !isFolded }
    var canAct: Bool { !isFolded && !isAllIn }
}
