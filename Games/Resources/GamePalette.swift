import SwiftUI

/// A game's own two-color identity, used by the home screen to render each entry in that
/// game's colors instead of everything borrowing Wavelength's pink/blue. Individual games are
/// still free to ignore this entirely once inside their own view (Peg Hop does, in favor of its
/// scheme-aware monochrome `PegHopTheme`) — this is just what the home screen pulls from.
struct GamePalette {
    let primary: Color
    let secondary: Color

    var iconGradient: LinearGradient {
        LinearGradient(colors: [primary, secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension GamePalette {
    static let wavelength = GamePalette(primary: Theme.accent, secondary: Theme.accentSecondary)

    /// Mirrors `PegHopTheme`'s stark monochrome board — a flat white icon rather than a
    /// gradient, matching Peg Hop's own "no color" identity.
    static let pegHop = GamePalette(primary: .white, secondary: Color(white: 0.7))

    static let poker = GamePalette(
        primary: Color(red: 0.18, green: 0.58, blue: 0.34),
        secondary: Color(red: 0.85, green: 0.68, blue: 0.25)
    )

    static let acesUp = GamePalette(
        primary: Color(red: 0.95, green: 0.55, blue: 0.15),
        secondary: Color(red: 0.85, green: 0.22, blue: 0.25)
    )

    static let dice = GamePalette(
        primary: Color(red: 0.22, green: 0.8, blue: 0.7),
        secondary: Color(red: 0.55, green: 0.35, blue: 0.92)
    )

    static let yahtzee = GamePalette(
        primary: Color(red: 0.85, green: 0.2, blue: 0.25),
        secondary: Color(red: 0.95, green: 0.75, blue: 0.2)
    )

    static let cilo = GamePalette(
        primary: Color(red: 0.15, green: 0.45, blue: 0.85),
        secondary: Color(red: 0.35, green: 0.85, blue: 0.65)
    )
}
