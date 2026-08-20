import Foundation
import Combine
import SwiftUI

/// Drives the "Peg Hop" sandbox, based on the classic jumping-pegs puzzle (popularized by
/// 3Blue1Brown/MoMath): a peg hops over any other occupied cell on the board — at any
/// distance or direction — landing on the cell reflected through the jumped peg (i.e. the
/// jumped peg's position plus the same offset again). The jumped-over peg is never removed —
/// both pegs stay on the board, only the hopper relocates. There's no win/lose state, no
/// history, and no undo — Reset just puts the three starting pegs back.
///
/// Tapping an existing peg selects it for hopping; tapping a highlighted destination while a
/// peg is selected hops it there; tapping any other cell while a peg is selected just
/// deselects it. Tapping a plain empty cell with *nothing* selected opens a color-picker
/// sheet to "record" that point — see `markingTarget`/`markCell(_:color:)`. Separately,
/// `isOddCoordinateRuleEnabled` colors every cell whose x and y are both odd; neither the
/// manual marks nor that rule are affected by Reset, since they're an annotation layer
/// independent of the peg puzzle itself.
@MainActor
final class PegHopViewModel: ObservableObject {
    /// The board spans -gridRadius...gridRadius on both axes.
    let gridRadius = 16

    @Published private(set) var pegs: Set<GridPosition>
    @Published private(set) var selectedPeg: GridPosition?

    /// The empty cell most recently tapped, awaiting a color choice in the "record a point"
    /// sheet. `nil` when no sheet should be showing.
    @Published private(set) var markingTarget: GridPosition?
    @Published private(set) var markedCells: [GridPosition: Color] = [:]

    /// The one hardcoded coloring rule: highlight every cell whose x and y are both odd.
    /// Deliberately not a general formula system — just a single toggle.
    @Published private(set) var isOddCoordinateRuleEnabled = false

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

    func markColor(at position: GridPosition) -> Color? {
        markedCells[position]
    }

    /// True when the odd-coordinate rule is on and `position` matches it (both x and y odd).
    /// `% 2 != 0` correctly identifies odd values for negative coordinates too — Swift's `%`
    /// gives a nonzero remainder either way, only its sign differs.
    func matchesOddCoordinateRule(_ position: GridPosition) -> Bool {
        guard isOddCoordinateRuleEnabled else { return false }
        return position.x % 2 != 0 && position.y % 2 != 0
    }

    func toggleOddCoordinateRule() {
        isOddCoordinateRuleEnabled.toggle()
    }

    /// Handles a tap on any cell:
    /// - An existing peg: selects it (or deselects it if it was already selected).
    /// - A highlighted destination while a peg is selected: hops the selected peg there.
    /// - Any other cell while a peg is selected: just deselects it — no marking sheet.
    /// - A plain empty cell with nothing selected: opens the "record a point" sheet for that
    ///   cell via `markingTarget`.
    func tap(_ position: GridPosition) {
        guard inBounds(position) else { return }

        if pegs.contains(position) {
            selectedPeg = (position == selectedPeg) ? nil : position
            return
        }

        if let selectedPeg {
            if legalMoves(from: selectedPeg).contains(position) {
                move(from: selectedPeg, to: position)
            } else {
                deselect()
            }
            return
        }

        markingTarget = position
    }

    func deselect() {
        selectedPeg = nil
    }

    func reset() {
        pegs = Self.startingPegs
        selectedPeg = nil
    }

    // MARK: - Point marking

    func markCell(_ position: GridPosition, color: Color) {
        markedCells[position] = color
    }

    func clearMark(_ position: GridPosition) {
        markedCells[position] = nil
    }

    func dismissMarking() {
        markingTarget = nil
    }

    // MARK: - Move rule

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

    private func move(from source: GridPosition, to destination: GridPosition) {
        pegs.remove(source)
        pegs.insert(destination)
        selectedPeg = nil
    }

    private func inBounds(_ position: GridPosition) -> Bool {
        abs(position.x) <= gridRadius && abs(position.y) <= gridRadius
    }
}
