import SwiftUI
import SceneKit
import CoreMotion
import UIKit

/// A top-down felt dice table filling the whole view: the camera looks straight down at a flat
/// felt floor (world Y = up off the table), classic white/black dice rest and bounce inside an
/// invisible boundary sized to the view's own bounds, and tilting the phone slides them across
/// the felt rather than reorienting gravity in 3D — approximating a real dice tray you tilt in
/// your hands. `rollTrigger` (rather than diffing `results`) is the one unambiguous "throw the
/// dice now" signal; the actual outcome is decided by physics and reported back via `onSettled`.
struct DiceSceneView: UIViewRepresentable {
    let diceCount: Int
    let results: [Int]
    let rollTrigger: Int
    /// Indices into `results`/the dice array currently held — a held die is frozen in place
    /// (kinematic: unaffected by gravity, motion, or the next throw) and gets a colored ring
    /// underneath it. Empty by default, so the plain roll-N-dice game (no hold concept) is
    /// unaffected.
    var heldIndices: Set<Int> = []
    /// Ring color drawn beneath a held die — callers pass their own game's accent color.
    var heldColor: Color = .yellow
    let onSettled: ([Int]) -> Void
    /// Called when dice start moving significantly on their own — currently only from a phone
    /// fling, since a button-triggered throw already has the view model set its own rolling
    /// state before this view ever sees `rollTrigger` change.
    let onRollStarted: () -> Void
    /// When non-nil, tapping a die toggles hold — this is what turns the same tray into a
    /// Yahtzee-style hold-and-reroll mechanic. A tap directly on a die still takes priority (hold
    /// toggling), but the drag/shake/fling throw gesture is layered in alongside it rather than
    /// replaced by it: a touch that starts on empty felt, or that moves past a small threshold
    /// before releasing, is treated as the same free-roll gesture the plain dice game uses. Leave
    /// nil for a screen with no hold concept at all (tap does nothing special).
    var onDieTapped: ((Int) -> Void)? = nil
    /// Gate checked right before any roll the scene starts on its own (phone fling, hold-to-roll,
    /// on-screen flick) actually begins. Defaults to always allowing — matching games with no such
    /// restriction (the plain Dice game, Cee-Lo). Yahtzee passes its own turn-state check here so
    /// a flick can't sneak in a roll past the 3-rolls-per-turn rule the Reroll button already
    /// enforces (button presses go through the view model's own `roll()` guard instead, so they
    /// don't need this — it only covers throws the scene initiates by itself).
    var canRoll: () -> Bool = { true }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.scene = SCNScene()
        scnView.backgroundColor = .black
        scnView.allowsCameraControl = false
        scnView.antialiasingMode = .multisampling4X

