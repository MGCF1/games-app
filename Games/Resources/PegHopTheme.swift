import SwiftUI

/// Peg Hop deliberately breaks from the app-wide `Theme` (pink/blue-accented, built for
/// Wavelength) in favor of a stark monochrome board that flips with the system appearance —
/// black board / white pegs in dark mode, white board / black pegs in light mode — so a peg
/// always reads at maximum contrast against the board. `Theme.accent` marks the cells a
/// selected peg could legally hop to; `formulaHighlight` marks cells matching the active
/// coloring formula; manually "recorded" points use whatever color was picked for them.
enum PegHopTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }

    static func foreground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }

    static func gridLine(_ scheme: ColorScheme) -> Color {
        foreground(scheme).opacity(0.25)
    }

    static func foregroundSecondary(_ scheme: ColorScheme) -> Color {
        foreground(scheme).opacity(0.6)
    }

    static let destinationHighlight = Theme.accent
    static let formulaHighlight = Color.red
}
