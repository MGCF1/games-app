import Foundation

/// Messages broadcast between devices over the GroupSessionMessenger to keep
/// every participant's local `GameViewModel` in sync during a SharePlay session.
enum GameMessage: Codable {
    case gameStarted(teams: [Team])
    case newRound(card: SpectrumCard, target: Double, roundNumber: Int, psychicTeamIndex: Int)
    case psychicClaimed(participantID: String)
    case clueChanged(String)
    case phaseChanged(RoundPhase)
    case markerMoved(Double)
    case guessLocked(Double)
    case bonusGuess(GuessDirection?)
    case reveal(scores: [Team])
    case nextRoundRequested
}
