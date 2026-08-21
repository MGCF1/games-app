import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GameViewModel()
    @StateObject private var coordinator = SharePlayCoordinator()
    @StateObject private var pokerViewModel = PokerViewModel()
    @StateObject private var acesUpViewModel = AcesUpViewModel()
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ModeSelectionView(viewModel: viewModel)
                .navigationDestination(for: GameRoute.self) { route in
                    switch route {
                    case .wavelengthSetup(let mode):
                        TeamSetupView(viewModel: viewModel, coordinator: coordinator, mode: mode, path: $path)
                    case .sharePlayLobby:
                        SharePlayLobbyView(viewModel: viewModel, coordinator: coordinator, path: $path)
                    case .wavelengthGame:
                        GameView(viewModel: viewModel, coordinator: coordinator, path: $path)
                    case .pokerSetup:
                        PokerPlayerSetupView(viewModel: pokerViewModel, path: $path)
                    case .pokerGame:
                        PokerGameView(viewModel: pokerViewModel, path: $path)
                    case .acesUp:
                        AcesUpGameView(viewModel: acesUpViewModel, path: $path)
                    case .pegHop:
                        PegHopView()
                    case .dice:
                        DiceView()
                    case .yahtzee:
                        YahtzeeView()
                    case .cilo:
                        CiloView()
                    }
                }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        // SharePlay disabled for now: not observing sessions until the Group
        // Activities capability is registered for this App ID (see ModeSelectionView).
    }
}
