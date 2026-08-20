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
/// Tapping an existing peg selects it for hopping; tapping a highlighted cell hops it there.
/// Tapping any other empty cell opens a color-picker sheet to "record" that point — see
/// `markingTarget`/`markCell(_:color:)`. Separately, `formulaText` can color every cell that
/// matches a small boolean formula over its `x`/`y` coordinates (see `PegHopFormula`);
/// neither the manual marks nor the formula are affected by Reset, since they're an
/// annotation layer independent of the peg puzzle itself.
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

    /// Raw formula text, editable directly from the toolbar's formula popover.
    @Published var formulaText: String = ""
    @Published private(set) var isFormulaEnabled = false
    @Published private(set) var formulaErrorMessage: String?

    private var compiledFormula: PegHopFormula?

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

    /// Whether a formula has ever been successfully compiled — used to keep the "enabled"
    /// toggle disabled until there's something valid for it to enable.
    var hasCompiledFormula: Bool {
        compiledFormula != nil
    }

    func markColor(at position: GridPosition) -> Color? {
        markedCells[position]
    }

    func formulaMatches(_ position: GridPosition) -> Bool {
        guard isFormulaEnabled, let compiledFormula else { return false }
        return compiledFormula.matches(x: position.x, y: position.y)
    }

    /// Handles a tap on any cell:
    /// - An existing peg: selects it (or deselects it if it was already selected).
    /// - A highlighted destination while a peg is selected: hops the selected peg there.
    /// - Any other empty cell: clears any selection and opens the "record a point" sheet for
    ///   that cell via `markingTarget`.
    func tap(_ position: GridPosition) {
        guard inBounds(position) else { return }

        if pegs.contains(position) {
            selectedPeg = (position == selectedPeg) ? nil : position
            return
        }

        if let selectedPeg, legalMoves(from: selectedPeg).contains(position) {
            move(from: selectedPeg, to: position)
            return
        }

        deselect()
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

    // MARK: - Formula coloring

    /// Parses `formulaText` and, if it's valid, compiles and enables it. An empty string
    /// clears any existing formula; invalid text leaves the previous compiled formula alone
    /// (so a typo while editing doesn't blow away a formula that was already working) and
    /// surfaces `formulaErrorMessage` instead.
    func applyFormula() {
        let trimmed = formulaText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            compiledFormula = nil
            formulaErrorMessage = nil
            isFormulaEnabled = false
            return
        }
        guard let formula = PegHopFormula.parse(trimmed) else {
            formulaErrorMessage = "Couldn't understand that formula."
            return
        }
        compiledFormula = formula
        formulaErrorMessage = nil
        isFormulaEnabled = true
    }

    func toggleFormulaEnabled() {
        guard compiledFormula != nil else { return }
        isFormulaEnabled.toggle()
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
