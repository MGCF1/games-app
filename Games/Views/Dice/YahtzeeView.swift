import SwiftUI

struct YahtzeeView: View {
    @StateObject private var viewModel = YahtzeeViewModel()
    @State private var showScorecard = false
    /// How tall a strip along the bottom of the screen counts as "the shelf" for drop purposes —
    /// generous on purpose (well beyond the shelf's own visible ~90pt height) so the drop target
    /// is a fat, forgiving zone rather than something that needs pixel-precise aim, and computed
    /// directly from the known screen size rather than measured off the shelf view itself. A
    /// `GeometryReader`-in-`.background` + `PreferenceKey` round-trip was the first approach here
    /// and never actually delivered a non-zero frame in practice — not worth chasing further when
    /// a plain computed rect does the same job with no round-trip to get wrong.
    private static let shelfZoneHeight: CGFloat = 160
    /// Live drag state reported every physics step while a die is being carried — see
    /// `DiceSceneView.onDieDragUpdate`/`DieDragUpdate`. The 3D die itself eases smoothly toward the
    /// finger and crossfades out on its own (see `DiceSceneView.Coordinator.updateDraggedDie`);
    /// this drives a matching 2D stand-in, faded/sized in lockstep with that same progress rather
    /// than snapping in once some threshold is crossed, so the handoff between the two reads as
    /// one continuous motion instead of a swap.
    @State private var dragUpdate: DieDragUpdate?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                DiceSceneView(
                    containerSize: geometry.size,
                    diceCount: YahtzeeViewModel.diceCount,
                    results: [1,2,3,4,5],
                    rollTrigger: viewModel.rollTrigger,
                    onSettled: { _ in viewModel.diceSettled() },
                    onRollStarted: { viewModel.startRolling() },
                    onDieTapped: { index, value in
                        viewModel.shelveDie(with: value)
                        return true
                    },
                    canRoll: { viewModel.canRoll }
                )
                .frame(width: geometry.size.width, height: geometry.size.height)

                YahtzeeShelfView(viewModel: viewModel)
                    .padding(20)

                // The 3D die itself renders fine everywhere else, but this SwiftUI shelf layer
                // paints *after* (on top of) the SCNView no matter what — a `UIViewRepresentable`'s
                // own 3D content can never occlude a sibling SwiftUI view stacked above it. So this
                // stand-in exists purely to cover the 3D die's own crossfade-out (see
                // `updateDraggedDie`) as it's carried toward the shelf: same face, same live screen
                // position/size, opacity driven by the identical fade progress, so the two blend
                // into what reads as one continuous die rather than a pop between two different
                // representations.
//                if let dragUpdate {
//                    Image(uiImage: DiceFaceTexture.image(value: viewModel.dice[dragUpdate.index], faceColor: .white, pipColor: .black))
//                        .resizable()
//                        .aspectRatio(contentMode: .fit)
//                        .frame(width: dragUpdate.screenSize, height: dragUpdate.screenSize)
//                        .clipShape(RoundedRectangle(cornerRadius: dragUpdate.screenSize * 0.18))
//                        .shadow(radius: 6)
//                        .position(dragUpdate.screenPoint)
//                        .opacity(dragUpdate.fadeProgress)
//                        .allowsHitTesting(false)
//                }
            }
        }
        .ignoresSafeArea()
        .navigationTitle("Yahtzee")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing){
                Button {
                    showScorecard = true
                } label: {
                    VStack(spacing: 0) {
                        Text("Scorecard").font(.caption2)
                        Text("\(viewModel.grandTotal) pts").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                }
            }
        }
        .sheet(isPresented: $showScorecard) {
            YahtzeeScorecardView(viewModel: viewModel) { category in
                viewModel.score(category: category)
                showScorecard = false
            }
        }
        .onChange(of: viewModel.heldValues.count == 5){
            showScorecard = true
        }
//        .onChange(of: viewModel.rollsRemaining) { _, remaining in
//            if remaining == 0 { showScorecard = true }
//        }
        .onChange(of: viewModel.isGameOver) { _, gameOver in
            if gameOver { showScorecard = true }
        }
    }

    private var rollButtonTitle: String {
        if viewModel.isGameOver { return "Game Over" }
        if !viewModel.hasRolledThisTurn { return "Roll" }
        return "Reroll (\(viewModel.rollsRemaining) left)"
    }
}

