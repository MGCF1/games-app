import SwiftUI

struct DiceView: View {
    @StateObject private var viewModel = DiceViewModel()

    var body: some View {
            
        GeometryReader { geometry in
            DiceSceneView(
                containerSize: geometry.size,
                diceCount: viewModel.diceCount,
                results: viewModel.results,
                rollTrigger: viewModel.rollTrigger,
                onSettled: { values in
                    viewModel.applySettledResults(values)
                },
                onRollStarted: {
                    viewModel.startRolling()
                }
            )
            .frame(
                width: geometry.size.width,
                height: geometry.size.height
            )
        }
        .ignoresSafeArea()
        .navigationTitle("Dice")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Number of Dice", selection: $viewModel.diceCount) {
                        ForEach(DiceViewModel.diceRange, id: \.self) { count in
                            Text("\(count) \(count == 1 ? "Die" : "Dice")").tag(count)
                        }
                    }
                } label: {
                    Image(systemName: "die.face.\(viewModel.diceCount).fill")
                        .foregroundStyle(.white)
                }
                .disabled(viewModel.isRolling)
            }

            ToolbarItemGroup(placement: .bottomBar) {
                Menu {
                    ForEach(Array(viewModel.results.enumerated()), id: \.offset) { index, value in
                        Text("Die \(index + 1): \(value)")
                    }
                } label: {
                    Text(statusText)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .disabled(viewModel.results.isEmpty)

                Spacer()

                Button("Roll") {
                    viewModel.roll()
                }
                .disabled(viewModel.isRolling)
            }
        }
    }

    private var statusText: String {
        if viewModel.results.isEmpty {
            return viewModel.isRolling ? "Rolling…" : "Tap Roll"
        }
        return "\(viewModel.total)"
    }
}
