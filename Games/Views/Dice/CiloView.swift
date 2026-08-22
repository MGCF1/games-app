import SwiftUI

struct CiloView: View {
    @StateObject private var viewModel = CiloViewModel()

    var body: some View {
        GeometryReader { geometry in
            DiceSceneView(
                containerSize: geometry.size,
                diceCount: CiloViewModel.diceCount,
                results: viewModel.dice,
                rollTrigger: viewModel.rollTrigger,
                onSettled: { values in viewModel.applySettledResults(values) },
                onRollStarted: { viewModel.startRolling() }
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .navigationTitle("Cilo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
        .overlay(alignment: .top) {
            VStack(spacing: 4) {
                Text(viewModel.resultText)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Wins \(viewModel.wins) · Losses \(viewModel.losses) · Points \(viewModel.pointRounds)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.top, 60)
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button(viewModel.isRolling ? "Rolling…" : "Roll") {
                    viewModel.roll()
                }
                .disabled(!viewModel.canRoll)
            }
        }
    }
}
