import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GameViewModel()
    @StateObject private var coordinator = SharePlayCoordinator()
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ModeSelectionView(viewModel: viewModel)
                .navigationDestination(for: GameRoute.self) { route in
                    switch route {
                    case .teamSetup(let mode):
                        TeamSetupView(viewModel: viewModel, coordinator: coordinator, mode: mode, path: $path)
                    case .sharePlayLobby:
                        SharePlayLobbyView(viewModel: viewModel, coordinator: coordinator, path: $path)
                    case .game:
                        GameView(viewModel: viewModel, coordinator: coordinator, path: $path)
                    }
                }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        // SharePlay disabled for now: not observing sessions until the Group
        // Activities capability is registered for this App ID (see ModeSelectionView).
    }
}
