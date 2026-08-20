import Foundation

enum HandCategory: Int, Comparable {
    case highCard = 1
    case pair
    case twoPair
    case trips
    case straight
    case flush
    case fullHouse
    case quads
    case straightFlush

    static func < (lhs: HandCategory, rhs: HandCategory) -> Bool { lhs.rawValue < rhs.rawValue }

    var label: String {
        switch self {
        case .highCard: return "High Card"
        case .pair: return "Pair"
        case .twoPair: return "Two Pair"
        case .trips: return "Three of a Kind"
        case .straight: return "Straight"
        case .flush: return "Flush"
        case .fullHouse: return "Full House"
        case .quads: return "Four of a Kind"
        case .straightFlush: return "Straight Flush"
        }
    }
}

struct HandValue: Comparable {
    let category: HandCategory
    /// Tiebreak ranks in descending priority order (e.g. trips rank, then kickers).
    let kickers: [Int]
    let bestFive: [Card]

    static func < (lhs: HandValue, rhs: HandValue) -> Bool {
        if lhs.category != rhs.category { return lhs.category < rhs.category }
        return lhs.kickers.lexicographicallyPrecedes(rhs.kickers)
    }

    static func == (lhs: HandValue, rhs: HandValue) -> Bool {
        lhs.category == rhs.category && lhs.kickers == rhs.kickers
    }
}

enum PokerHandEvaluator {
    /// Evaluates the best possible 5-card hand out of 5-7 candidate cards.
    static func bestHand(from cards: [Card]) -> HandValue {
        precondition(cards.count >= 5, "Need at least 5 cards to evaluate a poker hand")
        var best: HandValue?
        for combo in combinations(cards, choose: 5) {
            let value = evaluateFive(combo)
            if best == nil || value > best! {
                best = value
            }
        }
        return best!
    }

    private static func evaluateFive(_ cards: [Card]) -> HandValue {
        let ranksDesc = cards.map { $0.rank.rawValue }.sorted(by: >)
        let isFlush = Set(cards.map { $0.suit }).count == 1

        let uniqueRanksDesc = Array(Set(ranksDesc)).sorted(by: >)
        var straightHigh: Int?
        if uniqueRanksDesc.count == 5 {
            if uniqueRanksDesc.first! - uniqueRanksDesc.last! == 4 {
                straightHigh = uniqueRanksDesc.first
            } else if uniqueRanksDesc == [14, 5, 4, 3, 2] {
                straightHigh = 5
            }
        }

        var countByRank: [Int: Int] = [:]
        for r in ranksDesc { countByRank[r, default: 0] += 1 }
        let groups = countByRank.sorted { a, b in
            a.value != b.value ? a.value > b.value : a.key > b.key
        }
        let groupRanks = groups.map { $0.key }

        let category: HandCategory
        let kickers: [Int]

        if isFlush, let high = straightHigh {
            category = .straightFlush
            kickers = [high]
        } else if groups[0].value == 4 {
            category = .quads
            kickers = groupRanks
        } else if groups[0].value == 3 && groups[1].value == 2 {
            category = .fullHouse
            kickers = groupRanks
        } else if isFlush {
            category = .flush
            kickers = ranksDesc
        } else if let high = straightHigh {
            category = .straight
            kickers = [high]
        } else if groups[0].value == 3 {
            category = .trips
            kickers = groupRanks
        } else if groups[0].value == 2 && groups[1].value == 2 {
            category = .twoPair
            kickers = groupRanks
        } else if groups[0].value == 2 {
            category = .pair
            kickers = groupRanks
        } else {
            category = .highCard
            kickers = ranksDesc
        }

        return HandValue(category: category, kickers: kickers, bestFive: cards)
    }

    private static func combinations<T>(_ items: [T], choose k: Int) -> [[T]] {
        guard k <= items.count else { return [] }
        guard k > 0 else { return [[]] }
        if k == items.count { return [items] }

        var result: [[T]] = []
        func pick(_ start: Int, _ current: [T]) {
            if current.count == k {
                result.append(current)
                return
            }
            guard start < items.count else { return }
            let remaining = k - current.count
            guard items.count - start >= remaining else { return }
            pick(start + 1, current + [items[start]])
            pick(start + 1, current)
        }
        pick(0, [])
        return result
    }
}
