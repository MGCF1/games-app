import Foundation

struct Deck {
    private var cards: [Card]

    init() {
        cards = Suit.allCases.flatMap { suit in
            Rank.allCases.map { rank in Card(rank: rank, suit: suit) }
        }
        cards.shuffle()
    }

    mutating func deal() -> Card {
        cards.removeLast()
    }
}
