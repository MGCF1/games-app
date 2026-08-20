import SwiftUI

/// The current actor's private screen: their hole cards plus betting controls.
/// Only shown after they've tapped through the `PassDeviceView` cover for their turn.
struct PokerActionView: View {
    @ObservedObject var viewModel: PokerViewModel
    @State private var raiseTarget: Double = 0
    @State private var isRaising = false

    private var player: PokerPlayer? { viewModel.actingPlayer }

    var body: some View {
        VStack(spacing: 20) {
            PokerTableView(viewModel: viewModel)

            if let player {
                VStack(spacing: 10) {
                    Text("\(player.name)'s Turn")
                        .font(.headline)
                        .foregroundStyle(.white)
                    HStack(spacing: 12) {
                        ForEach(player.holeCards) { card in
                            CardView(card: card, width: 56)
                        }
                    }
                }
            }

            if isRaising {
                raiseControls
            } else {
                actionButtons
            }
        }
        .onAppear { raiseTarget = Double(viewModel.minRaiseTarget) }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ActionButton(title: "Fold", style: .secondary) { viewModel.perform(.fold) }

                if viewModel.canCheck {
                    ActionButton(title: "Check", style: .primary) { viewModel.perform(.check) }
                } else {
                    ActionButton(title: "Call \(viewModel.callAmount)", style: .primary) { viewModel.perform(.call) }
                }
            }

            HStack(spacing: 10) {
                if viewModel.maxRaiseTarget > viewModel.minRaiseTarget {
                    ActionButton(title: "Raise", style: .secondary) {
                        raiseTarget = Double(viewModel.minRaiseTarget)
                        isRaising = true
                    }
                }
                ActionButton(title: "All-In", style: .destructive) { viewModel.perform(.allIn) }
            }
        }
    }

    private var raiseControls: some View {
        VStack(spacing: 12) {
            Text("Raise to \(Int(raiseTarget))")
                .font(.headline)
                .foregroundStyle(.white)
            Slider(value: $raiseTarget, in: Double(viewModel.minRaiseTarget)...Double(viewModel.maxRaiseTarget), step: 1)
                .tint(Theme.accent)
            HStack(spacing: 10) {
                ActionButton(title: "Cancel", style: .secondary) { isRaising = false }
                ActionButton(title: "Confirm Raise", style: .primary) {
                    viewModel.perform(.raise(Int(raiseTarget)))
                    isRaising = false
                }
            }
        }
        .padding(.horizontal, 8)
    }
}

private struct ActionButton: View {
    enum Style { case primary, secondary, destructive }

    let title: String
    let style: Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(background, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var background: Color {
        switch style {
        case .primary: return Theme.accent
        case .secondary: return Theme.cardBackground
        case .destructive: return Theme.accentSecondary
        }
    }
}
