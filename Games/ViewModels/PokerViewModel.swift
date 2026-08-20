import Foundation

struct ShowdownReveal: Identifiable {
    let id: UUID
    let name: String
    let cards: [Card]
    let handLabel: String?
    let folded: Bool
}

/// Owns all state for a Pass & Play game of No-Limit Texas Hold'em: dealing,
/// blinds, betting-round turn order, street progression, side pots at
/// showdown, and elimination. There is no networked/SharePlay mode here —
/// every action is local, driven by whoever is holding the device.
@MainActor
final class PokerViewModel: ObservableObject {
    @Published var players: [PokerPlayer] = []
    @Published var dealerIndex: Int = 0
    @Published var smallBlindIndex: Int = 0
    @Published var bigBlindIndex: Int = 0
    @Published var communityCards: [Card] = []
    @Published var street: Street = .preflop
    @Published var phase: PokerPhase = .setup
    @Published var actingIndex: Int = 0
    @Published var currentBet: Int = 0
    @Published var minRaise: Int = 0
    @Published var handNumber: Int = 0
    @Published var pots: [Pot] = []
    @Published var potAwards: [PotAward] = []
    @Published var showdownReveals: [ShowdownReveal] = []
    @Published var wonByFold: Bool = false
    @Published var winnerName: String?

    let smallBlind = 10
    let bigBlind = 20
    let startingStack = 1000

    private var deck = Deck()

    var actingPlayer: PokerPlayer? {
        players.indices.contains(actingIndex) ? players[actingIndex] : nil
    }

    var callAmount: Int {
        max(0, currentBet - (actingPlayer?.streetBet ?? 0))
    }

    var canCheck: Bool { callAmount == 0 }

    var potTotal: Int {
        players.reduce(0) { $0 + $1.handContribution }
    }

    var minRaiseTarget: Int { currentBet + minRaise }

    var maxRaiseTarget: Int {
        guard let player = actingPlayer else { return 0 }
        return player.streetBet + player.stack
    }

    // MARK: - Game lifecycle

    func startGame(playerNames: [String]) {
        players = playerNames.map { PokerPlayer(name: $0, stack: startingStack) }
        dealerIndex = players.count - 1
        handNumber = 0
        winnerName = nil
        startHand()
    }

    func startHand() {
        guard players.filter({ $0.stack > 0 }).count >= 2 else {
            winnerName = players.max(by: { $0.stack < $1.stack })?.name
            phase = .gameOver
            return
        }

        handNumber += 1
        deck = Deck()
        communityCards = []
        pots = []
        potAwards = []
        showdownReveals = []
        wonByFold = false
        street = .preflop

        for i in players.indices {
            players[i].holeCards = []
            players[i].streetBet = 0
            players[i].handContribution = 0
            players[i].isAllIn = false
            players[i].isFolded = players[i].stack == 0
        }

        dealerIndex = nextActiveSeat(from: dealerIndex)

        let activeCount = players.filter { $0.stack > 0 }.count
        if activeCount == 2 {
            // Heads-up exception: the dealer also posts the small blind and acts first preflop.
            smallBlindIndex = dealerIndex
            bigBlindIndex = nextActiveSeat(from: dealerIndex)
        } else {
            smallBlindIndex = nextActiveSeat(from: dealerIndex)
            bigBlindIndex = nextActiveSeat(from: smallBlindIndex)
        }

        postBlind(at: smallBlindIndex, amount: smallBlind)
        postBlind(at: bigBlindIndex, amount: bigBlind)
        currentBet = bigBlind
        minRaise = bigBlind

        for i in players.indices where !players[i].isFolded {
            players[i].holeCards = [deck.deal(), deck.deal()]
        }

        startBettingRound()
    }

    func revealCurrentHand() {
        guard phase == .passToPlayer else { return }
        phase = .playerTurn
    }

    func perform(_ action: PokerAction) {
        guard phase == .playerTurn, players.indices.contains(actingIndex) else { return }
        var player = players[actingIndex]
        let toCall = currentBet - player.streetBet

        switch action {
        case .fold:
            player.isFolded = true
            playersToAct.remove(player.id)

        case .check:
            guard toCall == 0 else { return }
            playersToAct.remove(player.id)

        case .call:
            let amount = min(toCall, player.stack)
            apply(bet: amount, to: &player)
            playersToAct.remove(player.id)

        case .raise(let targetTotal):
            let clampedTarget = min(max(targetTotal, minRaiseTarget), player.streetBet + player.stack)
            let added = clampedTarget - player.streetBet
            apply(bet: added, to: &player)
            reopenBetting(raisedTo: clampedTarget, raiserID: player.id)

        case .allIn:
            let targetTotal = player.streetBet + player.stack
            let added = player.stack
            apply(bet: added, to: &player)
            if targetTotal > currentBet {
                reopenBetting(raisedTo: targetTotal, raiserID: player.id)
            } else {
                playersToAct.remove(player.id)
            }
        }

        players[actingIndex] = player
        advanceAfterAction()
    }

    func proceedAfterShowdown() {
        let remaining = players.filter { $0.stack > 0 }
        if remaining.count <= 1 {
            winnerName = remaining.first?.name
            phase = .gameOver
        } else {
            startHand()
        }
    }

    func endGameManually() {
        winnerName = players.max(by: { $0.stack < $1.stack })?.name
        phase = .gameOver
    }

    func resetGame() {
        players = []
        phase = .setup
        handNumber = 0
        dealerIndex = 0
        communityCards = []
        pots = []
        potAwards = []
        showdownReveals = []
        winnerName = nil
    }

