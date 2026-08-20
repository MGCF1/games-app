import SwiftUI

/// Open-ended "jumping pegs" sandbox: tap a peg to select it, then tap a highlighted cell to
/// hop it over any other peg on the board — any distance, any direction — landing on the
/// cell reflected through the jumped peg. Pan by dragging the board directly; zoom with the
/// +/- buttons; Reset puts the three starting pegs back. There's no win/lose state and
/// nothing else to track.
struct PegHopView: View {
    @StateObject private var viewModel = PegHopViewModel()
    @Environment(\.colorScheme) private var colorScheme

    @State private var zoomLevel: CGFloat = 1

    private let baseCellSize: CGFloat = 64
    private let minZoom: CGFloat = 0.5
    private let maxZoom: CGFloat = 2
    private let zoomStep: CGFloat = 0.25

    private var cellSize: CGFloat { baseCellSize * zoomLevel }
    private var gridSpan: Int { viewModel.gridRadius * 2 + 1 }
    private var boardSize: CGFloat { CGFloat(gridSpan) * cellSize }

    private func stepZoom(by delta: CGFloat) {
        withAnimation {
            zoomLevel = min(maxZoom, max(minZoom, zoomLevel + delta))
        }
    }

    var body: some View {
        ZStack {
            PegHopTheme.background(colorScheme).ignoresSafeArea()
            VStack(spacing: 12) {
                header
                boardScrollView
                zoomControls
                resetButton
            }
        }
        .navigationTitle("Peg Hop")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Chrome

    private var header: some View {
        Group {
            if viewModel.isStuck {
                Text("No legal hops left — reset to try again.")
                    .font(.caption.bold())
                    .foregroundStyle(PegHopTheme.foreground(colorScheme))
            } else {
                Text("Tap a peg, then a highlighted cell, to hop it over another peg.")
                    .font(.caption)
                    .foregroundStyle(PegHopTheme.foregroundSecondary(colorScheme))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var zoomControls: some View {
        HStack(spacing: 32) {
            Button {
                stepZoom(by: -zoomStep)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 30))
            }
            .disabled(zoomLevel <= minZoom)
            .opacity(zoomLevel <= minZoom ? 0.35 : 1)

            Text("Zoom \(Int((zoomLevel * 100).rounded()))%")
                .font(.caption)
                .foregroundStyle(PegHopTheme.foregroundSecondary(colorScheme))

            Button {
                stepZoom(by: zoomStep)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 30))
            }
            .disabled(zoomLevel >= maxZoom)
            .opacity(zoomLevel >= maxZoom ? 0.35 : 1)
        }
        .foregroundStyle(PegHopTheme.foreground(colorScheme))
    }

    private var resetButton: some View {
        Button {
            viewModel.reset()
        } label: {
            Text("Reset")
                .font(.headline)
                .foregroundStyle(PegHopTheme.foreground(colorScheme))
                .frame(maxWidth: .infinity)
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(PegHopTheme.foreground(colorScheme), lineWidth: 1.5)
                )
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Board

    private var boardScrollView: some View {
        ScrollView([.horizontal, .vertical]) {
            boardGrid
                .padding(cellSize)
        }
        .frame(maxHeight: .infinity)
        .defaultScrollAnchor(.center)
    }

    private var boardGrid: some View {
        ZStack {
            gridDots
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            viewModel.tap(gridPosition(at: value.location))
                        }
                )

            ForEach(Array(viewModel.validDestinations), id: \.self) { destination in
                Circle()
                    .fill(PegHopTheme.destinationHighlight)
                    .frame(width: cellSize * 0.7, height: cellSize * 0.7)
                    .position(center(for: destination))
                    .onTapGesture { viewModel.tap(destination) }
            }

            ForEach(Array(viewModel.pegs), id: \.self) { peg in
                PegDot(color: PegHopTheme.foreground(colorScheme), isSelected: viewModel.selectedPeg == peg)
                    .frame(width: cellSize * 0.75, height: cellSize * 0.75)
                    .position(center(for: peg))
                    .onTapGesture { viewModel.tap(peg) }
            }
        }
        .frame(width: boardSize, height: boardSize)
    }

    private var gridDots: some View {
        Canvas { context, _ in
            for x in -viewModel.gridRadius...viewModel.gridRadius {
                for y in -viewModel.gridRadius...viewModel.gridRadius {
                    let point = center(for: GridPosition(x: x, y: y))
                    let rect = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
                    context.stroke(Circle().path(in: rect), with: .color(PegHopTheme.gridLine(colorScheme)), lineWidth: 1.5)
                }
            }
        }
        .frame(width: boardSize, height: boardSize)
    }

    private func center(for position: GridPosition) -> CGPoint {
        CGPoint(
            x: CGFloat(position.x + viewModel.gridRadius) * cellSize + cellSize / 2,
            y: CGFloat(position.y + viewModel.gridRadius) * cellSize + cellSize / 2
        )
    }

    /// Inverse of `center(for:)` — recovers the grid cell under a tap location within the
    /// board's own coordinate space.
    private func gridPosition(at point: CGPoint) -> GridPosition {
        let x = Int(floor(point.x / cellSize)) - viewModel.gridRadius
        let y = Int(floor(point.y / cellSize)) - viewModel.gridRadius
        return GridPosition(x: x, y: y)
    }
}

private struct PegDot: View {
    let color: Color
    let isSelected: Bool

    var body: some View {
        Circle()
            .fill(color)
            .overlay(Circle().stroke(PegHopTheme.destinationHighlight, lineWidth: isSelected ? 3 : 0))
            .shadow(color: color.opacity(0.85), radius: 5)
            .shadow(color: color.opacity(0.4), radius: 12)
    }
}