/// Fixed row of `YahtzeeViewModel.diceCount` slots pinned to the bottom of the screen — an empty
/// slot is just a placeholder; a filled one shows that die's face and can be tapped to return it
/// to the table. Slot *index* corresponds directly to the die's own index in
/// `viewModel.dice`/`heldIndices`, not to however many are currently held, so a die always comes
/// back to the same slot it left from.
private struct YahtzeeShelfView: View {
    @ObservedObject var viewModel: YahtzeeViewModel

    var body: some View {
        ZStack {
            if #available(iOS 26, *) {
                HStack(spacing: 10) {
                    ForEach(0..<YahtzeeViewModel.diceCount, id: \.self) { index in
                        if index < viewModel.heldValues.count {
                            slot(with: viewModel.heldValues[index])
                        } else {
                            slot(with: nil)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(15)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .containerRelative)
//                .background {
//                    if #available(iOS 26, *){
//                        ConcentricRectangle(corners: .concentric, isUniform: true)
//                            .foregroundStyle(.ultraThinMaterial)
//                            .shadow(radius: 10)
//                    } else {
//                        RoundedRectangle(cornerRadius: 20)
//                    }
//                }
            } else {
                HStack(spacing: 10) {
                    ForEach(0..<YahtzeeViewModel.diceCount, id: \.self) { index in
                        if index < viewModel.heldValues.count {
                            slot(with: viewModel.heldValues[index])
                        } else {
                            slot(with: nil)
                        }
                    }
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 20)
                }
            }

        }
    }

    @ViewBuilder
    private func slot(with value: Int? = nil) -> some View {
//        Button {
//            viewModel.returnDieToTable(at: index)
//        } label: {
            ZStack {
                
                RoundedRectangle(cornerRadius: 8)
                    .blur(radius: 5)
                    .opacity(0.2)
                
                if let value {
                    // The same face texture the 3D die itself is rendered with (white body, black
                    // pips) — this reads as "the actual die sitting in the shelf" rather than a
                    // generic icon standing in for it.
                    Image(
                        uiImage: DiceFaceTexture.image(
                            value: value,
                            faceColor: .white,
                            pipColor: .black
                        )
                    )
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8))
//        }
//        .disabled(!isHeld)
    }
}

private struct YahtzeeScorecardView: View {
    @ObservedObject var viewModel: YahtzeeViewModel
    let onCategoryTapped: (YahtzeeCategory) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Upper Section") {
                    ForEach(YahtzeeCategory.allCases.filter(\.isUpperSection)) { row(for: $0) }
                    HStack {
                        Text("Bonus (63+ → +35)")
                        Spacer()
                        Text("\(viewModel.upperBonus)")
                    }
                    .foregroundStyle(.secondary)
                }

                Section("Lower Section") {
                    ForEach(YahtzeeCategory.allCases.filter { !$0.isUpperSection }) { row(for: $0) }
                    if viewModel.yahtzeeBonusCount > 0 {
                        HStack {
                            Text("Yahtzee Bonus ×\(viewModel.yahtzeeBonusCount)")
                            Spacer()
                            Text("+\(viewModel.yahtzeeBonusCount * 100)")
                        }
                        .foregroundStyle(.secondary)
                    }
                }

                Section {
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text("\(viewModel.grandTotal)").font(.headline)
                    }
                }

                if viewModel.isGameOver {
                    Section {
                        Button("New Game") {
                            viewModel.resetGame()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(viewModel.isGameOver ? "Game Over" : "Scorecard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for category: YahtzeeCategory) -> some View {
        let filledScore = viewModel.scores[category]
        Button {
            onCategoryTapped(category)
        } label: {
            HStack {
                Text(category.displayName)
                Spacer()
                if let filledScore {
                    Text("\(filledScore)")
                } else if viewModel.hasRolledThisTurn {
                    Text("\(category.score(for: viewModel.heldValues))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
        }
        .disabled(filledScore != nil || !viewModel.hasRolledThisTurn)
        .foregroundStyle(.primary)
    }
}
