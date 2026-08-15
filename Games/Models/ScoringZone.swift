import Foundation

enum ScoringZone: String, Codable, CaseIterable {
    case bullseye
    case inner
    case outer
    case miss

    static let bullseyeHalfWidth: Double = 3
    static let innerHalfWidth: Double = 8
    static let outerHalfWidth: Double = 15

    var points: Int {
        switch self {
        case .bullseye: return 4
        case .inner: return 3
        case .outer: return 2
        case .miss: return 0
        }
    }

    var label: String {
        switch self {
        case .bullseye: return "Bullseye!"
        case .inner: return "Close!"
        case .outer: return "In the Zone"
        case .miss: return "Miss"
        }
    }

    static func zone(forDistance distance: Double) -> ScoringZone {
        if distance <= bullseyeHalfWidth { return .bullseye }
        if distance <= innerHalfWidth { return .inner }
        if distance <= outerHalfWidth { return .outer }
        return .miss
    }
}
