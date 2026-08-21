import Foundation

/// The 13 standard Yahtzee scorecard categories, in scorecard order. Scoring follows the base
/// US rules — the optional "Yahtzee as joker" variant (using an extra Yahtzee to fill full
/// house/straight boxes) is not implemented; an extra Yahtzee still earns its 100-point bonus,
/// it just has to be filed into a normal category using that category's own formula.
enum YahtzeeCategory: String, CaseIterable, Identifiable {
    case ones, twos, threes, fours, fives, sixes
    case threeOfAKind, fourOfAKind, fullHouse, smallStraight, largeStraight, yahtzee, chance

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ones: "Ones"
        case .twos: "Twos"
        case .threes: "Threes"
        case .fours: "Fours"
        case .fives: "Fives"
        case .sixes: "Sixes"
        case .threeOfAKind: "Three of a Kind"
        case .fourOfAKind: "Four of a Kind"
        case .fullHouse: "Full House"
        case .smallStraight: "Small Straight"
        case .largeStraight: "Large Straight"
        case .yahtzee: "Yahtzee"
        case .chance: "Chance"
        }
    }

    var isUpperSection: Bool {
        switch self {
        case .ones, .twos, .threes, .fours, .fives, .sixes: true
        default: false
        }
    }

    /// The upper-section categories' matching face value (1...6), or nil for lower-section ones.
    private var upperFaceValue: Int? {
        switch self {
        case .ones: 1
        case .twos: 2
        case .threes: 3
        case .fours: 4
        case .fives: 5
        case .sixes: 6
        default: nil
        }
    }

    func score(for dice: [Int]) -> Int {
        if let face = upperFaceValue {
            return dice.filter { $0 == face }.count * face
        }
        let counts = Dictionary(grouping: dice, by: { $0 }).mapValues(\.count)
        switch self {
        case .threeOfAKind:
            return counts.values.contains(where: { $0 >= 3 }) ? dice.reduce(0, +) : 0
        case .fourOfAKind:
            return counts.values.contains(where: { $0 >= 4 }) ? dice.reduce(0, +) : 0
        case .fullHouse:
            return counts.values.sorted() == [2, 3] ? 25 : 0
        case .smallStraight:
            let distinct = Set(dice)
            let runs: [Set<Int>] = [[1, 2, 3, 4], [2, 3, 4, 5], [3, 4, 5, 6]].map(Set.init)
            return runs.contains { $0.isSubset(of: distinct) } ? 30 : 0
        case .largeStraight:
            let distinct = Set(dice)
            return distinct == Set(1...5) || distinct == Set(2...6) ? 40 : 0
        case .yahtzee:
            return counts.values.contains(5) ? 50 : 0
        case .chance:
            return dice.reduce(0, +)
        default:
            return 0
        }
    }
}
