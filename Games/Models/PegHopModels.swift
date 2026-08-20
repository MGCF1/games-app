import Foundation

/// A single cell on the peg-hop grid, addressed relative to the board's origin.
struct GridPosition: Hashable {
    let x: Int
    let y: Int
}