        let coordinator = context.coordinator
        coordinator.onSettled = onSettled
        coordinator.onRollStarted = onRollStarted
        coordinator.onDieTapped = onDieTapped
        coordinator.canRoll = canRoll
        coordinator.holdIndicatorColor = UIColor(heldColor)
        scnView.delegate = coordinator
        coordinator.setUpEnvironment(in: scnView)
        coordinator.setUpTouchTracking(on: scnView, tapToHold: onDieTapped != nil)
        // Bounds aren't laid out yet at this point (setUpEnvironment seeds a rough fallback
        // container); this attempts an immediate correction in case they already are.
        coordinator.updateContainerIfNeeded(scnView: scnView)
        coordinator.rebuild(count: diceCount, values: results)
        coordinator.updateHeldIndices(heldIndices)
        coordinator.lastRollTrigger = rollTrigger
        return scnView
    }

    func updateUIView(_ scnView: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSettled = onSettled
        coordinator.onRollStarted = onRollStarted
        coordinator.onDieTapped = onDieTapped
        coordinator.canRoll = canRoll
        coordinator.holdIndicatorColor = UIColor(heldColor)
        coordinator.updateContainerIfNeeded(scnView: scnView)

        if coordinator.diceNodes.count != diceCount {
            coordinator.rebuild(count: diceCount, values: results)
            coordinator.updateHeldIndices(heldIndices)
            coordinator.lastRollTrigger = rollTrigger
            return
        }

        coordinator.updateHeldIndices(heldIndices)

        if coordinator.lastRollTrigger != rollTrigger {
            coordinator.lastRollTrigger = rollTrigger
            coordinator.throwDice()
        }
    }

    static func dismantleUIView(_ scnView: SCNView, coordinator: Coordinator) {
        coordinator.stopMotionUpdates()
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate, SCNPhysicsContactDelegate {
        private(set) var diceNodes: [SCNNode] = []
        var lastRollTrigger = -1
        var onSettled: (([Int]) -> Void)?
        var onRollStarted: (() -> Void)?
        var onDieTapped: ((Int) -> Void)?
        var canRoll: () -> Bool = { true }
        var holdIndicatorColor: UIColor = .systemYellow
        private(set) var heldIndices: Set<Int> = []
        private var holdIndicatorNodes: [ObjectIdentifier: SCNNode] = [:]
        /// False in tap-to-hold mode (see `setUpTouchTracking`) — a phone fling auto-triggering
        /// a full reroll would bypass the hold state and the host view model's rolls-remaining
        /// bookkeeping, so that path is only live for the free-roll dice toy.
        private var allowFlingRoll = true

        /// Downward acceleration. Real-Earth `9.8` reads as noticeably *weak* at this scene's
        /// scale (a die is 0.85 world units on a side vs. a real die's ~1.6cm — world units are
        /// far bigger than real-world meters here), which was letting throws hang in the air
        /// and travel much farther than a real toss would before gravity pulled them back down.
        /// Raised well past literal-Earth to compensate for that scale mismatch, not because
        /// "stronger gravity" was itself the goal — this is what actually reins in how high and
        /// how far an impulse-driven throw travels.
        private let gravityMagnitude: Float = 20
        private weak var scene: SCNScene?
        private var tableNode: SCNNode?
        /// The felt is a large, fixed-size plane, not sized to the screen — there are no walls
        /// to fit to it anymore, so this doesn't need to change with view bounds. "As large as
        /// practically reasonable" rather than literally infinite (SceneKit has no true infinite
        /// plane primitive); dice have real friction/damping, so in practice nothing short of a
        /// sustained hard tilt would ever get a die anywhere near this edge.
        private let feltHalfSize: Float = 150
        /// How much half-width/half-depth is visible at the camera's *resting* height, measured
        /// once by ray-casting the screen edges through the camera (see `updateContainerIfNeeded`)
        /// — no longer used to size any physical geometry (the table has no walls to fit), only
        /// as the reference `updateCameraFollow` scales zoom-out from: visible extent scales
        /// linearly with camera height at a fixed field of view, so "the dice now need N times
        /// this much width" converts directly to "the camera needs N times its resting height."
        /// Measured on both screen axes independently (not just width) — the camera looks
        /// straight down, so screen-horizontal maps to world X and screen-vertical maps to world
        /// Z, and those two aren't necessarily equal once the view's aspect ratio isn't square.
        /// Framing every throw off `restVisibleHalfWidth` alone (the original approach) meant a
        /// spread that was wide along Z but narrow along X could still clip off the top/bottom of
        /// a portrait screen despite looking "small enough" by the single-axis math.
        private var restVisibleHalfWidth: Float = 3
        private var restVisibleHalfDepth: Float = 3
        /// Height of the camera above the table.
        private let cameraHeight: Float = 10
        /// The camera itself, kept directly (not looked up by name each frame) since
        /// `updateCameraFollow` needs to move it every physics step.
        private var cameraNode: SCNNode?
        /// Highest the follow camera is allowed to pull back to — dice have no walls to be caught
        /// by anymore, so nothing else bounds how far a hard throw's spread could zoom the camera
        /// out. Kept generous (well beyond anything a real throw should reach) purely as a sanity
        /// ceiling, not a value `updateCameraFollow`'s math is meant to actually hit.
        private let maxCameraHeight: Float = 120
        /// The camera's own velocity for the spring in `updateCameraFollow` — the camera isn't a
        /// physics body, so unlike every other spring in this file (which just calls
        /// `applyForce` and lets SceneKit integrate it), this one tracks and integrates velocity
        /// by hand.
        private var cameraVelocity = SCNVector3(0, 0, 0)
        /// Spring constant pulling the camera toward its target position/zoom. Paired with
        /// `cameraSpringDamping` at ~critical damping (`2*sqrt(strength)`) so it accelerates
        /// smoothly into the motion and settles without overshoot/oscillation — chosen over a
        /// flat "close some fraction of the distance every frame" lerp because a lerp's per-frame
        /// displacement is directly proportional to the *current* distance to target. When the
        /// target itself is moving fast (dice still tumbling right after a throw/flick), that
        /// makes a lerp jump a large distance every single frame — which is what made panning
        /// right after a flick's release read as snapping rather than easing.
        // Raised sharply (18 → 100, damping recalculated to match) — at 18 the camera's own
        // catch-up read as noticeably slower than the actual dice motion it's supposed to be
        // tracking. Damping kept at critical (2*sqrt(strength)) so the extra speed doesn't
        // introduce any overshoot/wobble.
        private static let cameraSpringStrength: Float = 100.0
        private static let cameraSpringDamping: Float = 20.0
        /// SceneKit's physics step runs at a fixed 60Hz by default, which this integration (and
        /// the rest of this file's frame-based tuning) assumes.
        private static let cameraStepDT: Float = 1.0 / 60.0
        private var lastBounds: CGRect = .zero

        private let motionManager = CMMotionManager()
        private var settleWorkItem: DispatchWorkItem?
        private var consecutiveSlowChecks = 0

        /// Per-die target position (world X/Z only) for the post-roll "gather" — pulling settled
        /// dice back into a tight cluster instead of leaving them wherever a hard flick scattered
        /// them. Populated by `beginGathering()`, drained as each die arrives; empty means no
        /// gathering is in progress.
        private var gatherTargets: [ObjectIdentifier: SCNVector3] = [:]
        /// When the current gather began, or nil when none is in progress — bounds how long the
        /// gather spring is allowed to keep nudging dice, in case a die gets stuck (wedged against
        /// another, near-zero residual distance never quite closing) rather than pulling forever.
        private var gatherStartTime: Date?
        private static let maxGatherDuration: TimeInterval = 3.0
        /// Faint glow plane on the felt underneath each currently-gathering die, keyed the same
        /// way as `holdIndicatorNodes` — one entry per die actively being pulled in, removed the
        /// moment that die arrives (or gathering is cancelled outright).
        private var glowNodes: [ObjectIdentifier: SCNNode] = [:]

        private let lightImpact = UIImpactFeedbackGenerator(style: .light)
        private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
        private var lastHapticTime = Date.distantPast
        /// Order-independent identity for a pair of contacting bodies — see `activeContacts`.
        private struct ContactPair: Hashable {
            let a: ObjectIdentifier
            let b: ObjectIdentifier
            init(_ x: ObjectIdentifier, _ y: ObjectIdentifier) {
                if x < y { a = x; b = y } else { a = y; b = x }
            }
        }
        /// Pairs of bodies currently in contact — populated in `didBegin`, drained in `didEnd`.
        /// Distinguishes an actual new hit from the physics engine re-firing `didBegin` while two
        /// bodies remain pressed together (see the haptic delegate below for why that matters).
        private var activeContacts: Set<ContactPair> = []
        /// Each die's speed as of the last physics step, keyed by node identity — used instead
        /// of `SCNPhysicsContact.collisionImpulse` to judge hit strength, since that value can
        /// read as near-zero on the very first contact frame (Bullet's constraint solver ramps
        /// the resolved impulse up over a couple of substeps rather than reporting it in full
        /// immediately), which made every hit fail the old threshold.
        private var recentSpeed: [ObjectIdentifier: Float] = [:]
        private var lastFlingTime = Date.distantPast
        /// Each dragged die's current shake-torque axis, keyed by physics body identity — see
        /// the shake torque in applyTouchAttraction for why this persists across frames instead
        /// of being redrawn from scratch each time.
        private var shakeAxes: [ObjectIdentifier: SCNVector3] = [:]
        /// World-space (X, 0, Z) point on the table the finger is currently over, or nil when
        /// nothing's touching the screen. Set from `handleTouch`, read every physics step to
        /// pull dice toward it.
        private var touchTarget: SCNVector3?
        /// When the current touch-and-hold began, or nil when nothing's touching the screen —
        /// used to trigger a roll after it's been held ~0.5s (see the hold-to-roll check in
        /// didSimulatePhysicsAtTime), independent of whether the finger has moved at all.
        private var touchHoldStartTime: Date?
        /// Guards the hold-to-roll trigger so it fires once per touch-down, not every frame once
        /// past the threshold.
        private var hasTriggeredHoldRoll = false
        /// World-space position/time of the most recent drag sample — used to estimate release
        /// velocity for the flick-to-roll gesture (see `handleTouch`), not persisted beyond the
        /// current touch.
        private var lastDragWorldPosition: SCNVector3?
        private var lastDragTime: Date?
        /// Exponentially-smoothed drag velocity (world units/sec, XZ only) — smoothed so the
        /// single sample right at release, which touch sampling can make noisy, doesn't solely
        /// decide how hard the flick reads as.
        private var dragVelocity = SCNVector3(0, 0, 0)
        /// The fastest smoothed velocity seen anywhere during the current drag, not just at the
        /// moment of release — real flicks commonly decelerate slightly in their last instant
        /// before the finger actually lifts, so using only the release-instant sample under-
        /// counted how hard the flick actually was. This is what `handleTouch`'s release case
        /// hands to the throw instead.
        private var peakDragSpeed: Float = 0
        private var peakDragVelocity = SCNVector3(0, 0, 0)
        /// Whether this screen wants tap-to-hold layered onto the free-roll gesture — see
        /// `setUpTouchTracking`.
        private var tapToHold = false
        /// Index of the die a touch landed on, while it's still ambiguous whether this will turn
        /// out to be a tap (toggle hold) or a real drag/flick — nil once that's resolved either
        /// way (see `handleTouch`). Only ever set in `tapToHold` mode.
        private var touchedDieIndex: Int?
        /// Screen point the current touch began at, used only to measure movement against
        /// `tapMovementThreshold` while `touchedDieIndex` is still ambiguous.
        private var touchStartScreenPoint: CGPoint?
        /// How far (in points) a touch that started on a die can move before it stops being a
        /// candidate tap and becomes a real drag instead.
        private static let tapMovementThreshold: CGFloat = 8.0

        deinit {
            motionManager.stopDeviceMotionUpdates()
        }

        // MARK: - Environment

        func setUpEnvironment(in scnView: SCNView) {
            guard let scene = scnView.scene else { return }
            self.scene = scene
            scene.physicsWorld.gravity = SCNVector3(0, -gravityMagnitude, 0)
            scene.physicsWorld.contactDelegate = self

            if let existingCamera = scene.rootNode.childNode(withName: "camera", recursively: false) {
                scnView.pointOfView = existingCamera
                self.cameraNode = existingCamera
                return
            }

            let camera = SCNCamera()
            camera.fieldOfView = 60
            let cameraNode = SCNNode()
            cameraNode.name = "camera"
            cameraNode.camera = camera
            cameraNode.position = SCNVector3(0, cameraHeight, 0)
            cameraNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0) // look straight down at the table
            scene.rootNode.addChildNode(cameraNode)
            // unprojectPoint (used below to size the tray) reads this explicitly rather than
            // falling back to scene traversal, so set it directly instead of leaving it nil.
            scnView.pointOfView = cameraNode
            self.cameraNode = cameraNode

            // Four sources instead of one: a key light casting a real (soft) shadow to ground
            // the dice on the felt, a cool fill from the opposite side so the shadow side of
            // each die doesn't go flat/black, a warm low rim light to catch the tall edges and
            // separate the dice from the background, and ambient turned down since the other
            // three now do the work of filling in shadow detail that flat ambient used to fake.
            let keyLight = SCNLight()
            keyLight.type = .omni
            keyLight.intensity = 1100
            keyLight.castsShadow = true
            keyLight.shadowRadius = 8
            keyLight.shadowColor = UIColor.black.withAlphaComponent(0.45)
            keyLight.shadowSampleCount = 16
            let keyLightNode = SCNNode()
            keyLightNode.light = keyLight
            keyLightNode.position = SCNVector3(3, 9, 4)
            scene.rootNode.addChildNode(keyLightNode)

            let fillLight = SCNLight()
            fillLight.type = .omni
            fillLight.intensity = 350
            fillLight.color = UIColor(red: 0.82, green: 0.88, blue: 1.0, alpha: 1)
            let fillLightNode = SCNNode()
            fillLightNode.light = fillLight
            fillLightNode.position = SCNVector3(-4, 6, -3)
            scene.rootNode.addChildNode(fillLightNode)

            let rimLight = SCNLight()
            rimLight.type = .omni
            rimLight.intensity = 250
            rimLight.color = UIColor(red: 1.0, green: 0.94, blue: 0.82, alpha: 1)
            let rimLightNode = SCNNode()
            rimLightNode.light = rimLight
            rimLightNode.position = SCNVector3(-2, 3, 5)
            scene.rootNode.addChildNode(rimLightNode)

            let ambientLight = SCNLight()
            ambientLight.type = .ambient
            ambientLight.intensity = 280
            let ambientLightNode = SCNNode()
            ambientLightNode.light = ambientLight
            scene.rootNode.addChildNode(ambientLightNode)

            buildTable()
            startMotionUpdates()
        }

        /// Refreshes `restVisibleHalfWidth` — the zoom-follow calibration reference — when the
        /// view's actual on-screen bounds change. The table itself no longer depends on this (a
        /// large fixed-size plane, not fit to the screen), so this only needs to re-run the
        /// measurement, not rebuild anything.
        func updateContainerIfNeeded(scnView: SCNView) {
            let bounds = scnView.bounds
            guard bounds != lastBounds, bounds.width > 0, bounds.height > 0 else { return }
            lastBounds = bounds

            let midX = CGFloat(bounds.midX)
            let midY = CGFloat(bounds.midY)

            // Exact, not approximated: unprojectPoint knows the real camera position, FOV, and
            // orientation, so casting a ray through each screen edge and intersecting it with
            // the table plane gives the true screen-edge extent. Both axes are measured
            // independently since the camera's vertical FOV (set on `SCNCamera`) doesn't imply
            // the same visible extent horizontally once the view isn't square.
            let left = pointOnPlane(forScreenPoint: CGPoint(x: 0, y: midY), atHeight: 0, in: scnView)
            let right = pointOnPlane(forScreenPoint: CGPoint(x: bounds.width, y: midY), atHeight: 0, in: scnView)
            restVisibleHalfWidth = abs(right.x - left.x) / 2

            let top = pointOnPlane(forScreenPoint: CGPoint(x: midX, y: 0), atHeight: 0, in: scnView)
            let bottom = pointOnPlane(forScreenPoint: CGPoint(x: midX, y: bounds.height), atHeight: 0, in: scnView)
            restVisibleHalfDepth = abs(bottom.z - top.z) / 2
        }

        /// Casts a screen point through the camera and returns where that ray crosses a
        /// horizontal plane at the given world-space height. For an orthographic camera every
        /// point along the ray shares the same X/Z regardless of depth (parallel rays), so this
        /// reduces to a single unproject; for perspective, rays diverge with depth, so this
        /// intersects two points along the ray (near and far) against the target height to find
        /// the actual plane-crossing point — the general, projection-agnostic version of what
        /// this code used to assume was always true (and always at Y = 0).
        private func pointOnPlane(forScreenPoint point: CGPoint, atHeight targetY: Float, in scnView: SCNView) -> SCNVector3 {
            let near = scnView.unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 0))
            let far = scnView.unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 1))
            let dy = far.y - near.y
            guard abs(dy) > 0.0001 else { return SCNVector3(near.x, targetY, near.z) }
            let t = (targetY - near.y) / dy
            return SCNVector3(near.x + t * (far.x - near.x), targetY, near.z + t * (far.z - near.z))
        }

        /// A single large flat felt plane, no walls, no ceiling — dice are free to roll and slide
        /// anywhere on it regardless of how the roll was triggered (button, phone shake, or a
        /// finger throw). Built once; unlike the old screen-fit tray, its size doesn't depend on
        /// the view's bounds, so nothing needs to rebuild it later.
        private func buildTable() {
            guard let scene = scene else { return }
            tableNode?.removeFromParentNode()

            let thickness: Float = 3.0
            let floorGeometry = SCNBox(
                width: CGFloat(feltHalfSize * 2), height: CGFloat(thickness), length: CGFloat(feltHalfSize * 2),
                chamferRadius: 0
            )
            let floorMaterial = SCNMaterial()
            floorMaterial.diffuse.contents = FeltTexture.image()
            floorMaterial.diffuse.wrapS = .repeat
            floorMaterial.diffuse.wrapT = .repeat
            // Tile density carried over from the old screen-fit felt (roughly one tile per 1.5
            // world units) so the felt's texture reads the same up close as it did before — just
            // repeated across a much larger area instead of stretched across it.
            let tileSize: Float = 1.5
            let repeats = (feltHalfSize * 2) / tileSize
            floorMaterial.diffuse.contentsTransform = SCNMatrix4MakeScale(repeats, repeats, 1)
            floorMaterial.lightingModel = .lambert
            floorGeometry.materials = [floorMaterial]
            let floorNode = SCNNode(geometry: floorGeometry)
            floorNode.position = SCNVector3(0, -thickness / 2, 0)
            let floorBody = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: floorGeometry, options: nil))
            floorBody.restitution = 0.35
            // Raised alongside the die's own `friction` (see `DiceGeometry.makeNode`) — SceneKit
            // combines both surfaces' friction into the actual contact value, so both sides went up
            // together to make dice grip the felt harder and slide to a stop sooner.
            floorBody.friction = 0.9
            floorNode.physicsBody = floorBody

            scene.rootNode.addChildNode(floorNode)
            tableNode = floorNode
        }

        // MARK: - Dice

        func rebuild(count: Int, values: [Int]) {
            guard let scene = scene else { return }
            for node in diceNodes { node.removeFromParentNode() }
            diceNodes.removeAll()
            recentSpeed.removeAll()
            shakeAxes.removeAll()
            activeContacts.removeAll()
            for indicator in holdIndicatorNodes.values { indicator.removeFromParentNode() }
            holdIndicatorNodes.removeAll()
            heldIndices.removeAll()

            let dieSize = DiceGeometry.size
            let restY = Float(dieSize) / 2 + 0.05

            // Spread dice around a small ring at the table's center, all resting flat on the
            // felt — not stacked in a vertical pile, which looked odd and made them tumble off
            // each other the instant physics kicked in.
            let ringRadius: Float = count > 1 ? Float(dieSize) * 1.3 : 0
            let angleStep = (2 * Float.pi) / Float(max(count, 1))

            for i in 0..<count {
                // Classic table dice: white body, black pips — a fixed look independent of the
                // app's per-game accent palette.
                let node = DiceGeometry.makeNode(faceColor: .white, pipColor: .black)
                let angle = angleStep * Float(i)
                node.position = SCNVector3(cos(angle) * ringRadius, restY, sin(angle) * ringRadius)

                let value = i < values.count ? values[i] : 1
                node.eulerAngles = DiceGeometry.eulerAngles(forValue: value)

                scene.rootNode.addChildNode(node)
                diceNodes.append(node)
            }
        }

        /// Applies (or clears) a per-die hold: held dice go kinematic — frozen in place, immune
        /// to gravity/motion/collisions from other dice — and get a colored ring underneath so
        /// it's visually obvious which dice will survive the next throw. Unheld dice go back to
        /// dynamic. A no-op for indices whose held state hasn't actually changed, so this is
        /// cheap to call unconditionally every `updateUIView`.
        func updateHeldIndices(_ indices: Set<Int>) {
            guard indices != heldIndices else { return }
            for i in 0..<diceNodes.count {
                let shouldBeHeld = indices.contains(i)
                guard shouldBeHeld != heldIndices.contains(i) else { continue }
                let node = diceNodes[i]
                node.physicsBody?.type = shouldBeHeld ? .kinematic : .dynamic
                if shouldBeHeld {
                    node.physicsBody?.velocity = SCNVector3(0, 0, 0)
                    node.physicsBody?.angularVelocity = SCNVector4(0, 0, 0, 0)
                    addHoldIndicator(for: node)
                } else {
                    removeHoldIndicator(for: node)
                }
            }
            heldIndices = indices
        }

        private func addHoldIndicator(for node: SCNNode) {
            guard let scene = scene else { return }
            let size = Double(DiceGeometry.size)
            let plane = SCNPlane(width: size * 1.4, height: size * 1.4)
            plane.cornerRadius = size * 0.25
            let material = SCNMaterial()
            material.diffuse.contents = holdIndicatorColor
            material.lightingModel = .constant
            plane.materials = [material]
            let indicatorNode = SCNNode(geometry: plane)
            // A plane parented to the die itself would tumble with the die's arbitrary settled
            // rotation (whichever face landed up doesn't mean the box's local axes are
            // world-aligned); placed as a sibling at the die's current world position instead,
            // it stays flat on the felt regardless.
            let pos = node.presentation.position
            indicatorNode.position = SCNVector3(pos.x, 0.03, pos.z)
            indicatorNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
            indicatorNode.opacity = 0.55
            scene.rootNode.addChildNode(indicatorNode)
            holdIndicatorNodes[ObjectIdentifier(node)] = indicatorNode
        }

        private func removeHoldIndicator(for node: SCNNode) {
            let id = ObjectIdentifier(node)
            holdIndicatorNodes[id]?.removeFromParentNode()
            holdIndicatorNodes[id] = nil
        }

        // MARK: - Throwing

        /// Below this release speed (world units/sec), a drag release doesn't count as a flick
        /// — same as before this feature existed, lifting your finger just drops the dice where
        /// they are rather than throwing them.
        private static let flickSpeedThreshold: Float = 1.5
        /// Clamp on the release speed actually used to scale the throw, so a single noisy/huge
        /// instantaneous sample (touch events don't arrive at a perfectly even rate) can't spike
        /// the impulse into something absurd — same reasoning as the distance cap in
        /// `applyTouchAttraction`. This is the actual ceiling on throw strength: raising
        /// `flickImpulseScale` no longer pushes a maxed-out flick any harder once `speed` is
        /// already pinned at this value. Halved again (12 → 6) — still just the ceiling, not
        /// `flickBaseStrength`/`flickImpulseScale` (the "how hard does a flick feel as you swipe
        /// harder" ramp, left alone since that scaling itself reads right).
        private static let maxFlickSpeed: Float = 6.0
        /// A flick clearing the threshold at all should already read as a deliberate throw, not
        /// a marginal bump over the default toss — this is added on top of the speed-scaled
        /// term below, not instead of it. Raised (4.0 → 6.0) alongside `maxFlickSpeed` — gravity
        /// and the lighter die mass (see `DiceGeometry.makeNode`) are both doing more of the work
        /// of keeping throws grounded now, so the impulse itself can go back up.
        private static let flickBaseStrength: Float = 6.0
        /// World-units-of-impulse per (world-unit/sec) of measured release speed, on top of the
        /// base above — tuned so a realistic fast on-screen flick still reads as clearly more
        /// deliberate than the default toss, without the max-speed case (`maxFlickSpeed`) alone
        /// producing an ejector-seat impulse.
        private static let flickImpulseScale: Float = 0.7
        /// How much of a die's spin axis comes from "rolling forward" along the flick direction
        /// vs. a fully random axis — see `rollAxis` in `applyThrowImpulses`. 1 would look like a
        /// wheel rolling in a dead-straight line (too mechanical for a tumbling die); 0 is the old
        /// fully-random tumble, which reads as disconnected from where the flick actually sent the
        /// dice. This blends toward "rolling," not fully committing to it.
        private static let rollAxisWeight: Float = 0.65
        /// Normalized XZ direction of the flick currently in flight, or nil when the last throw
        /// wasn't a flick (button/hold-to-roll tosses have no gesture direction to preserve).
        /// Read every physics step by the drift-assist below.
        private var flickDirection: SCNVector3?
        /// How long after a flick the drift-assist keeps nudging dice along `flickDirection` —
        /// short enough to only counteract the first wave of die-die collisions right off the
        /// impulse, not long enough to fight the dice's own bouncing/settling afterward.
        private var flickAssistUntil: Date?
        private static let flickAssistDuration: TimeInterval = 0.4
        /// Constant force (not scaled by speed) along the flick direction — enough to keep the
        /// overall throw reading as "moving toward where it was flicked" through a collision or
        /// two, without being strong enough to visibly override the physics (dice still bounce,
        /// spread, and deflect off each other same as always).
        private static let flickAssistStrength: Float = 2.2

        func throwDice() {
            settleWorkItem?.cancel()
            consecutiveSlowChecks = 0
            cancelGathering()
            applyThrowImpulses(flickVelocity: nil)
            scheduleSettleCheck(elapsed: 0)
        }

        /// Applies each die's launch impulse/torque. With `flickVelocity` (a real, measured
        /// on-screen release speed and direction), the throw's strength and direction actually
        /// come from that gesture — a fast flick produces a harder, farther-traveling, faster-
        /// spinning tumble than a slow one, instead of every roll (however it's triggered)
        /// playing the same fixed random toss. `nil` (button press, hold-to-roll) falls back to
        /// that original fixed random toss, since there's no gesture to carry momentum from.
        private func applyThrowImpulses(flickVelocity: SCNVector3?) {
            lightImpact.prepare()
            mediumImpact.prepare()

            // Direction persists for the drift-assist below (see didSimulatePhysicsAtTime) —
            // only a flick has a gesture direction worth preserving through the first collisions;
            // a button/hold-to-roll toss has no "intended direction," so nothing to assist.
            if let flickVelocity {
                let rawSpeed = sqrt(flickVelocity.x * flickVelocity.x + flickVelocity.z * flickVelocity.z)
                if rawSpeed > 0.01 {
                    flickDirection = SCNVector3(flickVelocity.x / rawSpeed, 0, flickVelocity.z / rawSpeed)
                    flickAssistUntil = Date().addingTimeInterval(Self.flickAssistDuration)
                } else {
                    flickDirection = nil
                    flickAssistUntil = nil
                }
            } else {
                flickDirection = nil
                flickAssistUntil = nil
            }

            for (index, node) in diceNodes.enumerated() {
                guard !heldIndices.contains(index) else { continue }
                guard let body = node.physicsBody else { continue }
                body.velocity = SCNVector3(0, 0, 0)
                body.angularVelocity = SCNVector4(0, 0, 0, 0)

                let impulse: SCNVector3
                let torqueAxis: SCNVector3
                let torqueMagnitude: Float
                if let flickVelocity {
                    let rawSpeed = sqrt(flickVelocity.x * flickVelocity.x + flickVelocity.z * flickVelocity.z)
                    let speed = min(rawSpeed, Self.maxFlickSpeed)
                    let dirX = rawSpeed > 0.01 ? flickVelocity.x / rawSpeed : 0
                    let dirZ = rawSpeed > 0.01 ? flickVelocity.z / rawSpeed : 0
                    // Direction normalized then re-scaled by strength (rather than scaling the
                    // raw velocity components directly) so the base-strength floor applies
                    // consistently regardless of the flick's angle — a diagonal flick's X/Z
                    // components are individually smaller than a straight one of the same speed,
                    // and scaling the raw components would let that shrink the floor away.
                    let strength = Self.flickBaseStrength + speed * Self.flickImpulseScale
                    // Vertical component is a fixed "hop" — deliberately *not* scaled by
                    // `strength`. Scaling it with throw power was exactly what sent a hard flick's
                    // dice arcing high into the air: more power should mean "travels farther across
                    // the felt," not "launches higher off it." Raised (2...4 → 6...10) now that
                    // stronger gravity (see `gravityMagnitude`) pulls a bigger hop back down
                    // quickly instead of leaving it hanging.
                    impulse = SCNVector3(
                        dirX * strength + Float.random(in: -0.6...0.6),
                        Float.random(in: 6...10),
                        dirZ * strength + Float.random(in: -0.6...0.6)
                    )
                    // Dampened from `14 + strength*2.6` — the initial spin was winding up far
                    // faster than the throw itself warranted, on top of `angularDamping` (see
                    // `DiceGeometry.makeNode`) now bleeding it off quicker too.
                    torqueMagnitude = 6 + strength * 1.2

                    // A real object rolling forward along `direction` on the ground (`up`) spins
                    // around the horizontal axis `up × direction` — the axis a wheel travelling
                    // that way would turn on. Blending toward that axis (rather than using it
                    // outright) makes the tumble read as "heading where it was flicked" instead of
                    // fighting the throw's own direction, while `rollAxisWeight` < 1 keeps enough
                    // randomness that it still looks like a tumbling die, not a rolling wheel.
                    let rollAxis = SCNVector3(dirZ, 0, -dirX)
                    let randomAxis = SCNVector3(
                        Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)
                    )
                    torqueAxis = SCNVector3(
                        rollAxis.x * Self.rollAxisWeight + randomAxis.x * (1 - Self.rollAxisWeight),
                        rollAxis.y * Self.rollAxisWeight + randomAxis.y * (1 - Self.rollAxisWeight),
                        rollAxis.z * Self.rollAxisWeight + randomAxis.z * (1 - Self.rollAxisWeight)
                    )
                } else {
                    // Raised alongside the flick constants above — same reasoning: gravity and
                    // the lighter die mass keep this grounded now, so the default toss can hit
                    // harder (and hop higher) without it needing its own separate justification.
                    impulse = SCNVector3(
                        Float.random(in: -3...3),
                        Float.random(in: 7...10),
                        Float.random(in: -3...3)
                    )
                    // Dampened from `rand(8...14)` — initial spin generally needed to come down,
                    // not just on the flick path.
                    torqueMagnitude = Float.random(in: 4...7)
                    torqueAxis = SCNVector3(
                        Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)
                    )
                }
                body.applyForce(impulse, asImpulse: true)

                let axisLength = sqrt(
                    torqueAxis.x * torqueAxis.x + torqueAxis.y * torqueAxis.y + torqueAxis.z * torqueAxis.z
                )
                let normalizedAxis = axisLength > 0.0001
                    ? SCNVector3(torqueAxis.x / axisLength, torqueAxis.y / axisLength, torqueAxis.z / axisLength)
                    : SCNVector3(0, 1, 0)
                let torque = SCNVector4(normalizedAxis.x, normalizedAxis.y, normalizedAxis.z, torqueMagnitude)
                body.applyTorque(torque, asImpulse: true)
            }
        }

        private func scheduleSettleCheck(elapsed: TimeInterval) {
            let workItem = DispatchWorkItem { [weak self] in
                self?.checkSettled(elapsed: elapsed)
            }
            settleWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + (elapsed == 0 ? 0.5 : 0.2), execute: workItem)
        }

        /// A single low-velocity sample isn't reliable proof a die is actually done moving — a
        /// bouncing die's speed passes through near-zero at the top of every bounce arc, so one
        /// unlucky sample can read a face mid-tumble. Require several consecutive slow readings
        /// in a row before trusting it, resetting the streak the moment any die speeds back up.
        private func checkSettled(elapsed: TimeInterval) {
            // Deliberately ignores horizontal linear velocity: continuous tilt-driven gravity
            // means a die can be gently, indefinitely sliding across the felt without ever
            // reaching near-zero speed, which made this near-impossible to satisfy before. What
            // actually determines "which face is up" is rotation and floor contact — sliding
            // flat across the table doesn't change that, so only those two need to be still.
            let restY = Float(DiceGeometry.size) / 2 + 0.05
            let allSlow = diceNodes.allSatisfy { node in
                guard let body = node.physicsBody else { return true }
                let onFloor = abs(node.presentation.position.y - restY) < 0.15
                let notTumbling = abs(body.angularVelocity.w) < 0.15
                return onFloor && notTumbling
            }
            consecutiveSlowChecks = allSlow ? consecutiveSlowChecks + 1 : 0

            if consecutiveSlowChecks >= 3 || elapsed > 4.0 {
                reportSettled()
                return
            }

            scheduleSettleCheck(elapsed: elapsed + 0.2)
        }

        private func reportSettled() {
            // "Up" off the table is always world +Y here — gravity's downward pull always has a
            // -Y component keeping dice on the felt, regardless of the horizontal tilt slide.
            let values = diceNodes.map { DiceGeometry.topValue(for: $0, gravity: SCNVector3(0, -gravityMagnitude, 0)) }
            onSettled?(values)
            // The reported values are locked in above — everything from here on only translates
            // dice across the felt (never re-orients them), so gathering afterward can't change
            // what was just reported.
            beginGathering()
        }

        // MARK: - Gathering

        /// Starts pulling back in any unheld die that's landed outside the resting spread, rather
        /// than leaving a hard flick's spread sitting wherever it stopped. Dice only need to come
        /// back *within* a radius of the settled centroid — the same spacing `rebuild()` gives a
        /// fresh roll — not collapse onto an assigned slot or a single point; a die already inside
        /// that radius is left alone entirely, and one that's outside it targets the nearest point
        /// on the radius's own boundary (straight back along its current direction from centroid),
        /// not a specific angle the other dice have to coordinate around. Skips a lone die (nothing
        /// to gather toward) and any held dice (kinematic — physics forces are a no-op on them
        /// anyway, and a held die's position is meant to stay put).
        private func beginGathering() {
            gatherTargets.removeAll()
            guard diceNodes.count > 1 else { return }

            let positions = diceNodes.map(\.presentation.position)
            var sumX: Float = 0, sumZ: Float = 0
            for p in positions { sumX += p.x; sumZ += p.z }
            let count = Float(positions.count)
            let centroidX = sumX / count
            let centroidZ = sumZ / count

            let restRadius = Float(DiceGeometry.size) * 1.3

            for (index, node) in diceNodes.enumerated() {
                guard !heldIndices.contains(index) else { continue }
                let pos = node.presentation.position
                let dx = pos.x - centroidX
                let dz = pos.z - centroidZ
                let distance = sqrt(dx * dx + dz * dz)
                guard distance > restRadius else { continue }
                let scale = restRadius / distance
                gatherTargets[ObjectIdentifier(node)] = SCNVector3(
                    centroidX + dx * scale, 0, centroidZ + dz * scale
                )
                addGlow(for: node)
                // A single tactile cue for this die starting to lift off — not for the sliding
                // motion itself (see `physicsWorld(_:didBegin:)`, which now skips haptics for any
                // contact involving a gathering die; that continuous collision buzz as dice glide
                // past each other read as noisy, not the "just when they lift" moment this is).
                lightImpact.prepare()
                let generator = lightImpact
                DispatchQueue.main.async {
                    generator.impactOccurred()
                }
            }
            gatherStartTime = gatherTargets.isEmpty ? nil : Date()
        }

        private func cancelGathering() {
            gatherTargets.removeAll()
            gatherStartTime = nil
            for node in glowNodes.values { node.removeFromParentNode() }
            glowNodes.removeAll()
        }

        /// Faint blue pool of light on the felt directly beneath a gathering die — same
        /// sibling-node technique as `addHoldIndicator` (parented to the scene, not the die
        /// itself, so it stays flat regardless of the die's own settled rotation). Starts small
        /// and grows as the die lifts (see the physics loop, which scales and repositions it every
        /// gather step to track the die's live height/position) — reads as the glow building up
        /// underneath the die as it rises, rather than a fixed decal.
        private func addGlow(for node: SCNNode) {
            guard let scene, glowNodes[ObjectIdentifier(node)] == nil else { return }
            let size = Double(DiceGeometry.size) * 2.2
            let plane = SCNPlane(width: size, height: size)
            let material = SCNMaterial()
            material.diffuse.contents = GlowTexture.image(color: UIColor(red: 0.25, green: 0.55, blue: 1.0, alpha: 1))
            material.lightingModel = .constant
            material.blendMode = .add
            plane.materials = [material]
            let glowNode = SCNNode(geometry: plane)
            let pos = node.presentation.position
            glowNode.position = SCNVector3(pos.x, 0.02, pos.z)
            glowNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
            glowNode.opacity = 0.55
            glowNode.scale = SCNVector3(0.35, 0.35, 0.35)
            scene.rootNode.addChildNode(glowNode)
            glowNodes[ObjectIdentifier(node)] = glowNode
        }

        private func removeGlow(for node: SCNNode) {
            let id = ObjectIdentifier(node)
            glowNodes[id]?.removeFromParentNode()
            glowNodes[id] = nil
        }

        /// Weaker, simpler cousin of `applyTouchAttraction`'s spring: no shake torque (this should
        /// read as dice quietly sliding together, not being shaken) — just enough to visibly glide
        /// loose dice back into the cluster. Returns the remaining horizontal distance to the
        /// target so the caller can tell when a die has effectively arrived.
        @discardableResult
        private func applyGatherAttraction(to body: SCNPhysicsBody, at position: SCNVector3, target: SCNVector3) -> Float {
            let toTargetX = target.x - position.x
            let toTargetZ = target.z - position.z
            let distance = sqrt(toTargetX * toTargetX + toTargetZ * toTargetZ)

            // Stronger and quicker to close than before — dice should visibly hustle back into
            // the cluster, not drift in. Damping raised to match (still at/above critical for
            // this spring strength, so it glides to a stop rather than overshooting/oscillating).
            let attractStrength: Float = 5.0
            let dampingStrength: Float = 4.5
            let v = body.velocity
            let forceX = toTargetX * attractStrength - v.x * dampingStrength
            let forceZ = toTargetZ * attractStrength - v.z * dampingStrength

            // Lifts off the felt while sliding together — same damped-spring-to-height technique
            // `applyTouchAttraction` uses to hover a dragged die, just a smaller target height:
            // clearly clear of contact with the table (so dice glide past each other cleanly
            // instead of catching on table friction or shoving each other sideways mid-slide),
            // without reading as "held way up in the air" like the touch-drag hover does. Settles
            // back down on its own once gathering ends and this force stops — no separate "set
            // back down" step needed.
            // Softened (strength 12 → 5, damping recalculated to match at critical) so the rise
            // reads as a gentle, gradual draw upward — closer to a soft suction than a snap — not
            // an abrupt pop off the table.
            let restY = Float(DiceGeometry.size) / 2 + 0.05
            let liftHeight = restY + Float(DiceGeometry.size) * 2.0
            let liftStrength: Float = 5.0
            let liftDamping: Float = 4.5 // ~critical for this strength
            let forceY = (liftHeight - position.y) * liftStrength - v.y * liftDamping

            // Rotation is frozen for the entire glide — a settled die's face was just reported via
            // `reportSettled`, so there's nothing left to visually reinforce by letting it keep
            // spinning, and any residual angular velocity (or a nudge from bumping another die
            // mid-slide) would otherwise read as the die still tumbling while it's actually just
            // sliding into place.
            body.angularVelocity = SCNVector4(0, 0, 0, 0)

            body.applyForce(SCNVector3(forceX, forceY, forceZ), asImpulse: false)
            return distance
        }

        // MARK: - Motion

        /// Three combined effects, driven primarily by `motion.userAcceleration` (the device's
        /// own acceleration with gravity subtracted — i.e. actual physical movement, not
        /// orientation), which is the main "dice move with the phone" feel:
        /// - A continuous nudge force scaled directly off acceleration, so ordinary movement —
        ///   moving the phone left/right/up/down — visibly pushes the dice along with it.
        /// - A one-shot "fling" impulse + spin when acceleration spikes past a threshold (a
        ///   deliberate quick flick), giving dice real carried momentum instead of just sliding —
        ///   debounced so one flick doesn't fire repeatedly across consecutive frames.
        /// - Tilt (`motion.gravity`) still redirects gravity's horizontal component, kept
        ///   deliberately secondary now (lower scale) so it reads as ambient "the tray is
        ///   tilted" rather than competing with the acceleration-driven feel above.
        /// `.x`/`.y` are ~0 at rest and grow with tilt/movement; the exact axis mapping/signs and
        /// thresholds here are reasoned, not verified against a real device.
        func startMotionUpdates() {
            guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
            motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
            motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, let motion else { return }

                // While a finger is dragging dice around, that's exclusive control — no tilt,
                // ambient nudge, or fling should compete with it. Gravity still needs a value to
                // keep dice resting on the felt, just with the horizontal tilt bias zeroed out.
                guard self.touchTarget == nil else {
                    self.scene?.physicsWorld.gravity = SCNVector3(0, -self.gravityMagnitude, 0)
                    return
                }

                let g = motion.gravity
                let tiltScale: Float = 4.0
                self.scene?.physicsWorld.gravity = SCNVector3(
                    Float(g.x) * tiltScale,
                    -self.gravityMagnitude,
                    Float(g.y) * tiltScale
                )

                let a = motion.userAcceleration
                let ax = Float(a.x), ay = Float(a.y)
                let accelMagnitude = sqrt(ax * ax + ay * ay + Float(a.z) * Float(a.z))

                let nudgeScale: Float = 16.0
                let nudge = SCNVector3(ax * nudgeScale, 0, ay * nudgeScale)
                for node in self.diceNodes {
                    node.physicsBody?.applyForce(nudge, asImpulse: false)
                }

                let flingThreshold: Float = 1.0
                let now = Date()
                if self.allowFlingRoll, accelMagnitude > flingThreshold, now.timeIntervalSince(self.lastFlingTime) > 0.35 {
                    self.lastFlingTime = now
                    // Pulls toward the table's center rather than a fixed screen-edge direction —
                    // reads as "shake the dice up," gathering them back in before the toss,
                    // rather than flinging them off in whatever direction they happened to be.
                    let flingScale: Float = 2.5
                    for node in self.diceNodes {
                        guard let body = node.physicsBody else { continue }
                        let toCenterX = -node.presentation.position.x
                        let toCenterZ = -node.presentation.position.z
                        let distance = sqrt(toCenterX * toCenterX + toCenterZ * toCenterZ)
                        let dirX = distance > 0.05 ? toCenterX / distance : 0
                        let dirZ = distance > 0.05 ? toCenterZ / distance : 0
                        let fling = SCNVector3(dirX * accelMagnitude * flingScale, 0.6, dirZ * accelMagnitude * flingScale)
                        body.applyForce(fling, asImpulse: true)
                        body.applyTorque(
                            SCNVector4(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: 3...6)),
                            asImpulse: true
                        )
                    }
                    self.beginRolling()
                }
            }
        }

        /// Marks a spontaneous roll (phone fling, hold-to-roll, or an on-screen flick) as the
        /// start of a new "roll" — clears any prior settle-detection state and restarts the
        /// same settle-check pipeline `throwDice()` uses, and tells the view model rolling has
        /// begun so the UI (Rolling… text, disabled controls) reacts exactly like a
        /// button-triggered roll. Once the dice stop tumbling, the existing `checkSettled` →
        /// `reportSettled` → `onSettled` chain reads and reports their new values same as any
        /// other roll. `flickVelocity` is only non-nil for the on-screen-flick trigger — the
        /// phone-fling path already applies its own impulses before calling this, and
        /// hold-to-roll relies on the shake already in progress from the held touch, so neither
        /// needs (or should get) a second impulse applied here. Gated by `canRoll` — for games
        /// with turn/roll-count rules (Yahtzee), this is what stops an on-screen flick from
        /// sneaking in a roll the Reroll button itself wouldn't currently allow. The phone-fling
        /// path is unaffected in practice since `allowFlingRoll` already disables it outright in
        /// tap-to-hold mode, before any impulse is applied — this check runs before this function
        /// does anything else either way, so a rejected hold-to-roll/flick never partially starts.
        private func beginRolling(flickVelocity: SCNVector3? = nil) {
            guard canRoll() else { return }
            settleWorkItem?.cancel()
            consecutiveSlowChecks = 0
            cancelGathering()
            onRollStarted?()
            if let flickVelocity {
                applyThrowImpulses(flickVelocity: flickVelocity)
            }
            scheduleSettleCheck(elapsed: 0)
        }

        func stopMotionUpdates() {
            motionManager.stopDeviceMotionUpdates()
        }

        // MARK: - Touch

        /// A plain `UIPanGestureRecognizer` — previously this used `UILongPressGestureRecognizer`
        /// with zero minimum duration and unlimited allowable movement, so `.began` fires the
        /// instant a finger touches down with no minimum drag distance — unlike a plain
        /// `UIPanGestureRecognizer`, which needs a small movement before it recognizes. The
        /// earlier switch to `UIPanGestureRecognizer` turned out not to be the actual fix for
        /// dice not tracking the finger — the real bug was reading a physics-driven node's
        /// `.position` (stale for a dynamic body) instead of `.presentation.position` (see
        /// `applyTouchAttraction` and the containment clamp below) — so there's no more reason
        /// not to have the instant response back.
        /// `tapToHold` layers hold-toggling onto the same gesture rather than replacing it: a
        /// touch that starts directly on a die is ambiguous at first (see `touchedDieIndex`) —
        /// resolved to a tap (`onDieTapped`) if it releases without moving past
        /// `tapMovementThreshold`, or to the same drag/shake/flick gesture every other touch gets
        /// if it moves past that threshold or never started on a die at all. Games with no hold
        /// concept (`onDieTapped == nil`) never enter the ambiguous state, so this is a pure
        /// addition for them, not a behavior change.
        func setUpTouchTracking(on scnView: SCNView, tapToHold: Bool) {
            self.tapToHold = tapToHold
            allowFlingRoll = !tapToHold
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleTouch(_:)))
            recognizer.minimumPressDuration = 0
            recognizer.allowableMovement = .greatestFiniteMagnitude
            scnView.addGestureRecognizer(recognizer)
        }

        @objc private func handleTouch(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            switch recognizer.state {
            case .began:
                cancelGathering()
                flickDirection = nil
                flickAssistUntil = nil
                hasTriggeredHoldRoll = false
                let point = recognizer.location(in: view)
                let worldPoint = pointOnPlane(forScreenPoint: point, atHeight: 0, in: view)

                if tapToHold, let hitNode = view.hitTest(point, options: nil).first?.node,
                   let index = diceNodes.firstIndex(of: hitNode) {
                    // Ambiguous start — could still become a tap (toggle hold) or a real
                    // drag/flick, decided in `.changed`. Nothing else starts yet (no drag
                    // attraction, no hold-to-roll timer) so a deliberate tap on a die never
                    // accidentally triggers either.
                    touchedDieIndex = index
                    touchStartScreenPoint = point
                    touchTarget = nil
                    touchHoldStartTime = nil
                } else {
                    touchedDieIndex = nil
                    touchStartScreenPoint = nil
                    touchTarget = worldPoint
                    touchHoldStartTime = Date()
                }
                lastDragWorldPosition = worldPoint
                lastDragTime = Date()
                dragVelocity = SCNVector3(0, 0, 0)
                peakDragSpeed = 0
                peakDragVelocity = SCNVector3(0, 0, 0)
            case .changed:
                let point = recognizer.location(in: view)
                let worldPoint = pointOnPlane(forScreenPoint: point, atHeight: 0, in: view)
                if let startPoint = touchStartScreenPoint {
                    let dx = point.x - startPoint.x
                    let dy = point.y - startPoint.y
                    if sqrt(dx * dx + dy * dy) > Self.tapMovementThreshold {
                        // Moved enough to stop being a candidate tap — becomes a normal drag from
                        // here, same as a touch that started on empty felt.
                        touchedDieIndex = nil
                        touchStartScreenPoint = nil
                        touchTarget = worldPoint
                    }
                } else {
                    touchTarget = worldPoint
                }
                if touchTarget != nil { updateDragVelocity(to: worldPoint) }
            default:
                if let index = touchedDieIndex {
                    onDieTapped?(index)
                } else if !hasTriggeredHoldRoll, peakDragSpeed > Self.flickSpeedThreshold {
                    // A release fast enough to count as a flick hands its peak measured velocity
                    // to the throw — see `applyThrowImpulses` — instead of just dropping the dice
                    // where they were pulled to, which is what a slow release still does. Skipped
                    // if hold-to-roll already claimed this touch (see the 0.5s timer in
                    // didSimulatePhysicsAtTime): that path is already mid-roll by the time the
                    // finger lifts, so this shouldn't fire a second one on top of it.
                    beginRolling(flickVelocity: peakDragVelocity)
                }
                touchTarget = nil
                touchedDieIndex = nil
                touchStartScreenPoint = nil
                touchHoldStartTime = nil
                lastDragWorldPosition = nil
                lastDragTime = nil
            }
        }

        /// Estimates world-space drag velocity from consecutive touch samples — piggybacking on
        /// the existing long-press recognizer's `.changed` events rather than adding a second,
        /// competing gesture recognizer (e.g. a `UIPanGestureRecognizer`) just to get a built-in
        /// velocity reading.
        private func updateDragVelocity(to worldPoint: SCNVector3) {
            let now = Date()
            guard let lastPos = lastDragWorldPosition, let lastTime = lastDragTime else {
                lastDragWorldPosition = worldPoint
                lastDragTime = now
                return
            }
            let dt = Float(now.timeIntervalSince(lastTime))
            // Back-to-back touch events can land at nearly the same timestamp; dividing by a
            // near-zero dt would spike the estimate, so skip updating on those.
            guard dt > 0.008 else { return }

            let instantVelocity = SCNVector3((worldPoint.x - lastPos.x) / dt, 0, (worldPoint.z - lastPos.z) / dt)
            let smoothing: Float = 0.6
            dragVelocity = SCNVector3(
                dragVelocity.x * (1 - smoothing) + instantVelocity.x * smoothing,
                0,
                dragVelocity.z * (1 - smoothing) + instantVelocity.z * smoothing
            )
            let currentSpeed = sqrt(dragVelocity.x * dragVelocity.x + dragVelocity.z * dragVelocity.z)
            if currentSpeed > peakDragSpeed {
                peakDragSpeed = currentSpeed
                peakDragVelocity = dragVelocity
            }
            lastDragWorldPosition = worldPoint
            lastDragTime = now
        }

        /// Pulls every die horizontally toward `touchTarget` and vertically toward a hover height
        /// above the table, both damped springs (undamped would overshoot and oscillate), plus a
        /// strong randomized-axis torque each step for a "shaking in a cup" tumble rather than a
        /// directional roll. Only active while a finger is down; does not affect settle
        /// detection or reported values — this is a physical toy, not an alternate roll.
        private func applyTouchAttraction(to body: SCNPhysicsBody, at position: SCNVector3, target: SCNVector3) {
            var toTargetX = target.x - position.x
            var toTargetZ = target.z - position.z

            // Cap the spring's pull distance so a sudden finger movement — or a burst of touch
            // events landing between physics steps — can't spike the force into a one-frame
            // overcorrection; the damping term below still reflects real velocity, uncapped.
            let distance = sqrt(toTargetX * toTargetX + toTargetZ * toTargetZ)
            let maxDistance: Float = 4.0
            if distance > maxDistance {
                let scale = maxDistance / distance
                toTargetX *= scale
                toTargetZ *= scale
            }

            // Damping was under critical (for this spring strength and die mass, critical is
            // ~3.46) — meaning the spring would overshoot the finger and oscillate back rather
            // than smoothly catching up. At/above critical, it chases the target with a visible
            // lag but no bounce.
            let attractStrength: Float = 5.0
            let dampingStrength: Float = 3.5
            let v = body.velocity
            let forceX = toTargetX * attractStrength - v.x * dampingStrength
            let forceZ = toTargetZ * attractStrength - v.z * dampingStrength
            // A raw constant upward force only "feels lighter" by an amount that depends on
            // whatever else is pulling on the die — not a reliable way to guarantee it clears
            // the table. A damped spring toward a specific target height (same technique as the
            // horizontal pull toward touchTarget) actually gets it there and holds it.
            let restY = Float(DiceGeometry.size) / 2 + 0.05
            // Raised (3.5 → 6.0 die-heights) so a held/dragged die visibly lifts well clear of the
            // table, not just a modest hop. Damping brought to critical for this strength (was
            // under it) so the taller rise doesn't overshoot/bounce on the way up.
            let liftHeight = restY + Float(DiceGeometry.size) * 6.0
            let liftStrength: Float = 8.0
            let liftDamping: Float = 5.7
            let forceY = (liftHeight - position.y) * liftStrength - v.y * liftDamping
            body.applyForce(SCNVector3(forceX, forceY, forceZ), asImpulse: false)

            // Strong, chaotic rotation while held — like shaking dice in a cup. A fresh random
            // axis every physics step made the spin speed itself inconsistent: consecutive
            // frames' torques aren't correlated, so they partially cancel or reinforce each
            // other at random rather than adding up smoothly. Instead, each die keeps a
            // persistent axis that *drifts* — a small random nudge plus renormalize, every
            // frame — so direction changes continuously rather than jumping. With the torque's
            // magnitude held constant and only its direction wandering, the constant angular
            // damping on the body settles the spin *speed* into a steady, fast equilibrium on
            // its own, while the slowly-wandering axis keeps it visibly tumbling.
            let shakeTorqueStrength: Float = 12.0
            let axisDriftScale: Float = 0.25
            let bodyID = ObjectIdentifier(body)
            var axis = shakeAxes[bodyID] ?? SCNVector3(
                Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)
            )
            axis = SCNVector3(
                axis.x + Float.random(in: -axisDriftScale...axisDriftScale),
                axis.y + Float.random(in: -axisDriftScale...axisDriftScale),
                axis.z + Float.random(in: -axisDriftScale...axisDriftScale)
            )
            let axisLength = sqrt(axis.x * axis.x + axis.y * axis.y + axis.z * axis.z)
            if axisLength > 0.0001 {
                axis = SCNVector3(axis.x / axisLength, axis.y / axisLength, axis.z / axisLength)
            }
            shakeAxes[bodyID] = axis
            body.applyTorque(SCNVector4(axis.x, axis.y, axis.z, shakeTorqueStrength), asImpulse: false)
        }

        // MARK: - Haptics

        /// Fires on a genuinely *new* contact (die-die, die-wall, die-floor) — filtered to real
        /// hits using `recentSpeed` (see its declaration for why not `collisionImpulse`) and
        /// rate-limited so a pile of simultaneous collisions doesn't saturate the Taptic Engine.
        /// Speed thresholds are reasoned from the throw/gravity tuning, not measured on a
        /// device, so the exact values may want adjusting once felt. "New" is tracked explicitly
        /// via `activeContacts` (populated here, drained in `didEnd` below) rather than trusting
        /// every `didBegin` callback to mean "these just touched" — two bodies resting/pressed
        /// against each other (e.g. dice pressed together mid-gather) can make the physics engine
        /// re-fire `didBegin` repeatedly as its contact manifold updates internally, which read as
        /// constant buzzing during ordinary sliding rather than the single haptic an actual new
        /// hit should be.
        func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact) {
            let idA = ObjectIdentifier(contact.nodeA)
            let idB = ObjectIdentifier(contact.nodeB)
            let pair = ContactPair(idA, idB)
            guard !activeContacts.contains(pair) else { return }
            activeContacts.insert(pair)

            let speedA = recentSpeed[idA] ?? 0
            let speedB = recentSpeed[idB] ?? 0
            let impactSpeed = max(speedA, speedB)
            guard impactSpeed > 0.4 else { return }

            let now = Date()
            guard now.timeIntervalSince(lastHapticTime) > 0.06 else { return }
            lastHapticTime = now

            let generator = impactSpeed > 2.5 ? mediumImpact : lightImpact
            DispatchQueue.main.async {
                generator.impactOccurred()
            }
        }

        func physicsWorld(_ world: SCNPhysicsWorld, didEnd contact: SCNPhysicsContact) {
            activeContacts.remove(ContactPair(ObjectIdentifier(contact.nodeA), ObjectIdentifier(contact.nodeB)))
        }

        // MARK: - Containment

        /// No boundary of any kind on purpose — the table is a large, wall-free plane, and dice
        /// are meant to roll and slide freely across it regardless of how the roll was
        /// triggered. There used to be walls plus a soft edge-cushion force keeping dice off
        /// them; both are gone now, since neither means anything without a boundary to be near.
        /// (Dice aren't left entirely on their own after landing, though — see the gather spring
        /// below, which nudges them back into a cluster once a roll settles.)
        func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
            // Checked here (not in handleTouch's .changed) because a long-press recognizer
            // doesn't reliably keep firing while the finger is held perfectly still — this runs
            // every physics step regardless, so a still hold still gets timed correctly.
            if !hasTriggeredHoldRoll, let holdStart = touchHoldStartTime,
               Date().timeIntervalSince(holdStart) > 0.5 {
                hasTriggeredHoldRoll = true
                beginRolling()
            }

            // A finger actively dragging dice always wins over the automatic post-roll gather —
            // grabbing dice mid-gather (see `handleTouch`'s `.began`) already cancels it, but this
            // guard is what keeps the two from ever fighting over the same die in the same frame.
            let assistDirection: SCNVector3? = {
                guard touchTarget == nil, let dir = flickDirection, let until = flickAssistUntil,
                      Date() < until else { return nil }
                return dir
            }()
            for (index, node) in diceNodes.enumerated() {
                guard let body = node.physicsBody else { continue }
                let v = body.velocity
                recentSpeed[ObjectIdentifier(node)] = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
                if let target = touchTarget {
                    // Only while a finger is actively dragging dice around — otherwise, nothing
                    // pulls or nudges a die on its own; it just sits wherever it landed or slides
                    // under tilt like a real object on a real table.
                    // Every die targets the same raw touch point directly — no per-die offset.
                    // Dice bump into each other converging on it, which is the intended feel.
                    applyTouchAttraction(to: body, at: node.presentation.position, target: target)
                } else if let target = gatherTargets[ObjectIdentifier(node)] {
                    let distance = applyGatherAttraction(to: body, at: node.presentation.position, target: target)
                    if distance > 0.05 {
                        let pos = node.presentation.position
                        if let glow = glowNodes[ObjectIdentifier(node)] {
                            glow.position = SCNVector3(pos.x, 0.02, pos.z)
                            // Grows with how far the die has actually lifted off the felt so far
                            // (0 at table level, full size at `liftHeight`) — tied to real height
                            // rather than a scripted timer, consistent with the rest of this file.
                            let restY = Float(DiceGeometry.size) / 2 + 0.05
                            let liftHeight = restY + Float(DiceGeometry.size) * 2.0
                            let liftProgress = min(max((pos.y - restY) / (liftHeight - restY), 0), 1)
                            let scale = Float(0.35) + Float(0.65) * liftProgress
                            glow.scale = SCNVector3(scale, scale, scale)
                        }
                    } else {
                        // This die has individually arrived — stop pulling/lifting/glowing it even
                        // if other dice are still gathering, rather than waiting for the whole
                        // batch to finish. Gravity takes it the rest of the way back to the felt.
                        removeGlow(for: node)
                        gatherTargets.removeValue(forKey: ObjectIdentifier(node))
                    }
                }
                // Keeps the throw reading as "heading where it was flicked" through the first
                // die-die collisions, which would otherwise be free to redirect it however they
                // land — see `flickAssistUntil`. Skipped for held dice same as the throw itself.
                if let dir = assistDirection, !heldIndices.contains(index) {
                    body.applyForce(
                        SCNVector3(dir.x * Self.flickAssistStrength, 0, dir.z * Self.flickAssistStrength),
                        asImpulse: false
                    )
                }
            }
            // Arrival is handled per-die above; this only needs to catch the case nothing else
            // does — either everything's already arrived (nothing left to time out) or a die's
            // gotten stuck (wedged against another, distance never quite closing) past the timeout.
            if gatherTargets.isEmpty {
                gatherStartTime = nil
            } else if let start = gatherStartTime, Date().timeIntervalSince(start) > Self.maxGatherDuration {
                cancelGathering()
            }

            updateCameraFollow()
        }

        /// Pans the camera over the dice's current centroid and pulls it back (raises it) just
        /// enough to keep the whole spread in frame. The target itself is recomputed from scratch
        /// every physics step (X/Z spread only — deliberately not the dice's own Y height; that
        /// coupling made the camera balloon out whenever a throw bounced, which read as the whole
        /// scene lurching rather than a die just hopping), but the camera doesn't jump straight to
        /// it — see `cameraSpringStrength`/`cameraSpringDamping`. Settled, tightly clustered dice put the camera back at
        /// its resting height/position for free — there's no separate "zoom back in" step, it's
        /// just where this same formula settles once spread shrinks back down.
        private func updateCameraFollow() {
            guard let cameraNode, !diceNodes.isEmpty else { return }
            // A finger dragging dice around is already in direct control of where they go —
            // panning/zooming the camera to match would just fight that direct manipulation
            // (and constantly rescale what the finger is tracking against). So the camera holds
            // perfectly still for the entire drag and only resumes following once it ends —
            // whether that's a release, a flick, or a drop. Because it resumes by easing back in
            // (below) rather than snapping, this doesn't read as an abrupt jump either. Velocity
            // is zeroed so the spring below resumes from rest, not carrying over whatever it was
            // doing the instant before the freeze.
            guard touchTarget == nil else {
                cameraVelocity = SCNVector3(0, 0, 0)
                return
            }

            let positions = diceNodes.map(\.presentation.position)

            var sumX: Float = 0, sumZ: Float = 0
            for p in positions { sumX += p.x; sumZ += p.z }
            let count = Float(positions.count)
            let centroidX = sumX / count
            let centroidZ = sumZ / count

            // Panning always aims at the true centroid (for a nicely centered frame once things
            // settle), but the zoom below is measured from the camera's own *current* position,
            // not this centroid — see the comment there for why.
            let cameraX = cameraNode.position.x
            let cameraZ = cameraNode.position.z

            // Tracked per axis, not as a single radial distance — a spread that's wide along one
            // screen axis and narrow along the other needs that axis's own visible-extent
            // reference (see `restVisibleHalfWidth`/`restVisibleHalfDepth`), not a circle's worth
            // of margin in every direction. Measured from where the camera actually currently is
            // (not the dice's centroid) so the required zoom honestly reflects what needs to fit
            // on screen *right now*, independent of whether panning has caught up to centered yet
            // — a die far from a not-yet-centered camera reports a bigger required half-extent
            // than the same die would relative to a hypothetically-already-centered one, so zoom
            // compensates for pan lag automatically instead of assuming panning is instantaneous.
            var maxDeltaX: Float = 0, maxDeltaZ: Float = 0
            for p in positions {
                maxDeltaX = max(maxDeltaX, abs(p.x - cameraX))
                maxDeltaZ = max(maxDeltaZ, abs(p.z - cameraZ))
            }

            // restVisibleHalfWidth/Depth is exactly how much half-width/half-depth is visible at
            // the camera's resting height (measured by ray-casting through the camera at that
            // height — see updateContainerIfNeeded) — reusing them as the zoom's reference means
            // the zoom math is derived from those same real measurements instead of a hand-picked
            // scale factor. Visible extent scales linearly with camera height at a fixed field of
            // view, so scaling the resting height by the same ratio the required half-extent
            // exceeds its resting half-extent by gives the exact height needed to fit the spread
            // on that axis; taking the larger of the two ratios guarantees both axes fit at once.
            let pad = Float(DiceGeometry.size) // one die's own footprint, on top of its center-to-edge spread
            let widthRatio = (maxDeltaX + pad) / restVisibleHalfWidth
            let depthRatio = (maxDeltaZ + pad) / restVisibleHalfDepth
            let zoomRatio = max(1, widthRatio, depthRatio)
            let targetHeight = min(cameraHeight * zoomRatio, maxCameraHeight)
            let target = SCNVector3(centroidX, targetHeight, centroidZ)

            // Height alone still snaps immediately when the required frame is *growing* — a
            // scalar zoom change reads as a natural "pulling back to fit more in" rather than a
            // jarring jump the way an instant *pan* snap did (see below for why panning no longer
            // gets that treatment). Combined with measuring from the camera's current position
            // above, this is what actually guarantees every die stays on screen through a hard
            // throw, without requiring the pan to already be centered. Shrinking back in
            // (settling, or zooming in after a drag) has no such correctness requirement, so it
            // goes through the spring below like everything else. Vertical spring velocity is
            // zeroed on a snap so it doesn't then fight or overshoot past where it just landed.
            if target.y > cameraNode.position.y {
                cameraNode.position = SCNVector3(cameraNode.position.x, target.y, cameraNode.position.z)
                cameraVelocity.y = 0
            }

            // Critically-damped spring toward the target, integrated by hand (see
            // `cameraVelocity`) — reads current `cameraNode.position` as the starting point every
            // step, so it naturally picks up from wherever the camera actually is, including
            // right after the drag freeze above releases it, with no separate "catch up" state to
            // manage. Panning always uses the plain (non-boosted) spring now, even while the
            // frame is expanding — it no longer needs to rush to stay correct (zoom already
            // guarantees that, above), so it's free to lag behind and center up gradually, which
            // reads as a natural camera-operator move instead of a snap that didn't blend with
            // wherever the throw actually started on screen.
            let position = cameraNode.position
            let toTarget = SCNVector3(target.x - position.x, target.y - position.y, target.z - position.z)
            cameraVelocity = SCNVector3(
                cameraVelocity.x + (toTarget.x * Self.cameraSpringStrength - cameraVelocity.x * Self.cameraSpringDamping) * Self.cameraStepDT,
                cameraVelocity.y + (toTarget.y * Self.cameraSpringStrength - cameraVelocity.y * Self.cameraSpringDamping) * Self.cameraStepDT,
                cameraVelocity.z + (toTarget.z * Self.cameraSpringStrength - cameraVelocity.z * Self.cameraSpringDamping) * Self.cameraStepDT
            )
            cameraNode.position = SCNVector3(
                position.x + cameraVelocity.x * Self.cameraStepDT,
                position.y + cameraVelocity.y * Self.cameraStepDT,
                position.z + cameraVelocity.z * Self.cameraStepDT
            )
        }
    }
}
