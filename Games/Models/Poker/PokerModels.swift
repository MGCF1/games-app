import Foundation

enum Street: Int, CaseIterable {
    case preflop, flop, turn, river

    var next: Street? { Street(rawValue: rawValue + 1) }
}

enum PokerPhase: Equatable {
    /// No hand in progress yet; player-entry screen.
    case setup
    /// Pass & Play cover screen shown before the current actor sees their hand.
    case passToPlayer
    /// The current actor sees their hole cards and the betting controls.
    case playerTurn
    /// Hand is over; reveal remaining hands and award the pot(s).
    case showdown
    /// A player has run out of chips and the game has ended.
    case gameOver
}

enum PokerAction: Equatable {
    case fold
    case check
    case call
    case raise(Int)
    case allIn
}

struct Pot: Identifiable {
    let id = UUID()
    var amount: Int
    var eligiblePlayerIDs: Set<UUID>
}

struct PotAward: Identifiable {
    let id = UUID()
    let amount: Int
    let winnerNames: [String]
    let handLabel: String?
}
