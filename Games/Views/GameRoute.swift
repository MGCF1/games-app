import Foundation

enum GameRoute: Hashable {
    case wavelengthSetup(PlayMode)
    case sharePlayLobby
    case wavelengthGame
    case pokerSetup
    case pokerGame
    case acesUp
    case pegHop
    case dice
    case yahtzee
    case cilo
}
