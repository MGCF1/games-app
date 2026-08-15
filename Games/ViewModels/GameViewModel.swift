import Foundation
import Combine

/// Owns all state for a single game of Wavelength and drives both the Pass & Play
/// and SharePlay flows through the same set of actions. In SharePlay mode, the
/// `broadcast` closure (wired up by `SharePlayCoordinator`) mirrors every locally
/// originated action to the rest of the group session; `apply(remote:)` folds
/// incoming messages from other participants back into local state without
/// re-broadcasting, so state converges across devices.
@MainActor
final class GameViewModel: ObservableObject {
    @Published var mode: PlayMode = .passAndPlay
    @Published var teams: [Team] = []
    @Published var activePsychicTeamIndex: Int = 0
    @Published var currentCard: SpectrumCard?
    @Published var targetPosition: Double = 50
    @Published var markerPosition: Double = 50
    @Published var lockedGuessPosition: Double?
    @Published var clueText: String = ""
    @Published var phase: RoundPhase = .setup
    @Published var lastScoreAwarded: Int = 0
    @Published var lastZone: ScoringZone = .miss
    @Published var bonusDirection: GuessDirection?
    @Published var bonusCorrect: Bool = false
    @Published var roundNumber: Int = 0
    @Published var winningTeamIndex: Int?
    @Published var isLocalPsychic: Bool = true

    let winningScore = 10
    private var usedCardIDs: Set<UUID> = []

    /// Set by `SharePlayCoordinator` to mirror local actions to the group session.
    var broadcast: ((GameMessage) -> Void)?

    var activePsychicTeam: Team? {
        teams.indices.contains(activePsychicTeamIndex) ? teams[activePsychicTeamIndex] : nil
    }

    var guessingTeamIndex: Int {
        guard teams.count > 1 else { return activePsychicTeamIndex }
        return (activePsychicTeamIndex + 1) % teams.count
    }

    var guessingTeam: Team? {
        teams.indices.contains(guessingTeamIndex) ? teams[guessingTeamIndex] : nil
    }

    // MARK: - Locally originated actions

    func startGame(teamNames: [String]) {
        teams = teamNames.map { Team(name: $0) }
        activePsychicTeamIndex = 0
        roundNumber = 0
        usedCardIDs = []
        winningTeamIndex = nil
        broadcast?(.gameStarted(teams: teams))
        startRound()
    }

    func startRound() {
        roundNumber += 1
        let card = SpectrumDeck.randomCard(excluding: usedCardIDs)
        usedCardIDs.insert(card.id)
        currentCard = card
        targetPosition = Double.random(in: 8...92)
        markerPosition = 50
        lockedGuessPosition = nil
        clueText = ""
        lastScoreAwarded = 0
        bonusDirection = nil
        bonusCorrect = false

        switch mode {
        case .passAndPlay:
            isLocalPsychic = true
            phase = .passToPsychic
        case .sharePlay:
            isLocalPsychic = false
            phase = .awaitingPsychicClaim
        }

        broadcast?(.newRound(card: card, target: targetPosition, roundNumber: roundNumber, psychicTeamIndex: activePsychicTeamIndex))
    }

    /// SharePlay only: called when a participant taps "I'm the Psychic" for this round.
    func claimPsychicRole(participantID: String) {
        isLocalPsychic = true
        phase = .psychicViewing
        broadcast?(.psychicClaimed(participantID: participantID))
    }

    func psychicReadyToPass() {
        phase = mode == .passAndPlay ? .passToGuessers : .guessing
        broadcast?(.phaseChanged(phase))
    }

    func guessersReady() {
        phase = .guessing
        broadcast?(.phaseChanged(phase))
    }

    func updateClue(_ text: String) {
        clueText = text
        broadcast?(.clueChanged(text))
    }

    func updateMarker(_ position: Double) {
        markerPosition = position.clamped(to: 0...100)
        broadcast?(.markerMoved(markerPosition))
    }

    func lockGuess() {
        lockedGuessPosition = markerPosition
        phase = .bonusGuessing
        broadcast?(.guessLocked(markerPosition))
        broadcast?(.phaseChanged(phase))
    }

    func submitBonusGuess(_ direction: GuessDirection?) {
        bonusDirection = direction
        broadcast?(.bonusGuess(direction))
        reveal()
    }

    func advanceToNextRound() {
        guard !teams.isEmpty else { return }
        activePsychicTeamIndex = (activePsychicTeamIndex + 1) % teams.count
        broadcast?(.nextRoundRequested)
        startRound()
    }

    func resetGame() {
        phase = .setup
        teams = []
        winningTeamIndex = nil
        currentCard = nil
        roundNumber = 0
        usedCardIDs = []
    }

    // MARK: - Scoring

    private func reveal() {
        let guess = lockedGuessPosition ?? markerPosition
        let distance = abs(targetPosition - guess)
        let zone = ScoringZone.zone(forDistance: distance)
        lastZone = zone
        lastScoreAwarded = zone.points

        if teams.indices.contains(activePsychicTeamIndex) {
            teams[activePsychicTeamIndex].score += zone.points
        }

        if let direction = bonusDirection {
            let correct = (direction == .left && targetPosition < guess) || (direction == .right && targetPosition > guess)
            bonusCorrect = correct
            if correct, teams.indices.contains(guessingTeamIndex), guessingTeamIndex != activePsychicTeamIndex {
                teams[guessingTeamIndex].score += 1
            }
        }

        phase = .revealed
        broadcast?(.reveal(scores: teams))
        checkForWinner()
    }

    private func checkForWinner() {
        guard teams.contains(where: { $0.score >= winningScore }) else { return }
        winningTeamIndex = teams.enumerated().max(by: { $0.element.score < $1.element.score })?.offset
        phase = .gameOver
    }

    // MARK: - Remote message application (no re-broadcast)

    func apply(remote message: GameMessage) {
        switch message {
        case .gameStarted(let teams):
            self.teams = teams
            self.roundNumber = 0
            self.winningTeamIndex = nil

        case .newRound(let card, let target, let roundNumber, let psychicTeamIndex):
            currentCard = card
            targetPosition = target
            self.roundNumber = roundNumber
            activePsychicTeamIndex = psychicTeamIndex
            markerPosition = 50
            lockedGuessPosition = nil
            clueText = ""
            lastScoreAwarded = 0
            bonusDirection = nil
            bonusCorrect = false
            isLocalPsychic = false
            phase = .awaitingPsychicClaim

        case .psychicClaimed:
            isLocalPsychic = false
            phase = .guessing

        case .clueChanged(let text):
            clueText = text

        case .phaseChanged(let phase):
            self.phase = phase

        case .markerMoved(let position):
            markerPosition = position

        case .guessLocked(let position):
            lockedGuessPosition = position

        case .bonusGuess(let direction):
            bonusDirection = direction

        case .reveal(let scores):
            teams = scores
            let guess = lockedGuessPosition ?? markerPosition
            let distance = abs(targetPosition - guess)
            lastZone = ScoringZone.zone(forDistance: distance)
            lastScoreAwarded = lastZone.points
            phase = .revealed
            checkForWinner()

        case .nextRoundRequested:
            break
        }
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
