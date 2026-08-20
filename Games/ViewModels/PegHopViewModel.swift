import Foundation
import Combine

/// Drives the "Peg Hop" sandbox, based on the classic jumping-pegs puzzle (popularized by
/// 3Blue1Brown/MoMath): a peg hops over any other occupied cell on the board — at any
/// distance or direction — landing on the cell reflected through the jumped peg (i.e. the
/// jumped peg's position plus the same offset again). The jumped-over peg is never removed —
/// both pegs stay on the board, only the hopper relocates. There's no win/lose state, no
/// history, and no undo — Reset just puts the three starting pegs back.
///
/// Tapping an existing peg selects it for hopping; tapping a highlighted cell hops it there;
/// tapping anywhere else clears the selection.
@MainActor
final class PegHopViewModel: ObservableObject {
    /// The board spans -gridRadius...gridRadius on both axes.
    let gridRadius = 16

    @Published private(set) var pegs: Set<GridPosition>
    @Published private(set) var selectedPeg: GridPosition?

    private static let startingPegs: Set<GridPosition> = [
        GridPosition(x: 0, y: 0),
        GridPosition(x: 0, y: 1),
        GridPosition(x: 1, y: 0)
    ]

    init() {
        pegs = Self.startingPegs
    }

    /// Cells the currently selected peg can legally hop to right now.
    var validDestinations: Set<GridPosition> {
        guard let selectedPeg else { return [] }
        return Set(legalMoves(from: selectedPeg))
    }

    /// True once no peg on the board has any legal hop left.
    var isStuck: Bool {
        pegs.allSatisfy { legalMoves(from: $0).isEmpty }
    }

    /// Handles a tap on any cell:
    /// - An existing peg: selects it.
    /// - The already-selected peg: deselects it.
    /// - A highlighted destination while a peg is selected: hops the selected peg there.
    /// - Any other cell: clears the selection (a no-op if nothing was selected).
    func tap(_ position: GridPosition) {
        guard inBounds(position) else { return }

        if let selectedPeg {
            if position == selectedPeg {
                deselect()
            } else if legalMoves(from: selectedPeg).contains(position) {
                move(from: selectedPeg, to: position)
            } else if pegs.contains(position) {
                self.selectedPeg = position
            } else {
                deselect()
            }
        } else if pegs.contains(position) {
            selectedPeg = position
        }
    }

    func deselect() {
        selectedPeg = nil
    }

    func reset() {
        pegs = Self.startingPegs
        selectedPeg = nil
    }

    private func move(from source: GridPosition, to destination: GridPosition) {
        pegs.remove(source)
        pegs.insert(destination)
        selectedPeg = nil
    }

    /// A hop over any other peg `mid` is legal when the landing cell — `mid` reflected
    /// through itself relative to `position` (i.e. `mid` plus the same offset again) — is
    /// empty and still within the board. `mid` can be any other peg on the board, at any
    /// distance or direction, not just an adjacent one.
    private func legalMoves(from position: GridPosition) -> [GridPosition] {
        pegs.compactMap { mid in
            guard mid != position else { return nil }
            let dest = GridPosition(x: mid.x * 2 - position.x, y: mid.y * 2 - position.y)
            guard !pegs.contains(dest), inBounds(dest) else { return nil }
            return dest
        }
    }

    private func inBounds(_ position: GridPosition) -> Bool {
        abs(position.x) <= gridRadius && abs(position.y) <= gridRadius
    }
}
