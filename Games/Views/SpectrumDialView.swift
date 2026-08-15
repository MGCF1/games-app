import SwiftUI

/// Circular gauge modeled on the physical Wavelength dial: a 270° arc with the
/// two spectrum concepts printed at its ends and a needle pivoting from the
/// center that the player drags to set their guess. When `target` is non-nil,
/// the bullseye/inner/outer scoring bands are drawn as colored arc segments
/// centered on it.
struct SpectrumDialView: View {
    @Binding var markerPosition: Double
    var target: Double? = nil
    var card: SpectrumCard? = nil
    var isInteractive: Bool = true
    var onDragEnded: (() -> Void)? = nil

    /// Bearing in degrees, clockwise from straight up (12 o'clock).
    private let startBearing: Double = 225
    private let sweep: Double = 270
    private let trackWidth: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2 * 0.62
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

            ZStack {
                arcPath(center: center, radius: radius, fromBearing: startBearing, toBearing: startBearing + sweep)
                    .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: trackWidth, lineCap: .round))

                if let target {
                    zoneOverlay(center: center, radius: radius, target: target)
                }

                tickMarks(center: center, radius: radius)

                if let card {
                    endLabel(text: card.left, bearing: startBearing, color: Theme.accent, center: center, radius: radius)
                    endLabel(text: card.right, bearing: startBearing + sweep, color: Theme.accentSecondary, center: center, radius: radius)
                }

                needleView(center: center, radius: radius)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(dragGesture(center: center))
        }
    }

    // MARK: - Geometry

    private func bearing(for value: Double) -> Double {
        startBearing + (value / 100) * sweep
    }

    private func valueFor(bearing: Double) -> Double {
        var relative = bearing - startBearing
        if relative < 0 { relative += 360 }
        if relative > sweep {
            let distanceToStart = 360 - relative
            let distanceToEnd = relative - sweep
            relative = distanceToStart < distanceToEnd ? 0 : sweep
        }
        return (relative / sweep) * 100
    }

    private func point(center: CGPoint, radius: CGFloat, bearingDegrees: Double) -> CGPoint {
        let radians = bearingDegrees * .pi / 180
        return CGPoint(x: center.x + radius * sin(radians), y: center.y - radius * cos(radians))
    }

    private func arcPath(center: CGPoint, radius: CGFloat, fromBearing: Double, toBearing: Double) -> Path {
        var path = Path()
        let steps = max(Int(abs(toBearing - fromBearing) / 2), 2)
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let bearing = fromBearing + (toBearing - fromBearing) * t
            let pt = point(center: center, radius: radius, bearingDegrees: bearing)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }

    // MARK: - Zones

    private func zoneOverlay(center: CGPoint, radius: CGFloat, target: Double) -> some View {
        let targetBearing = bearing(for: target)
        let degreesPerUnit = sweep / 100
        return ZStack {
            zoneArc(center: center, radius: radius, centerBearing: targetBearing, halfWidthDeg: ScoringZone.outerHalfWidth * degreesPerUnit, color: Theme.outerZone)
            zoneArc(center: center, radius: radius, centerBearing: targetBearing, halfWidthDeg: ScoringZone.innerHalfWidth * degreesPerUnit, color: Theme.innerZone)
            zoneArc(center: center, radius: radius, centerBearing: targetBearing, halfWidthDeg: ScoringZone.bullseyeHalfWidth * degreesPerUnit, color: Theme.bullseyeZone)
        }
    }

    private func zoneArc(center: CGPoint, radius: CGFloat, centerBearing: Double, halfWidthDeg: Double, color: Color) -> some View {
        let from = max(centerBearing - halfWidthDeg, startBearing)
        let to = min(centerBearing + halfWidthDeg, startBearing + sweep)
        return arcPath(center: center, radius: radius, fromBearing: from, toBearing: to)
            .stroke(color, style: StrokeStyle(lineWidth: trackWidth, lineCap: .round))
    }

    // MARK: - Decoration

    private func tickMarks(center: CGPoint, radius: CGFloat) -> some View {
        ZStack {
            ForEach(0...10, id: \.self) { i in
                let bearing = startBearing + sweep * Double(i) / 10
                let inner = point(center: center, radius: radius - trackWidth / 2 - 6, bearingDegrees: bearing)
                let outer = point(center: center, radius: radius - trackWidth / 2 + 2, bearingDegrees: bearing)
                Path { p in
                    p.move(to: inner)
                    p.addLine(to: outer)
                }
                .stroke(Color.white.opacity(0.25), lineWidth: 2)
            }
        }
    }

    private func endLabel(text: String, bearing: Double, color: Color, center: CGPoint, radius: CGFloat) -> some View {
        let pos = point(center: center, radius: radius + 40, bearingDegrees: bearing)
        return Text(text.uppercased())
            .font(.subheadline.bold())
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(width: 110)
            .position(pos)
    }

    // MARK: - Needle

    private func needleView(center: CGPoint, radius: CGFloat) -> some View {
        let tip = point(center: center, radius: radius, bearingDegrees: bearing(for: markerPosition))
        return ZStack {
            Path { p in
                p.move(to: center)
                p.addLine(to: tip)
            }
            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)

            Circle()
                .fill(Color.white.opacity(0.95))
                .frame(width: 20, height: 20)
                .overlay(Circle().stroke(Theme.accent, lineWidth: 3))
                .position(center)

            Circle()
                .fill(Theme.accent)
                .frame(width: 28, height: 28)
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                .position(tip)
        }
    }

    // MARK: - Gesture

    private func dragGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isInteractive else { return }
                let dx = value.location.x - center.x
                let dy = value.location.y - center.y
                guard dx != 0 || dy != 0 else { return }
                var bearing = atan2(dx, -dy) * 180 / .pi
                if bearing < 0 { bearing += 360 }
                markerPosition = valueFor(bearing: bearing)
            }
            .onEnded { _ in
                guard isInteractive else { return }
                onDragEnded?()
            }
    }
}
