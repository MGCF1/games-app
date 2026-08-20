import Foundation

enum AcesUpOutcome {
    case inProgress
    case won
    case lost
}

/// Solo "Aces Up" (a.k.a. Idiot's Delight): four tableau piles, discard the lower
/// of two same-suit top cards, move a lone top card onto an empty pile to dig
/// deeper, and deal a new row from the stock when you're out of moves. You win
/// by clearing the stock down to just the four aces.
@MainActor
final class AcesUpViewModel: ObservableObject {
    @Published var piles: [[Card]] = Array(repeating: [], count: 4)
    @Published var stock: [Card] = []
    @Published var selectedPileIndex: Int?
    @Published var outcome: AcesUpOutcome = .inProgress

    var cardsRemaining: Int {
        piles.reduce(0) { $0 + $1.count } + stock.count
    }

    func startGame() {
        var deck = Deck()
        piles = (0..<4).map { _ in [deck.deal()] }
        stock = (0..<48).map { _ in deck.deal() }
        selectedPileIndex = nil
        outcome = .inProgress
    }

    func reset() {
        piles = Array(repeating: [], count: 4)
        stock = []
        selectedPileIndex = nil
        outcome = .inProgress
    }

    func isDiscardable(_ pileIndex: Int) -> Bool {
        guard let card = piles[pileIndex].last else { return false }
        return piles.indices.contains { other in
            guard other != pileIndex, let otherTop = piles[other].last else { return false }
            return otherTop.suit == card.suit && otherTop.rank > card.rank
        }
    }

    /// Single tap handles both actions: discards an eligible top card immediately,
    /// or selects/moves a card onto an empty pile.
    func tapPile(_ index: Int) {
        guard outcome == .inProgress else { return }

        if piles[index].isEmpty {
            if let selected = selectedPileIndex, selected != index, !piles[selected].isEmpty {
                piles[index].append(piles[selected].removeLast())
                selectedPileIndex = nil
                evaluateOutcome()
            }
            return
        }

        if selectedPileIndex == index {
            selectedPileIndex = nil
            return
        }

        if isDiscardable(index) {
            piles[index].removeLast()
            selectedPileIndex = nil
            evaluateOutcome()
            return
        }

        selectedPileIndex = index
    }

    func dealNextRow() {
        guard outcome == .inProgress, !stock.isEmpty else { return }
        for i in piles.indices {
            if let card = stock.popLast() {
                piles[i].append(card)
            }
        }
        selectedPileIndex = nil
        evaluateOutcome()
    }

    func giveUp() {
        guard outcome == .inProgress else { return }
        outcome = .lost
    }

    private func evaluateOutcome() {
        guard stock.isEmpty else { return }

        let remaining = piles.flatMap { $0 }
        if remaining.count == 4, remaining.allSatisfy({ $0.rank == .ace }) {
            outcome = .won
            return
        }

        let anyDiscardable = piles.indices.contains { isDiscardable($0) }
        let anyEmptyPile = piles.contains { $0.isEmpty }
        if !anyDiscardable && !anyEmptyPile {
            outcome = .lost
        }
    }
}
