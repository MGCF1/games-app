import Foundation

enum GameRoute: Hashable {
    case teamSetup(PlayMode)
    case sharePlayLobby
    case game
}