    // MARK: - Betting round

    private var playersToAct: Set<UUID> = []

    private func apply(bet amount: Int, to player: inout PokerPlayer) {
        player.stack -= amount
        player.streetBet += amount
        player.handContribution += amount
        if player.stack == 0 { player.isAllIn = true }
    }

    private func reopenBetting(raisedTo targetTotal: Int, raiserID: UUID) {
        minRaise = max(minRaise, targetTotal - currentBet)
        currentBet = targetTotal
        playersToAct = Set(players.filter { $0.id != raiserID && $0.canAct }.map { $0.id })
    }

    private func postBlind(at index: Int, amount: Int) {
        var player = players[index]
        apply(bet: min(amount, player.stack), to: &player)
        players[index] = player
    }

    private func startBettingRound() {
        playersToAct = Set(players.filter { $0.canAct }.map { $0.id })

        guard players.filter({ $0.canAct }).count >= 2,
              let idx = nextActorIndex(from: firstToActSeat()) else {
            playersToAct = []
            advanceStreetOrShowdown()
            return
        }
        actingIndex = idx
        phase = .passToPlayer
    }

    private func firstToActSeat() -> Int {
        street == .preflop ? bigBlindIndex : dealerIndex
    }

    private func advanceAfterAction() {
        let stillIn = players.filter { !$0.isFolded }
        if stillIn.count <= 1 {
            resolveHandByFold(winner: stillIn.first)
            return
        }

        if playersToAct.isEmpty {
            advanceStreetOrShowdown()
        } else if let next = nextActorIndex(from: actingIndex) {
            actingIndex = next
            phase = .passToPlayer
        } else {
            advanceStreetOrShowdown()
        }
    }

    private func advanceStreetOrShowdown() {
        for i in players.indices { players[i].streetBet = 0 }
        currentBet = 0
        minRaise = bigBlind

        guard let next = street.next else {
            runShowdown()
            return
        }
        street = next
        dealCommunity(for: street)

        let stillIn = players.filter { !$0.isFolded }
        if stillIn.count <= 1 {
            resolveHandByFold(winner: stillIn.first)
            return
        }
        startBettingRound()
    }

    private func dealCommunity(for street: Street) {
        switch street {
        case .preflop: break
        case .flop: communityCards.append(contentsOf: [deck.deal(), deck.deal(), deck.deal()])
        case .turn, .river: communityCards.append(deck.deal())
        }
    }

    // MARK: - Resolution

    private func resolveHandByFold(winner: PokerPlayer?) {
        guard let winner, let idx = players.firstIndex(where: { $0.id == winner.id }) else { return }
        let total = potTotal
        players[idx].stack += total
        potAwards = [PotAward(amount: total, winnerNames: [winner.name], handLabel: nil)]
        wonByFold = true
        phase = .showdown
    }

    /// Splits the total chips in the middle into layered side pots based on each
    /// player's total contribution this hand, then awards each layer to the best
    /// hand among the players still eligible for that layer.
    private func runShowdown() {
        let contenders = players.filter { !$0.isFolded }
        let levels = Array(Set(players.filter { $0.handContribution > 0 }.map { $0.handContribution })).sorted()

        var layeredPots: [Pot] = []
        var previousLevel = 0
        for level in levels {
            let layerSize = level - previousLevel
            let contributors = players.filter { $0.handContribution >= level }
            let eligible = Set(contributors.filter { !$0.isFolded }.map { $0.id })
            let amount = layerSize * contributors.count
            if amount > 0 && !eligible.isEmpty {
                layeredPots.append(Pot(amount: amount, eligiblePlayerIDs: eligible))
            }
            previousLevel = level
        }
        pots = layeredPots

        var handValues: [UUID: HandValue] = [:]
        for player in contenders {
            handValues[player.id] = PokerHandEvaluator.bestHand(from: player.holeCards + communityCards)
        }

        var awards: [PotAward] = []
        for pot in layeredPots {
            let eligibleContenders = contenders.filter { pot.eligiblePlayerIDs.contains($0.id) }
            guard let best = eligibleContenders.compactMap({ handValues[$0.id] }).max() else { continue }
            let winners = eligibleContenders.filter { handValues[$0.id] == best }
            let share = pot.amount / winners.count
            var remainder = pot.amount % winners.count
            for winner in winners {
                guard let idx = players.firstIndex(where: { $0.id == winner.id }) else { continue }
                var payout = share
                if remainder > 0 { payout += 1; remainder -= 1 }
                players[idx].stack += payout
            }
            awards.append(PotAward(amount: pot.amount, winnerNames: winners.map { $0.name }, handLabel: best.category.label))
        }
        potAwards = awards
        wonByFold = false

        showdownReveals = players.map { player in
            ShowdownReveal(
                id: player.id,
                name: player.name,
                cards: player.isFolded ? [] : player.holeCards,
                handLabel: player.isFolded ? nil : handValues[player.id]?.category.label,
                folded: player.isFolded
            )
        }
        phase = .showdown
    }

    // MARK: - Seat helpers

    private func nextActiveSeat(from index: Int) -> Int {
        var i = index
        for _ in 0..<players.count {
            i = (i + 1) % players.count
            if players[i].stack > 0 { return i }
        }
        return index
    }

    private func nextActorIndex(from index: Int) -> Int? {
        guard players.contains(where: { $0.canAct }) else { return nil }
        var i = index
        for _ in 0..<players.count {
            i = (i + 1) % players.count
            if players[i].canAct { return i }
        }
        return nil
    }
}
