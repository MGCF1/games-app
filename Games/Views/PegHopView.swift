import SwiftUI

/// Open-ended "jumping pegs" sandbox: tap a peg to select it, then tap a highlighted cell to
/// hop it over any other peg on the board — any distance, any direction — landing on the
/// cell reflected through the jumped peg. Tap any other empty cell to "record" it — a sheet
/// lets you pick a color for that point. The grid fills the whole screen; pan by dragging it
/// directly, and reach zoom, reset, and the coloring formula from the small toolbar buttons.
struct PegHopView: View {
    @StateObject private var viewModel = PegHopViewModel()
    @Environment(\.colorScheme) private var colorScheme

    @State private var zoomLevel: CGFloat = 1
    @State private var showsFormulaEditor = false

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
            boardScrollView
        }
        .navigationTitle("Peg Hop")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .sheet(item: markingTargetBinding) { position in
            PegMarkSheet(viewModel: viewModel, position: position)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button {
                showsFormulaEditor = true
            } label: {
                Image(systemName: "function")
            }
            .popover(isPresented: $showsFormulaEditor) {
                FormulaEditorContent(viewModel: viewModel)
            }

            Button {
                stepZoom(by: -zoomStep)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .disabled(zoomLevel <= minZoom)

            Button {
                stepZoom(by: zoomStep)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .disabled(zoomLevel >= maxZoom)

            Button {
                viewModel.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
        }
    }

    // MARK: - Marking sheet

    private var markingTargetBinding: Binding<GridPosition?> {
        Binding(
            get: { viewModel.markingTarget },
            set: { newValue in
                if newValue == nil { viewModel.dismissMarking() }
            }
        )
    }

    // MARK: - Board

    private var boardScrollView: some View {
        ScrollView([.horizontal, .vertical]) {
            boardGrid
                .padding(cellSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            ForEach(Array(viewModel.markedCells.keys), id: \.self) { position in
                Circle()
                    .fill(viewModel.markColor(at: position) ?? .clear)
                    .frame(width: cellSize * 0.6, height: cellSize * 0.6)
                    .position(center(for: position))
                    .allowsHitTesting(false)
            }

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

    /// Draws the empty-cell dot markers plus a fill behind any cell currently matching the
    /// coloring formula — done together in one `Canvas` pass over all ~(2·gridRadius+1)²
    /// cells since that's much cheaper than a `ForEach` of that many real views.
    private var gridDots: some View {
        Canvas { context, _ in
            for x in -viewModel.gridRadius...viewModel.gridRadius {
                for y in -viewModel.gridRadius...viewModel.gridRadius {
                    let position = GridPosition(x: x, y: y)
                    let point = center(for: position)

                    if viewModel.formulaMatches(position) {
                        let fillRect = CGRect(
                            x: point.x - cellSize * 0.3, y: point.y - cellSize * 0.3,
                            width: cellSize * 0.6, height: cellSize * 0.6
                        )
                        context.fill(Circle().path(in: fillRect), with: .color(PegHopTheme.formulaHighlight))
                    }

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

/// "Record a point" sheet — opened at a medium detent when an empty grid cell is tapped, so a
/// color can be picked for that specific point. Its own small `@State` for the color means a
/// fresh instance (created per `position`) always starts from that cell's existing mark, if
/// any, without needing `onAppear`/`onChange` bookkeeping in the parent view.
private struct PegMarkSheet: View {
    @ObservedObject var viewModel: PegHopViewModel
    let position: GridPosition
    @State private var color: Color

    init(viewModel: PegHopViewModel, position: GridPosition) {
        self.viewModel = viewModel
        self.position = position
        _color = State(initialValue: viewModel.markColor(at: position) ?? .red)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ColorPicker("Point color", selection: $color, supportsOpacity: false)
                    .padding(.horizontal)

                HStack(spacing: 12) {
                    if viewModel.markColor(at: position) != nil {
                        Button(role: .destructive) {
                            viewModel.clearMark(position)
                            viewModel.dismissMarking()
                        } label: {
                            Text("Clear")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        viewModel.markCell(position, color: color)
                        viewModel.dismissMarking()
                    } label: {
                        Text("Save")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Point (\(position.x), \(position.y))")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

/// Toolbar-anchored popover for typing a coloring formula over `x`/`y` (see `PegHopFormula`)
/// and toggling it on or off.
private struct FormulaEditorContent: View {
    @ObservedObject var viewModel: PegHopViewModel

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isFormulaEnabled },
            set: { _ in viewModel.toggleFormulaEnabled() }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Color cells matching a formula")
                .font(.caption.bold())

            TextField("e.g. x % 2 == 0 and y % 2 == 0", text: $viewModel.formulaText)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .onSubmit { viewModel.applyFormula() }

            if let error = viewModel.formulaErrorMessage {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            Toggle("Enabled", isOn: enabledBinding)
                .disabled(!viewModel.hasCompiledFormula)

            Button {
                viewModel.applyFormula()
            } label: {
                Text("Apply")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(width: 280)
        .presentationCompactAdaptation(.popover)
    }
}
