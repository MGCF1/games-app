import Foundation

enum PlayMode: Codable, Equatable {
    case passAndPlay
    case sharePlay
}

enum GuessDirection: String, Codable {
    case left
    case right
}

enum RoundPhase: Codable, Equatable {
    /// No game in progress yet.
    case setup
    /// SharePlay only: waiting for a participant to claim the Psychic role for this round.
    case awaitingPsychicClaim
    /// Pass & Play only: cover screen shown before handing the device to the Psychic.
    case passToPsychic
    /// Psychic sees the hidden target and enters a clue.
    case psychicViewing
    /// Pass & Play only: cover screen shown before handing the device to the guessers.
    case passToGuessers
    /// Guessers drag the marker along the spectrum.
    case guessing
    /// The other team calls Left/Right of the locked marker for a bonus point.
    case bonusGuessing
    /// Target revealed, score shown for the round.
    case revealed
    /// A team reached the winning score.
    case gameOver
}
