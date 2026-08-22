import SwiftUI
import SceneKit
import CoreMotion
import UIKit

/// Reported continuously (every physics step) while a die is being dragged toward a shelf — see
/// `DiceSceneView.onDieDragUpdate`. `fadeProgress` and `screenSize` exist so a host screen's own
/// flat 2D stand-in (needed once the die crosses into UI that's layered above the 3D scene, which
/// can never be occluded by that scene no matter how "close to the camera" its content gets) can
/// fade in and size itself to match the real 3D die's own smooth height-based crossfade, instead
/// of popping in at a fixed size the instant some threshold is crossed.
struct DieDragUpdate {
    let index: Int
    /// Where the (eased, lagging-behind-the-finger) 3D die currently projects to on screen —
    /// not the raw finger position, so a 2D stand-in drawn here lines up with where the fading 3D
    /// die visually is, not where the finger itself is.
    let screenPoint: CGPoint
    /// 0 when the die is still low enough to be fully 3D-rendered, 1 once it's fully faded to the
    /// 2D stand-in, eased continuously in between as the die rises — see `Coordinator.updateDraggedDie`.
    let fadeProgress: Double
    /// The 3D die's own current apparent on-screen size (points), so a 2D stand-in can match it
    /// rather than being drawn at a fixed, possibly mismatched size.
    let screenSize: CGFloat
}

/// A top-down felt dice table filling the whole view: the camera looks straight down at a flat
/// felt floor (world Y = up off the table), classic white/black dice rest and bounce inside an
/// invisible boundary sized to the view's own bounds, and tilting the phone slides them across
/// the felt rather than reorienting gravity in 3D — approximating a real dice tray you tilt in
/// your hands. `rollTrigger` (rather than diffing `results`) is the one unambiguous "throw the
/// dice now" signal; the actual outcome is decided by physics and reported back via `onSettled`.
struct DiceSceneView: UIViewRepresentable {
    /// The container's actual laid-out size, from the call site's own `GeometryReader` — passed
    /// in directly rather than measured off the created `SCNView`'s own `.bounds`. `.bounds` only
    /// becomes correct once Auto Layout has resolved the `.frame(width:height:)` constraint SwiftUI
    /// sets up from this same value, which happens on a later pass; `makeUIView` sets the view's
    /// frame from `containerSize` immediately instead, so sizing that depends on it (see
    /// `Coordinator.updateContainerIfNeeded`) is correct from the very first call, no waiting or
    /// placeholder-filtering required.
    let containerSize: CGSize
    let diceCount: Int
    let results: [Int]
    let rollTrigger: Int
    /// Indices into `results`/the dice array currently held — a held die is removed from the
    /// table entirely (hidden, frozen off-scene) rather than just frozen in place; the host screen
    /// is expected to be showing its own 2D representation of it (a shelf slot) while it's held.
    /// Empty by default, so the plain roll-N-dice game (no hold concept) is unaffected.
    
    let onSettled: ([Int]) -> Void
    /// Called when dice start moving significantly on their own — currently only from a phone
    /// fling, since a button-triggered throw already has the view model set its own rolling
    /// state before this view ever sees `rollTrigger` change.
    let onRollStarted: () -> Void
    /// When non-nil, a die can be picked up and dragged toward `shelfFrame`; releasing it there
    /// calls back with that die's index (the host screen is expected to add it to `heldIndices` in
    /// response — see that property's doc) instead of treating the drag as the normal
    /// free-roll/flick gesture every other touch gets. A touch that starts on empty felt, or on a
    /// die but never reaches the shelf, is unaffected — same free-roll gesture as the plain dice
    /// game. Leave nil for a screen with no hold concept at all (dragging a die does nothing
    /// special).
    var onDieTapped: ((_ index: Int, _ value: Int) -> Bool)? = nil
    /// Where the host screen's own shelf UI is, in this view's own coordinate space — releasing a
    /// dragged die inside this rect is what triggers `onDieDraggedToShelf`. Ignored (and dragging
    /// a die behaves like dragging anywhere else on the felt) when `onDieDraggedToShelf` is nil.
    var shelfFrame: CGRect = .zero
    /// Fires every physics step a die is being carried toward the shelf (see `DieDragUpdate`), and
    /// with nil the instant that stops (dropped, returned to the table, or the touch ends). The 3D
    /// die is still what's actually being dragged the whole time — this exists only so a host
    /// screen whose shelf UI sits *above* this view in its own layer stack (SwiftUI content
    /// painted after a `UIViewRepresentable` can never be occluded by that view's own 3D content,
    /// no matter how "close to the camera" the 3D content is) can draw its own flat stand-in for
    /// the die once it's carried into that UI's own screen region, instead of the die appearing to
    /// vanish underneath it.
    var onDieDragUpdate: ((DieDragUpdate?) -> Void)? = nil
    /// Gate checked right before any roll the scene starts on its own (phone fling, hold-to-roll,
    /// on-screen flick) actually begins. Defaults to always allowing — matching games with no such
    /// restriction (the plain Dice game, Cee-Lo). Yahtzee passes its own turn-state check here so
    /// a flick can't sneak in a roll past the 3-rolls-per-turn rule the Reroll button already
    /// enforces (button presses go through the view model's own `roll()` guard instead, so they
    /// don't need this — it only covers throws the scene initiates by itself).
    var canRoll: () -> Bool = { true }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView(frame: CGRect(origin: .zero, size: containerSize))
        scnView.scene = SCNScene()
        scnView.backgroundColor = .black
        scnView.allowsCameraControl = false
        scnView.antialiasingMode = .multisampling4X

        let coordinator = context.coordinator
        coordinator.onSettled = onSettled
        coordinator.onRollStarted = onRollStarted
        coordinator.onDieTapped = onDieTapped
        coordinator.shelfFrame = shelfFrame
        coordinator.onDieDragUpdate = onDieDragUpdate
        coordinator.canRoll = canRoll
        scnView.delegate = coordinator
        coordinator.setUpEnvironment(in: scnView)
        coordinator.setUpTouchTracking(on: scnView, enableDieDragToShelf: onDieTapped != nil)
        // `scnView`'s frame was already set from `containerSize` above (not left for Auto Layout
        // to resolve later), so this sees the real size immediately rather than a transient
        // placeholder.
        coordinator.updateContainerIfNeeded(scnView: scnView)
        coordinator.rebuild(count: diceCount, values: results)
        
        coordinator.lastRollTrigger = rollTrigger
        return scnView
    }

    func updateUIView(_ scnView: SCNView, context: Context) {
        // Kept in sync with the SwiftUI-computed size directly, same reasoning as `makeUIView` —
        // this is a no-op once Auto Layout independently converges on the same value, but removes
        // any dependency on that happening before sizing logic runs.
        if scnView.frame.size != containerSize {
            scnView.frame = CGRect(origin: .zero, size: containerSize)
        }
        let coordinator = context.coordinator
        coordinator.onSettled = onSettled
        coordinator.onRollStarted = onRollStarted
        coordinator.onDieTapped = onDieTapped
        coordinator.shelfFrame = shelfFrame
        coordinator.onDieDragUpdate = onDieDragUpdate
        coordinator.canRoll = canRoll
        coordinator.updateContainerIfNeeded(scnView: scnView)

        if coordinator.diceNodes.count != diceCount {
            coordinator.rebuild(count: diceCount, values: results)
            
            coordinator.lastRollTrigger = rollTrigger
            return
        }

        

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
        var onDieTapped: ((_ index: Int, _ value: Int) -> Bool)?
        /// Where the host's shelf UI is, in this view's own coordinate space — see
        /// `DiceSceneView.shelfFrame`.
        var shelfFrame: CGRect = .zero
        var onDieDragUpdate: ((DieDragUpdate?) -> Void)?
        var canRoll: () -> Bool = { true }
        private(set) var heldIndices: Set<Int> = []
        /// World-space position each currently-held (shelved) die is parked at while hidden —
        /// keyed by index so `updateHeldIndices` can tell a genuinely new hold apart from one it's
        /// already applied, and so a die being un-shelved has something to read before it's given
        /// a fresh on-table position. Far below the table on purpose (see `updateHeldIndices`).
        private static let shelvedParkPosition = SCNVector3(0, -500, 0)
        /// False when drag-to-shelf is enabled (see `setUpTouchTracking`) — a phone fling
        /// auto-triggering a full reroll would bypass the hold state and the host view model's
        /// rolls-remaining bookkeeping, so that path is only live for the free-roll dice toy.
        private var allowFlingRoll = true

        /// Downward acceleration. Real-Earth `9.8` reads as noticeably *weak* at this scene's
        /// scale (a die is 0.85 world units on a side vs. a real die's ~1.6cm — world units are
        /// far bigger than real-world meters here), which was letting throws hang in the air
        /// and travel much farther than a real toss would before gravity pulled them back down.
        /// Raised well past literal-Earth to compensate for that scale mismatch, not because
        /// "stronger gravity" was itself the goal — this is what actually reins in how high and
        /// how far an impulse-driven throw travels.
        private let gravityMagnitude: Float = 18
        private weak var scene: SCNScene?
        private var tableNode: SCNNode?
        /// The four invisible static wall colliders penning dice to the table — see `buildTable`
        /// for their base construction and `updateWallColliders` for why/how their *shape* (not
        /// just their existence) gets rebuilt as the camera moves.
        private var wallNodes: [SCNNode] = []
        /// Wall collider height — tall enough to contain a die at full held/dragged hover height
        /// (see `applyTouchAttraction`'s `liftHeight`) plus a throw's vertical hop, with real
        /// margin: a die tunneling through at flick speed would be far more jarring than the walls
        /// being taller than they strictly need to be.
        private static let wallHeight: Float = 40
        private static let wallThickness: Float = 2
        /// Camera position `wallNodes` was last shaped for — skips the reshape (and the raycasts
        /// it does) on frames where the camera hasn't actually moved, which is most frames once
        /// things settle or during a frozen drag.
        private var lastWallCameraPosition: SCNVector3?
        /// Half-width (X) and half-depth (Z) of the felt, and of the invisible walls penning dice
        /// to it — sized once, the first time real view bounds are known (see
        /// `updateContainerIfNeeded`), to `tableSizeFactor` × the resting camera's visible extent
        /// on that axis. That both matches the device's own aspect ratio (each axis is measured
        /// independently) and keeps the table just past the resting frame's edge rather than the
        /// old fixed 150-unit felt, which was many times larger than anything the camera would
        /// ever show. Fixed at launch, not re-measured on rotation — a rotation would need the
        /// walls (static physics bodies) rebuilt anyway, which isn't worth doing for a mid-session
        /// resize. Fallback values here (matching `restVisibleHalfWidth`/`restVisibleHalfDepth`'s
        /// own fallback × `tableSizeFactor`) only matter for the brief window before real bounds
        /// arrive, when `setUpEnvironment` builds a first-pass table.
        private var tableHalfWidth: Float = 3 * Coordinator.tableSizeFactor
        private var tableHalfDepth: Float = 3 * Coordinator.tableSizeFactor
        /// True once the table/walls have been sized from real view bounds — see `tableHalfWidth`.
        /// Guards `updateContainerIfNeeded` so that real sizing happens exactly once.
        private var tableSized = false
        /// How much farther the table's edge sits beyond the resting camera's own visible extent,
        /// on both axes. Also what caps `maxCameraHeight`: zooming out any further than this factor
        /// times `cameraHeight` would show past the table's edge, since visible extent scales
        /// linearly with camera height at a fixed field of view — the same reasoning
        /// `updateCameraFollow` uses to convert a required half-extent into a required height.
        private static let tableSizeFactor: Float = 2.0
        /// How much half-width/half-depth is visible at the camera's *resting* height, measured
        /// once by ray-casting the screen edges through the camera (see `updateContainerIfNeeded`)
        /// — the reference both the table's own size (`tableHalfWidth`/`tableHalfDepth`) and
        /// `updateCameraFollow`'s zoom scale from: visible extent scales linearly with camera
        /// height at a fixed field of view, so "the dice now need N times this much width"
        /// converts directly to "the camera needs N times its resting height."
        /// Measured on both screen axes independently (not just width) — the camera looks
        /// straight down, so screen-horizontal maps to world X and screen-vertical maps to world
        /// Z, and those two aren't necessarily equal once the view's aspect ratio isn't square.
        /// Framing every throw off `restVisibleHalfWidth` alone (the original approach) meant a
        /// spread that was wide along Z but narrow along X could still clip off the top/bottom of
        /// a portrait screen despite looking "small enough" by the single-axis math.
        private var restVisibleHalfWidth: Float = 3
        private var restVisibleHalfDepth: Float = 3
        /// Height of the camera above the table.
        private let cameraHeight: Float = 15
        /// The camera itself, kept directly (not looked up by name each frame) since
        /// `updateCameraFollow` needs to move it every physics step.
        private var cameraNode: SCNNode?
        /// Highest the follow camera is allowed to pull back to — set to exactly the height at
        /// which the visible extent equals the table's own edge (`cameraHeight * tableSizeFactor`,
        /// recomputed once the table is sized for real — see `buildTable`), so the camera can
        /// never zoom out past the table and show whatever's beyond it. Dice can't push this any
        /// further than that either now that walls contain them, but this clamp is the actual
        /// guarantee, not an incidental consequence of the walls.
        private var maxCameraHeight: Float = 15 * Coordinator.tableSizeFactor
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
        private static let cameraSpringStrength: Float = 60.0
        private static let cameraSpringDamping: Float = 20.0
        /// Used instead of `cameraSpringStrength`/`cameraSpringDamping` whenever the required
        /// frame is *growing* (see `updateCameraFollow`) — critically damped at this higher
        /// strength too (`damping = 2*sqrt(strength)`), so it still eases in with no
        /// overshoot/wobble, just converges in roughly a quarter second instead of most of a
        /// second. Fast enough that a die accelerating away right after a throw can't outrun it,
        /// without reading as an instant teleport the way actually snapping the position would.
        private static let cameraGrowSpringStrength: Float = 500.0
        private static let cameraGrowSpringDamping: Float = 45.0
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
        private static let maxGatherDuration: TimeInterval = 2.0
        /// Face values captured by `reportSettled`, held until gathering finishes — see
        /// `reportSettledValuesIfGatheringDone`.
        private var pendingSettledValues: [Int]?
        /// Faint glow plane on the felt underneath each currently-gathering die, keyed by that
        /// die's identity — one entry per die actively being pulled in, removed the moment that
        /// die arrives (or gathering is cancelled outright).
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
        /// nothing's touching the screen. Set from `handleTouch`. Only used as the "is a finger
        /// down" flag and for the table-level checks elsewhere in this file — the actual pull
        /// target used each physics step is `touchScreenPoint` re-projected onto each die's own
        /// current height (see didSimulatePhysicsAtTime), not this fixed table-height point.
        private var touchTarget: SCNVector3?
        /// Raw screen point of the current touch, or nil when nothing's touching the screen. Kept
        /// alongside `touchTarget` so each die can re-project it onto its *own* current height
        /// every physics step — with a perspective camera, the ray through a screen point spreads
        /// out with depth, so the point where that ray crosses the table is not where it crosses
        /// a plane up at a raised die's height. Reusing only the table-height point would pull a
        /// raised die toward where the finger would touch the table, not toward the finger itself.
        private var touchScreenPoint: CGPoint?
        /// The view passed to `setUpTouchTracking`, kept so didSimulatePhysicsAtTime can
        /// re-project `touchScreenPoint` per die without threading the view through the renderer
        /// delegate callback.
        private weak var trackedView: SCNView?
        /// When the current touch-and-hold began, or nil when nothing's touching the screen —
        /// used to trigger a roll after it's been held ~0.5s (see the hold-to-roll check in
        /// didSimulatePhysicsAtTime). Cancelled (set back to nil) the moment the touch moves past
        /// `tapMovementThreshold` — see `holdStartScreenPoint` below for why.
        private var touchHoldStartTime: Date?
        /// Screen point the current hold began at, used only to detect that the touch has become
        /// a drag so `touchHoldStartTime` can be cancelled. Without this, a deliberate drag that
        /// takes longer than 0.5s to release — completely normal for "drag the dice, then flick"
        /// — auto-fires hold-to-roll mid-drag, which applies no impulse of its own (see
        /// `beginRolling`'s nil-flickVelocity branch) and also sets `hasTriggeredHoldRoll`, which
        /// then suppresses the real gesture-based flick impulse at release (see `handleTouch`'s
        /// release case). The drag would visibly just drop instead of flinging, even though the
        /// finger swiped it convincingly right up to release.
        private var holdStartScreenPoint: CGPoint?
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
        /// Whether this screen wants drag-to-shelf layered onto the free-roll gesture — see
        /// `setUpTouchTracking`.
        private var enableDieDragToShelf = false
        /// Kill switch for the whole pick-up-and-carry-to-the-shelf gesture (position/rotation
        /// easing, height-based 2D crossfade, all of it) — turned off for now in favor of a plain
        /// tap-to-claim (see `touchedDieIndex` below) while that interaction gets sorted out. All
        /// the drag-pickup code stays in place; this is the one flag that decides whether
        /// `enableDieDragToShelf` mode uses it or falls back to tap-to-claim instead.
        private static let enableDragPickup = false
        /// Index of the die currently being carried toward the shelf, or nil when no such drag is
        /// in progress. Only ever set when `Self.enableDragPickup` is true. While set, this die is
        /// excluded from the normal free-roll/flick gesture and from `updateCameraFollow`'s
        /// framing (see both).
        private var draggedDieIndex: Int?
        /// Index of the die a touch landed on, while it's still ambiguous whether this will turn
        /// out to be a tap (claiming it — see `Self.enableDragPickup`) or a real drag/flick — nil
        /// once that's resolved either way (see `handleTouch`). Only ever set in
        /// `enableDieDragToShelf` mode, and only when `Self.enableDragPickup` is false.
        private var touchedDieIndex: Int?
        /// Screen point the current touch began at, used only to measure movement against
        /// `tapMovementThreshold` while `touchedDieIndex` is still ambiguous.
        private var touchStartScreenPoint: CGPoint?
        /// Raw screen point the touch is currently at, while `draggedDieIndex` is set — updated
        /// directly from `.changed`, but only ever *read* from `updateDraggedDie` (called each
        /// physics step), which is what actually eases the die's position/rotation/fade toward it
        /// rather than snapping straight to it.
        private var draggedDieScreenPoint: CGPoint?
        /// The orientation `updateDraggedDie` eases the dragged die's rotation toward, computed
        /// once at pickup (see `handleTouch`'s `.began`) rather than blind identity — identity
        /// rotation happens to already be square/level for this die model, but locking to it
        /// regardless of which face was showing at pickup would visibly spin the die a large,
        /// unnecessary amount to reach whichever face identity corresponds to. Using
        /// `DiceGeometry.eulerAngles(forValue:)` for whatever face is *already* closest to up
        /// instead gives the same flat, screen-square result — the exact convention every resting
        /// die on the table already uses — while only ever needing to correct the die's *tilt*,
        /// not spin it around to a different face.
        private var draggedDieTargetOrientation: SCNQuaternion?
        /// How far (0...1 per physics step) the dragged die's position/rotation close the gap to
        /// their targets each step — a plain frame-rate-tied exponential ease, not a physically
        /// modeled spring like the camera's, since this just needs to read as smooth/trailing
        /// rather than have any particular dynamical character.
        private static let dragFollowEase: Float = 0.25
        /// Deliberately much slower than `dragFollowEase` — see `updateDraggedDie` for why height
        /// needs its own, slower pace rather than sharing X/Z's.
        private static let dragFollowEaseY: Float = 0.05
        /// World-space height range the dragged die crossfades from fully-3D to fully-2D across
        /// (see `updateDraggedDie`) — a narrow band right at the top of the carry (full height is
        /// `restY + size * 11`, ~9.8), not a long fade across most of the lift. The 2D stand-in
        /// should stay fully invisible for basically the entire pick-up-and-carry motion and only
        /// appear once the die is essentially at full height, not partway through rising.
        private static let dragFadeStartHeight: Float = 9.3
        private static let dragFadeEndHeight: Float = 9.7
        /// How far (in points) a touch can move before it stops counting as a stationary hold —
        /// see `holdStartScreenPoint`.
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

        /// Refreshes `restVisibleHalfWidth`/`restVisibleHalfDepth` — the zoom-follow calibration
        /// reference — whenever the view's actual on-screen bounds change. The *first* time real
        /// (non-zero) bounds show up, this also does the one-time real sizing of the table/walls
        /// (see `tableSized`) — `setUpEnvironment` already built a rough fallback-sized table so
        /// there's something for dice to land on before bounds are known, but the real, correctly
        /// device-aspect-ratio'd table can only be built once these measurements are real.
        ///
        /// Trusting the *first* sighting here to already be final relies on `scnView`'s frame
        /// having been set directly from the call site's `GeometryReader`-measured `containerSize`
        /// (see `DiceSceneView.makeUIView`) rather than left for Auto Layout to resolve on its own
        /// — that's what makes `bounds` already correct on this very first call instead of a
        /// transient placeholder. Since this only ever runs once (`tableSized` latches
        /// permanently), sizing off a wrong intermediate bounds would otherwise bake in a wrong
        /// aspect ratio for the whole session.
        func updateContainerIfNeeded(scnView: SCNView) {
            let bounds = scnView.bounds
            guard bounds != lastBounds, bounds.width > 0, bounds.height > 0 else { return }
            lastBounds = bounds
            measureRestVisibleExtent(in: scnView)
            print(String(
                format: "[DiceTable] bounds=%.1fx%.1f (aspect %.4f) restVisibleHalf=(%.3f, %.3f) (aspect %.4f)",
                bounds.width, bounds.height, bounds.width / bounds.height,
                restVisibleHalfWidth, restVisibleHalfDepth, restVisibleHalfWidth / restVisibleHalfDepth
            ))

            if !tableSized {
                tableSized = true
                tableHalfWidth = restVisibleHalfWidth * Self.tableSizeFactor
                tableHalfDepth = restVisibleHalfDepth * Self.tableSizeFactor
                print(String(
                    format: "[DiceTable] SIZING LOCKED: tableHalf=(%.3f, %.3f) (aspect %.4f) tableSizeFactor=%.3f maxCameraHeight will be %.3f",
                    tableHalfWidth, tableHalfDepth, tableHalfWidth / tableHalfDepth,
                    Self.tableSizeFactor, cameraHeight * Self.tableSizeFactor
                ))
                buildTable()
            }
        }

        /// Exact, not approximated: `unprojectPoint` (via `pointOnPlane`) knows the real camera
        /// position, FOV, and orientation, so casting a ray through each screen edge and
        /// intersecting it with the table plane gives the true screen-edge extent. Both axes are
        /// measured independently since the camera's vertical FOV (set on `SCNCamera`) doesn't
        /// imply the same visible extent horizontally once the view isn't square.
        private func measureRestVisibleExtent(in scnView: SCNView) {
            let bounds = scnView.bounds
            guard bounds.width > 0, bounds.height > 0 else { return }
            let midX = CGFloat(bounds.midX)
            let midY = CGFloat(bounds.midY)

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

        /// A flat felt plane sized to `tableHalfWidth`/`tableHalfDepth`, ringed by four invisible
        /// static walls so dice can roll and slide freely but can never leave the table — no
        /// matter how the roll was triggered (button, phone shake, or a finger throw). Called once
        /// with fallback-sized dimensions from `setUpEnvironment` (before real view bounds are
        /// known, so there's something for dice to land on immediately), then once more for real
        /// from `updateContainerIfNeeded` once real bounds arrive — safe to call twice since it
        /// tears down and replaces any previous table/walls first.
        private func buildTable() {
            guard let scene = scene else { return }
            tableNode?.removeFromParentNode()
            for wall in wallNodes { wall.removeFromParentNode() }
            wallNodes.removeAll()

            // Rendered noticeably larger than the walled/landable area (`tableHalfWidth`/`Depth`,
            // still what the walls and `maxCameraHeight` are sized from — this is a purely visual
            // overscan). `maxCameraHeight` already caps the camera to exactly the landable area's
            // edge, so this margin should never be reachable through ordinary camera motion — it
            // exists purely so that if anything ever *does* momentarily show past that edge (a
            // one-frame overshoot, a transient during a resize), it continues the same felt
            // pattern instead of exposing bare black background, which would read as a bug rather
            // than "you're briefly seeing slightly past where dice can go."
            let floorVisualMargin: Float = 1.6
            let floorHalfWidth = tableHalfWidth * floorVisualMargin
            let floorHalfDepth = tableHalfDepth * floorVisualMargin

            let thickness: Float = 3.0
            let floorGeometry = SCNBox(
                width: CGFloat(floorHalfWidth * 2), height: CGFloat(thickness), length: CGFloat(floorHalfDepth * 2),
                chamferRadius: 0
            )
            let floorMaterial = SCNMaterial()
            floorMaterial.diffuse.contents = FeltTexture.image()
            floorMaterial.diffuse.wrapS = .repeat
            floorMaterial.diffuse.wrapT = .repeat
            // Roughly one tile per 1.5 world units on the longer axis, so the felt's texture reads
            // at a consistent density regardless of the table's actual (device-aspect-ratio'd) size.
            let tileSize: Float = 1.5
            let repeatsX = (floorHalfWidth * 2) / tileSize
            let repeatsZ = (floorHalfDepth * 2) / tileSize
            floorMaterial.diffuse.contentsTransform = SCNMatrix4MakeScale(repeatsX, repeatsZ, 1)
            floorMaterial.lightingModel = .lambert
            floorGeometry.materials = [floorMaterial]
            let floorNode = SCNNode(geometry: floorGeometry)
            floorNode.position = SCNVector3(0, -thickness / 2, 0)
            let floorBody = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: floorGeometry, options: nil))
            floorBody.restitution = 0.35
            // Raised alongside the die's own `friction` (see `DiceGeometry.makeNode`) — SceneKit
            // combines both surfaces' friction into the actual contact value, so both sides went up
            // together to make dice grip the felt harder and slide to a stop sooner.
            floorBody.friction = 0.85
            floorNode.physicsBody = floorBody

            scene.rootNode.addChildNode(floorNode)
            tableNode = floorNode

            // The camera must never be able to zoom out past the point where its visible extent
            // exceeds the table's own edge — see `maxCameraHeight`'s doc. Recomputed here (not
            // just left at its fallback) since `tableHalfWidth`/`Depth` may have just changed to
            // their real, device-aspect-ratio'd values.
            maxCameraHeight = cameraHeight * Self.tableSizeFactor

            lastWallCameraPosition = nil // force a reshape against the new table size
            updateWallColliders()
        }

        /// Rebuilds the four invisible wall colliders so that, from the camera's *current*
        /// position, each one's *top* edge projects onto the exact same screen pixels as its
        /// *base* edge (the true table boundary at y = 0) — not a plain vertical wall. A held or
        /// dragged die spends most of its time well off the table (see `applyTouchAttraction`'s
        /// `liftHeight`, up near this wall's own height), and with a perspective camera a fixed
        /// vertical wall's collision surface at height doesn't visually line up with the table
        /// edge you actually see: a point closer to the camera needs *less* horizontal offset to
        /// reach the same screen position than a point at table level does, so a plain vertical
        /// wall's true collision boundary, up near a held die's height, would visually sit well
        /// outside the rendered felt edge — the die would seem to hit an invisible barrier before
        /// (or after) it visually reaches the table's edge on screen, depending on camera angle.
        /// Tilting the wall's top inward, toward the camera's own axis, by exactly the amount that
        /// cancels that out makes the collision boundary track the visible table edge at every
        /// height, not just at y = 0.
        ///
        /// "Exactly the right amount" is found by raycasting, not a hand-derived formula: for
        /// several sample points along each edge's true base line, project the base point to its
        /// screen position (`SCNView.projectPoint`), then cast that *same screen point* back out
        /// to where it crosses the wall's full height (`pointOnPlane`, the same screen-to-world
        /// raycast `updateContainerIfNeeded` already trusts for exact camera math elsewhere in this
        /// file). That result is, by construction, a point on the same camera ray as the base
        /// point — i.e. the point that visually coincides with it from wherever the camera
        /// currently is. Multiple samples per edge (not just the two corners) verify the shape
        /// tracks correctly along the whole wall rather than just assuming the relationship is
        /// linear between the ends and never checking.
        ///
        /// Rebuilt (new nodes, new physics bodies) whenever the camera has moved since the last
        /// build — a die held near a wall while the camera is mid-pan/zoom will collide against a
        /// collider shaped for a slightly stale camera position for at most one physics step,
        /// which is not perceptible.
        private func updateWallColliders() {
            guard let scene, let view = trackedView, let cameraNode else { return }

            let camPos = cameraNode.position
            if let last = lastWallCameraPosition,
               abs(last.x - camPos.x) < 0.001, abs(last.y - camPos.y) < 0.001, abs(last.z - camPos.z) < 0.001 {
                return
            }
            lastWallCameraPosition = camPos

            for wall in wallNodes { wall.removeFromParentNode() }
            wallNodes.removeAll()

            // Raycasts a table-level (y = 0) point straight up along the camera ray that passes
            // through it, returning where that ray crosses `Self.wallHeight` — see the function
            // doc above for why this is exactly the point that visually coincides with `base`.
            func raycastToWallTop(_ base: SCNVector3) -> SCNVector3 {
                let screen = view.projectPoint(base)
                return pointOnPlane(
                    forScreenPoint: CGPoint(x: CGFloat(screen.x), y: CGFloat(screen.y)),
                    atHeight: Self.wallHeight, in: view
                )
            }

            let sampleCount = 5
            // `a`/`b` are the wall's true inner-face base corners (already extended into the
            // corners by `Self.wallThickness` where needed, matching the old fixed-wall layout so
            // the four walls still close without gaps); `outward` is the unit direction (in the
            // XZ plane) the wall's thickness extends toward, away from the table's center.
            func buildWall(from a: SCNVector3, to b: SCNVector3, outward: SCNVector3) {
                let thicknessOffset = SCNVector3(outward.x * Self.wallThickness, 0, outward.z * Self.wallThickness)
                var innerBase: [SCNVector3] = []
                var outerBase: [SCNVector3] = []
                var innerTop: [SCNVector3] = []
                var outerTop: [SCNVector3] = []
                for i in 0..<sampleCount {
                    let f = Float(i) / Float(sampleCount - 1)
                    let base = SCNVector3(a.x + (b.x - a.x) * f, 0, a.z + (b.z - a.z) * f)
                    let outer = SCNVector3(base.x + thicknessOffset.x, 0, base.z + thicknessOffset.z)
                    innerBase.append(base)
                    outerBase.append(outer)
                    innerTop.append(raycastToWallTop(base))
                    outerTop.append(raycastToWallTop(outer))
                }

                // Two rows of quads (inner face and outer face), plus end caps and a top/bottom
                // cap at each segment, built as a strip of small convex-hull segments — each
                // segment (a "slice" of the wall between two consecutive samples) is its own solid
                // 8-vertex shape, since a single hull across a curved (raycasted) ribbon could
                // otherwise cut corners inward through where a die is actually meant to be
                // contained.
                for i in 0..<(sampleCount - 1) {
                    let vertices = [
                        innerBase[i], outerBase[i], innerBase[i + 1], outerBase[i + 1],
                        innerTop[i], outerTop[i], innerTop[i + 1], outerTop[i + 1],
                    ]
                    let shape = makeHullPhysicsShape(vertices: vertices)
                    let node = SCNNode()
                    let body = SCNPhysicsBody(type: .static, shape: shape)
                    body.restitution = 0.3
                    body.friction = 0.6
                    node.physicsBody = body
                    scene.rootNode.addChildNode(node)
                    wallNodes.append(node)
                }
            }

            // Corners extended by half the wall thickness so adjoining walls close without a gap
            // at each corner, same as the old fixed-wall layout.
            let m = Self.wallThickness / 2
            buildWall(
                from: SCNVector3(-tableHalfWidth - m, 0, -tableHalfDepth),
                to: SCNVector3(tableHalfWidth + m, 0, -tableHalfDepth),
                outward: SCNVector3(0, 0, -1)
            )
            buildWall(
                from: SCNVector3(-tableHalfWidth - m, 0, tableHalfDepth),
                to: SCNVector3(tableHalfWidth + m, 0, tableHalfDepth),
                outward: SCNVector3(0, 0, 1)
            )
            buildWall(
                from: SCNVector3(-tableHalfWidth, 0, -tableHalfDepth - m),
                to: SCNVector3(-tableHalfWidth, 0, tableHalfDepth + m),
                outward: SCNVector3(-1, 0, 0)
            )
            buildWall(
                from: SCNVector3(tableHalfWidth, 0, -tableHalfDepth - m),
                to: SCNVector3(tableHalfWidth, 0, tableHalfDepth + m),
                outward: SCNVector3(1, 0, 0)
            )
        }

        /// Builds a convex-hull `SCNPhysicsShape` from a raw list of vertices — no faces need to
        /// be authored correctly (the hull is derived purely from vertex positions), so the
        /// element just needs to be *some* valid triangle list referencing every vertex; a
        /// triangle fan off the first vertex is enough. Nothing here is ever rendered (`wallNodes`
        /// carry a physics body but no geometry), so face winding/normals don't matter either.
        private func makeHullPhysicsShape(vertices: [SCNVector3]) -> SCNPhysicsShape {
            let source = SCNGeometrySource(vertices: vertices)
            var indices: [Int32] = []
            for i in 1..<(vertices.count - 1) {
                indices.append(contentsOf: [0, Int32(i), Int32(i + 1)])
            }
            let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            let geometry = SCNGeometry(sources: [source], elements: [element])
            return SCNPhysicsShape(geometry: geometry, options: [.type: SCNPhysicsShape.ShapeType.convexHull])
        }

        // MARK: - Dice

        func rebuild(count: Int, values: [Int]) {
            guard let scene = scene else { return }
            for node in diceNodes { node.removeFromParentNode() }
            diceNodes.removeAll()
            recentSpeed.removeAll()
            shakeAxes.removeAll()
            activeContacts.removeAll()
            heldIndices.removeAll()

            let dieSize = DiceGeometry.size
            let restY = Float(dieSize) / 2 + 0.05

            // Laid out at the table's center in the same pattern as that count's own pip face
            // (e.g. 5 dice arranged like the five-pips face: four corners plus a center one)
            // rather than an arbitrary ring — reads immediately as "5 dice" the way a die's own
            // face does, and every dice game in this app rolls 1-6 dice, so every count has a
            // real pip pattern to borrow. All resting flat on the felt, not stacked in a vertical
            // pile, which looked odd and made them tumble off each other the instant physics
            // kicked in.
            let spacing = Float(dieSize) * 1.6
            let positions = Self.pipLayoutPositions(for: count).map {
                SCNVector3($0.x * spacing, restY, $0.z * spacing)
            }

            for i in 0..<count {
                // Classic table dice: white body, black pips — a fixed look independent of the
                // app's per-game accent palette.
                let node = DiceGeometry.makeNode(faceColor: .white, pipColor: .black)
                node.position = i < positions.count ? positions[i] : SCNVector3(0, restY, 0)

                let value = i < values.count ? values[i] : 1
                node.eulerAngles = DiceGeometry.eulerAngles(forValue: value)

                scene.rootNode.addChildNode(node)
                diceNodes.append(node)
            }
        }

        /// Grid positions (in units of `spacing`, X/Z only) matching a standard die's own pip
        /// arrangement for face values 1–6 — the same layout used for `count` dice resting on the
        /// table. Falls back to a plain ring for any count outside that range (no dice game in
        /// this app currently rolls more than 6, but nothing here requires exactly six).
        private static func pipLayoutPositions(for count: Int) -> [(x: Float, z: Float)] {
            switch count {
            case 0: return []
            case 1: return [(0, 0)]
            case 2: return [(-1, -1), (1, 1)]
            case 3: return [(-1, -1), (0, 0), (1, 1)]
            case 4: return [(-1, -1), (1, -1), (-1, 1), (1, 1)]
            case 5: return [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)]
            case 6: return [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)]
            default:
                let angleStep = (2 * Float.pi) / Float(count)
                return (0..<count).map { i in
                    let angle = angleStep * Float(i)
                    return (cos(angle), sin(angle))
                }
            }
        }

        /// Applies (or clears) a per-die shelve: a shelved die is hidden and parked far below the
        /// table (`shelvedParkPosition`), kinematic so gravity/collisions leave it alone entirely
        /// — the host screen is expected to be showing its own 2D representation of it (a shelf
        /// slot) while this is true. Un-shelving reverses that: un-hidden, dropped back onto the
        /// table at a small random offset from center (so returning several dice at once doesn't
        /// spawn them exactly on top of each other — physics settles any remaining overlap same as
        /// a fresh roll does) and handed back to normal dynamic physics. A no-op for indices whose
        /// held state hasn't actually changed, so this is cheap to call unconditionally every
        /// `updateUIView`.
        func updateHeldIndices(_ indices: Set<Int>) {
            guard indices != heldIndices else { return }
            for i in 0..<diceNodes.count {
                let shouldBeHeld = indices.contains(i)
                guard shouldBeHeld != heldIndices.contains(i) else { continue }
                let node = diceNodes[i]
                guard let body = node.physicsBody else { continue }
                body.velocity = SCNVector3(0, 0, 0)
                body.angularVelocity = SCNVector4(0, 0, 0, 0)
                if shouldBeHeld {
                    body.type = .kinematic
                    node.isHidden = true
                    node.position = Self.shelvedParkPosition
                } else {
                    let restY = Float(DiceGeometry.size) / 2 + 0.05
                    node.position = SCNVector3(Float.random(in: -0.6...0.6), restY, Float.random(in: -0.6...0.6))
                    node.isHidden = false
                    // Reset explicitly — a die that reaches the shelf gets faded to opacity 0 by
                    // `updateDraggedDie` on the way there (see its crossfade), and nothing else
                    // ever set it back. Without this, a die returned to the table stayed invisible
                    // (opacity 0, just no longer hidden) until dragged all the way to full height
                    // again, at which point the "fade" would have nothing to fade *from* — every
                    // drag after a die's first shelve/return cycle looked like the animation
                    // simply wasn't happening.
                    node.opacity = 1
                    body.type = .dynamic
                }
            }
            heldIndices = indices
        }

        // MARK: - Throwing

        /// Below this release speed (world units/sec), a drag release doesn't count as a flick
        /// — same as before this feature existed, lifting your finger just drops the dice where
        /// they are rather than throwing them.
        private static let flickSpeedThreshold: Float = 0
        /// Clamp on the release speed actually used to scale the throw, so a single noisy/huge
        /// instantaneous sample (touch events don't arrive at a perfectly even rate) can't spike
        /// the impulse into something absurd — same reasoning as the distance cap in
        /// `applyTouchAttraction`. This is the actual ceiling on throw strength: raising
        /// `flickImpulseScale` no longer pushes a maxed-out flick any harder once `speed` is
        /// already pinned at this value. Halved again (12 → 6) — still just the ceiling, not
        /// `flickBaseStrength`/`flickImpulseScale` (the "how hard does a flick feel as you swipe
        /// harder" ramp, left alone since that scaling itself reads right).
        private static let maxFlickSpeed: Float = 15.0
        /// A flick clearing the threshold at all should already read as a deliberate throw, not
        /// a marginal bump over the default toss — this is added on top of the speed-scaled
        /// term below, not instead of it. Raised (4.0 → 6.0) alongside `maxFlickSpeed` — gravity
        /// and the lighter die mass (see `DiceGeometry.makeNode`) are both doing more of the work
        /// of keeping throws grounded now, so the impulse itself can go back up.
        ///
        ///
        private static let flickBaseStrength: Float = 0.5
        
        /// World-units-of-impulse per (world-unit/sec) of measured release speed, on top of the
        /// base above — tuned so a realistic fast on-screen flick still reads as clearly more
        /// deliberate than the default toss, without the max-speed case (`maxFlickSpeed`) alone
        /// producing an ejector-seat impulse.
        private static let flickImpulseScale: Float = 0.2
        
        /// How much of a die's spin axis comes from "rolling forward" along the flick direction
        /// vs. a fully random axis — see `rollAxis` in `applyThrowImpulses`. 1 would look like a
        /// wheel rolling in a dead-straight line (too mechanical for a tumbling die); 0 is the old
        /// fully-random tumble, which reads as disconnected from where the flick actually sent the
        /// dice. This blends toward "rolling," not fully committing to it.
        ///
        private static let rollAxisWeight: Float = 0.9
        /// Normalized XZ direction of the flick currently in flight, or nil when the last throw
        /// wasn't a flick (button/hold-to-roll tosses have no gesture direction to preserve).
        /// Read every physics step by the drift-assist below.
        private var flickDirection: SCNVector3?
        
        /// How long after a flick the drift-assist keeps nudging dice along `flickDirection` —
        /// short enough to only counteract the first wave of die-die collisions right off the
        /// impulse, not long enough to fight the dice's own bouncing/settling afterward.
        private var flickAssistUntil: Date?
        private static let flickAssistDuration: TimeInterval = 0.5
        
        /// Constant force (not scaled by speed) along the flick direction — enough to keep the
        /// overall throw reading as "moving toward where it was flicked" through a collision or
        /// two, without being strong enough to visibly override the physics (dice still bounce,
        /// spread, and deflect off each other same as always).
        private static let flickAssistStrength: Float = 3.5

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
                if rawSpeed != 0 {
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
                // Undoes the flat-only lock a die dropped back from the shelf drag gets (see
                // `handleTouch`'s release case) — a real throw should always tumble freely,
                // regardless of what this die was doing right before it.
                body.angularVelocityFactor = SCNVector3(1, 1, 1)

                let impulse: SCNVector3
                let torqueAxis: SCNVector3
                let torqueMagnitude: Float
                if let flickVelocity {
                    let rawSpeed = sqrt(flickVelocity.x * flickVelocity.x + flickVelocity.z * flickVelocity.z)
                    
//                    if rawSpeed > Self.maxFlickSpeed {
//                        print("MAXED SPEED")
//                    }
//                    
//                    print(rawSpeed)
//                    let speed = min(rawSpeed, Self.maxFlickSpeed)
                    let dirX = rawSpeed != 0 ? flickVelocity.x / rawSpeed : 0
                    let dirZ = rawSpeed != 0 ? flickVelocity.z / rawSpeed : 0
                    
                    // Direction normalized then re-scaled by strength (rather than scaling the
                    // raw velocity components directly) so the base-strength floor applies
                    // consistently regardless of the flick's angle — a diagonal flick's X/Z
                    // components are individually smaller than a straight one of the same speed,
                    // and scaling the raw components would let that shrink the floor away.
                    let rawStrength = Self.flickBaseStrength + rawSpeed * Self.flickImpulseScale
                    let strength = min(rawStrength, Self.maxFlickSpeed)
                    
                    if strength < rawStrength {
                        print("MAXED STRENGTH")
                    }
                    print("\(rawStrength)")
                    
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
                
                body.angularVelocity = .init(0, 0, 0, 0)
                print("AV: Zeroed")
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
            // Shelved dice are kinematic and never move on their own, so they trivially count as
            // settled rather than being asked of `isResting` — a kinematic body's resting state
            // isn't a meaningful physics answer the way it is for a dynamic one, and without this
            // a single held die could stall every settle check behind the `elapsed > 4.0` fallback
            // below instead of resolving as soon as the dice that are actually rolling stop.
            let allSlow = diceNodes.enumerated().allSatisfy { index, node in
                guard !heldIndices.contains(index) else { return true }
                guard let body = node.physicsBody else { return true }
                return body.isResting
                //Does the above simplification work?
//                let onFloor = abs(node.presentation.position.y - restY) < 0.15
//                let notTumbling = abs(body.angularVelocity.w) < 0.15
//                return onFloor && notTumbling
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
            // Locked in now — everything from here on (gathering) only translates dice across the
            // felt, never re-orients them, so what's captured here can't go stale while gathering
            // runs. Held back from `onSettled` until gathering actually finishes (see
            // `pendingSettledValues`/`reportSettledValuesIfGatheringDone`) rather than reported
            // immediately, so the host doesn't see/score a result while dice are still visibly
            // sliding back into a cluster on screen.
            pendingSettledValues = diceNodes.map { DiceGeometry.topValue(for: $0, gravity: SCNVector3(0, -gravityMagnitude, 0)) }
            beginGathering()
            // Most rolls don't actually need to gather anything (already within the resting
            // spread, or a lone die) — `beginGathering` leaves `gatherTargets` empty in that case,
            // so there's nothing to wait for and this reports immediately rather than never firing.
            reportSettledValuesIfGatheringDone()
        }

        /// Fires `onSettled` with whatever `reportSettled` captured, but only once gathering has
        /// actually finished (`gatherTargets` empty) — called from both places that can make that
        /// become true: the natural per-die-arrival path and the gather timeout, in
        /// `didSimulatePhysicsAtTime`. A no-op if gathering is still in progress, or if there's
        /// nothing pending (already fired, or a new roll's own `reportSettled` overwrote this
        /// before the previous gather it belonged to ever finished — in which case that old value
        /// is simply superseded, not reported late).
        private func reportSettledValuesIfGatheringDone() {
            guard gatherTargets.isEmpty, let values = pendingSettledValues else { return }
            pendingSettledValues = nil
            onSettled?(values)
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
            guard diceNodes.count > 1, let cameraNode else { return }

            // Gathers around where the camera is actually pointed (its own X/Z pan position), not
            // the dice's own statistical centroid — after a wide scatter, "the average of where
            // they landed" isn't necessarily anywhere near screen center once the camera's zoomed
            // back in, so re-clustering around it could leave the whole group sitting off to one
            // side. The camera position is exactly what `updateCameraFollow` has already been
            // panning toward this whole time, so gathering here is what actually recenters the
            // dice on screen instead of just tightening their own spread wherever that happened to be.
            let centroidX = cameraNode.position.x
            let centroidZ = cameraNode.position.z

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
//                lightImpact.prepare()
//                let generator = lightImpact
//                DispatchQueue.main.async {
//                    generator.impactOccurred()
//                }
            }
            gatherStartTime = gatherTargets.isEmpty ? nil : Date()
        }

        private func cancelGathering() {
            gatherTargets.removeAll()
            gatherStartTime = nil
            for node in glowNodes.values { node.removeFromParentNode() }
            glowNodes.removeAll()
        }

        /// Faint blue pool of light on the felt directly beneath a gathering die — parented to the
        /// scene, not the die itself, so it stays flat regardless of the die's own settled
        /// rotation. Starts small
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
            glowNode.opacity = 0.95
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
            let liftHeight = restY + Float(DiceGeometry.size) * 2.2
            let liftStrength: Float = 12.0
            let liftDamping: Float = 3.0 // ~critical for this strength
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
                        
                        let restY = Float(DiceGeometry.size) / 2 + 0.05
                        let liftHeight = restY + Float(DiceGeometry.size) * 2
                        
                        let fling = SCNVector3(dirX * accelMagnitude * flingScale, liftHeight, dirZ * accelMagnitude * flingScale)
                        body.velocity = SCNVector3(0, 0, 0)
                        body.angularVelocity = SCNVector4(0, 0, 0, 0)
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
        /// drag-to-shelf mode, before any impulse is applied — this check runs before this function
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
        /// `enableDieDragToShelf` layers drag-to-shelf onto the same gesture rather than replacing
        /// it: a touch that starts directly on a die immediately picks that die up (see
        /// `draggedDieIndex`) instead of starting the normal whole-tray drag/shake/flick — it
        /// follows the finger on its own (see `.changed` below) and, on release, either joins the
        /// shelf (inside `shelfFrame`) or drops back onto the table exactly where it was let go.
        /// Games with no hold concept (`onDieDraggedToShelf == nil`) never enter that state, so
        /// this is a pure addition for them, not a behavior change.
        func setUpTouchTracking(on scnView: SCNView, enableDieDragToShelf: Bool) {
            self.enableDieDragToShelf = enableDieDragToShelf
            trackedView = scnView
            allowFlingRoll = !enableDieDragToShelf
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleTouch(_:)))
            recognizer.minimumPressDuration = 0
            recognizer.allowableMovement = .greatestFiniteMagnitude
            scnView.addGestureRecognizer(recognizer)
        }

        @objc private func handleTouch(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            switch recognizer.state {
            case .began:
                guard canRoll() else { return }
                cancelGathering()
                flickDirection = nil
                flickAssistUntil = nil
                hasTriggeredHoldRoll = false
                let point = recognizer.location(in: view)
                let worldPoint = pointOnPlane(forScreenPoint: point, atHeight: 0, in: view)

                if enableDieDragToShelf, let hitNode = view.hitTest(point, options: nil).first?.node,
                   let index = diceNodes.firstIndex(of: hitNode) {
                    if Self.enableDragPickup {
                        // Picked up immediately — no tap/drag ambiguity to resolve, since a plain
                        // tap has no meaning in this mode. Frozen (kinematic) so physics doesn't
                        // fight the direct position sets in `.changed`. Excluded from the
                        // whole-tray gesture entirely: touchTarget/touchHoldStartTime stay nil, so
                        // none of the attraction/hold-to-roll/flick machinery below ever sees this
                        // touch.
                        draggedDieIndex = index
                        draggedDieScreenPoint = point
                        // Whichever face is already closest to up at the moment of pickup — see
                        // `draggedDieTargetOrientation`'s doc for why this (not identity) is the
                        // rotation target.
                        let displayedValue = DiceGeometry.topValue(for: diceNodes[index], gravity: SCNVector3(0, -gravityMagnitude, 0))
                        draggedDieTargetOrientation = Self.quaternion(forEulerAngles: DiceGeometry.eulerAngles(forValue: displayedValue))
                        if let body = diceNodes[index].physicsBody {
                            body.velocity = SCNVector3(0, 0, 0)
                            body.angularVelocity = SCNVector4(0, 0, 0, 0)
                            body.type = .kinematic
                        }
                        touchTarget = nil
                        touchHoldStartTime = nil
                        holdStartScreenPoint = nil
                    } else {
                        // Drag-pickup disabled for now (see `Self.enableDragPickup`) — a touch
                        // starting on a die is ambiguous instead: a plain tap claims it (see the
                        // release case below), while moving past `tapMovementThreshold` cancels
                        // that and falls through to the same whole-tray drag/flick every other
                        // touch gets, same as the old tap-to-hold behavior this replaced.
                        draggedDieIndex = nil
                        touchedDieIndex = index
                        touchStartScreenPoint = point
                        touchTarget = nil
                        touchHoldStartTime = nil
                        holdStartScreenPoint = nil
                    }
                } else {
                    draggedDieIndex = nil
                    touchedDieIndex = nil
                    touchStartScreenPoint = nil
                    touchTarget = worldPoint
                    touchScreenPoint = point
                    touchHoldStartTime = Date()
                    holdStartScreenPoint = point
                }
                lastDragWorldPosition = worldPoint
                lastDragTime = Date()
                dragVelocity = SCNVector3(0, 0, 0)
                peakDragSpeed = 0
                peakDragVelocity = SCNVector3(0, 0, 0)
            case .changed:
                let point = recognizer.location(in: view)
                guard hasTriggeredHoldRoll else { return }
                if draggedDieIndex != nil {
                    // Just records where the finger actually is right now — the die's own
                    // position/rotation/fade are eased toward this every physics step instead
                    // (see `updateDraggedDie`), so this can't be updated any faster than the touch
                    // events themselves arrive without the easing there smoothing over it anyway.
                    draggedDieScreenPoint = point
                    return
                }
                let worldPoint = pointOnPlane(forScreenPoint: point, atHeight: 0, in: view)
                if let startPoint = touchStartScreenPoint {
                    let dx = point.x - startPoint.x
                    let dy = point.y - startPoint.y
                    if sqrt(dx * dx + dy * dy) > Self.tapMovementThreshold {
                        // Moved enough to stop being a candidate tap — becomes a normal drag from
                        // here, same as a touch that started on empty felt. Still ambiguous
                        // (hasn't moved enough yet): touchTarget stays nil, so the whole-tray
                        // attraction/drag doesn't engage while this might still turn out to be a
                        // plain tap-to-claim.
                        touchedDieIndex = nil
                        touchStartScreenPoint = nil
                        touchTarget = worldPoint
                        touchScreenPoint = point
                    }
                } else {
                    touchTarget = worldPoint
                    touchScreenPoint = point
                }
                if touchHoldStartTime != nil, let holdStart = holdStartScreenPoint {
                    let hdx = point.x - holdStart.x
                    let hdy = point.y - holdStart.y
                    if sqrt(hdx * hdx + hdy * hdy) > Self.tapMovementThreshold {
                        // Now unambiguously a drag, not a stationary hold — the 0.5s hold-to-roll
                        // timer must not fire for this touch (see `holdStartScreenPoint`'s doc).
                        touchHoldStartTime = nil
                    }
                }
                updateDragVelocity(to: worldPoint)
            default:
                if let index = draggedDieIndex {
                    let point = recognizer.location(in: view)
//                    if shelfFrame.contains(point) {
//                        onDieDraggedToShelf?(index)
                        // Left kinematic and wherever it was let go — the host is expected to add
                        // this index to `heldIndices` in response, which is what actually hides it
                        // and parks it off-table (see `updateHeldIndices`). If the host doesn't
                        // (no callback wired, or it chose not to), the die is still visible right
                        // where it was dropped rather than vanishing on its own.
                    if let body = diceNodes[index].physicsBody {
                        // Not dropped in the shelf — hand it back to physics from wherever it
                        // currently is; gravity/friction settle it onto the felt from there same
                        // as any other die. Opacity snaps back immediately rather than easing back
                        // in — a die released mid-fade is about to be visibly falling/settling
                        // under gravity, which reads as far more noticeable than a one-frame
                        // opacity pop, so easing this specific transition wouldn't be worth it.
                        diceNodes[index].opacity = 1
                        // Locked to only ever rotate around the vertical axis while it settles —
                        // it was just straightened out to level while carried (see
                        // `updateDraggedDie`), so letting it freely tip/tumble back onto some
                        // other face right after would undo that and look like it fell over by
                        // accident rather than being deliberately set back down flat. It can still
                        // slide and spin flat, just not tip. Reset to unrestricted the next time
                        // this die is actually thrown (see `applyThrowImpulses`), so a normal roll
                        // afterward tumbles freely as usual.
                        body.angularVelocityFactor = SCNVector3(0, 1, 0)
                        // Explicitly zeroed rather than trusting whatever was already on the body
                        // — while kinematic, this die's orientation was being set directly every
                        // frame (see `updateDraggedDie`), and switching a kinematic body back to
                        // dynamic can carry over an angular velocity SceneKit infers from that
                        // recent transform history rather than actually being zero, which is what
                        // was making it spin hard immediately on drop even with the axis lock above
                        // only bounding *which* axis, not how fast.
                        body.velocity = SCNVector3(0, 0, 0)
                        body.angularVelocity = SCNVector4(0, 0, 0, 0)
                        body.type = .dynamic
                    }
                    draggedDieIndex = nil
                    draggedDieScreenPoint = nil
                    draggedDieTargetOrientation = nil
                    onDieDragUpdate?(nil)
                } else if let index = touchedDieIndex {
                    // Released without moving past the threshold — a plain tap, claiming this die
                    // (see `Self.enableDragPickup`'s doc: drag-pickup is disabled for now, so a tap
                    // is the only way to claim one). Same callback the drag-pickup path used to
                    // drop a die in the shelf, just triggered by a tap instead — the host reacts
                    // identically either way (adds the index to `heldIndices`, which is what
                    // actually hides this die and shows its 2D face in the shelf).
                    
//                    diceNodes.map { DiceGeometry.topValue(for: $0, gravity: SCNVector3(0, -gravityMagnitude, 0)) }
//                    onDieDraggedToShelf?(index)
                    
                    let node = diceNodes[index]
                    
                    let topValue = DiceGeometry.topValue(
                        for: node,
                        gravity: .init(0, -gravityMagnitude, 0)
                    )
                    
                    let remove = onDieTapped?(index, topValue)
                    if remove ?? false {
                        node.removeFromParentNode()
                    }
                    ///
                } else {
                    // A release fast enough to count as a flick hands its peak measured velocity
                    // to the throw — see `applyThrowImpulses` — instead of just dropping the dice
                    // where they were pulled to, which is what a slow release still does. Skipped
                    // if hold-to-roll already claimed this touch (see the 0.5s timer in
                    // didSimulatePhysicsAtTime): that path is already mid-roll by the time the
                    // finger lifts, so this shouldn't fire a second one on top of it.
                    beginRolling(flickVelocity: dragVelocity)
                    hasTriggeredHoldRoll = false
                }
                touchedDieIndex = nil
                touchStartScreenPoint = nil
                touchTarget = nil
                touchScreenPoint = nil
                touchHoldStartTime = nil
                holdStartScreenPoint = nil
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
            let liftHeight = restY + Float(DiceGeometry.size) * 11.0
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

        // MARK: - Drag-to-shelf

        /// Eases the currently-dragged die's position and rotation toward the finger every physics
        /// step (a plain exponential ease — see `Self.dragFollowEase` — not a snap straight to the
        /// target), straightens its rotation to level while it's being carried, and crossfades it
        /// out (via `node.opacity`) as it rises through `Self.dragFadeStartHeight`...`dragFadeEndHeight`,
        /// reporting that same fade progress — and the die's live screen position/size — via
        /// `onDieDragUpdate` so a host screen can fade in its own flat 2D stand-in in lockstep
        /// rather than swapping it in abruptly. See `DieDragUpdate`'s doc for why that stand-in is
        /// needed at all. A no-op whenever no die is currently being dragged.
        private func updateDraggedDie() {
            guard let index = draggedDieIndex, let point = draggedDieScreenPoint, let view = trackedView else { return }
            let node = diceNodes[index]

            let restY = Float(DiceGeometry.size) / 2 + 0.05
            let liftHeight = restY + Float(DiceGeometry.size) * 11.0
            let target = pointOnPlane(forScreenPoint: point, atHeight: liftHeight, in: view)

            // Height eases in on its own, much slower rate than X/Z — X/Z uses `dragFollowEase`
            // (fast, so it tracks the finger closely), but height's target is a fixed constant
            // (`liftHeight`) the instant a die is picked up, regardless of where the finger is. At
            // the same fast ease rate it would reach nearly full height within a couple of physics
            // steps no matter how far from the shelf the finger still was — which meant the
            // crossfade below (driven by height) had already finished before the drag had gone
            // anywhere, reading as "doesn't fade in" and "already huge" rather than a gradual lift.
            // This slow-rises-on-pickup pacing is what actually gives the fade something to fade
            // across.
            let current = node.position
            node.position = SCNVector3(
                current.x + (target.x - current.x) * Self.dragFollowEase,
                current.y + (target.y - current.y) * Self.dragFollowEaseY,
                current.z + (target.z - current.z) * Self.dragFollowEase
            )

            // Eases toward the flat, square orientation computed once at pickup (see
            // `draggedDieTargetOrientation`) — a die still tumbled/angled from whatever it was
            // doing on the table (or from being shaken as part of the whole-tray gesture, before
            // this touch was recognized as a single-die pick-up instead) read as accidental once
            // singled out and carried, not like a deliberate part of picking it up.
            let targetOrientation = draggedDieTargetOrientation ?? SCNQuaternion(0, 0, 0, 1)
            node.orientation = Self.nlerp(node.orientation, targetOrientation, Self.dragFollowEase)

            let fadeRange = Self.dragFadeEndHeight - Self.dragFadeStartHeight
            let fade = Double(min(max((node.position.y - Self.dragFadeStartHeight) / fadeRange, 0), 1))
            node.opacity = 1 - fade

            let screenPosition = view.projectPoint(node.position)
            let edgeA = view.projectPoint(SCNVector3(node.position.x - Float(DiceGeometry.size) / 2, node.position.y, node.position.z))
            let edgeB = view.projectPoint(SCNVector3(node.position.x + Float(DiceGeometry.size) / 2, node.position.y, node.position.z))
            // Capped — height rising toward the camera magnifies the die's apparent size a lot
            // (see `liftHeight`'s own doc elsewhere in this file on perspective/depth), so an
            // uncapped size would keep growing well past anything that reads as "the same die,
            // just 2D" once it's high enough. The 2D stand-in only needs to roughly match, not
            // track that growth exactly.
            let cappedScreenSize = min(CGFloat(abs(edgeB.x - edgeA.x)), 90)

            onDieDragUpdate?(DieDragUpdate(
                index: index,
                screenPoint: CGPoint(x: CGFloat(screenPosition.x), y: CGFloat(screenPosition.y)),
                fadeProgress: fade,
                screenSize: cappedScreenSize
            ))
        }

        /// Normalized quaternion lerp toward `b`, taking the shorter of the two paths (flipping
        /// `b`'s sign if the dot product with `a` is negative) — an approximation of a true slerp
        /// that's indistinguishable from one for the small per-step angles this is actually used
        /// for, without needing the trig a real slerp does.
        private static func nlerp(_ a: SCNQuaternion, _ b: SCNQuaternion, _ t: Float) -> SCNQuaternion {
            let dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
            let adjusted = dot < 0 ? SCNQuaternion(-b.x, -b.y, -b.z, -b.w) : b
            let x = a.x + (adjusted.x - a.x) * t
            let y = a.y + (adjusted.y - a.y) * t
            let z = a.z + (adjusted.z - a.z) * t
            let w = a.w + (adjusted.w - a.w) * t
            let length = sqrt(x * x + y * y + z * z + w * w)
            guard length > 0.0001 else { return SCNQuaternion(0, 0, 0, 1) }
            return SCNQuaternion(x / length, y / length, z / length, w / length)
        }

        /// Converts Euler angles to the equivalent quaternion via a scratch node never added to
        /// the scene — simplest correct way to get this without hand-deriving the trig for
        /// SceneKit's specific rotation order, since SceneKit already does that conversion
        /// whenever `eulerAngles` is set on any node.
        private static func quaternion(forEulerAngles euler: SCNVector3) -> SCNQuaternion {
            let scratch = SCNNode()
            scratch.eulerAngles = euler
            return scratch.orientation
        }

        // MARK: - Containment

        /// No boundary of any kind on purpose — the table is a large, wall-free plane, and dice
        /// are meant to roll and slide freely across it regardless of how the roll was
        /// triggered. There used to be walls plus a soft edge-cushion force keeping dice off
        /// them; both are gone now, since neither means anything without a boundary to be near.
        /// (Dice aren't left entirely on their own after landing, though — see the gather spring
        /// below, which nudges them back into a cluster once a roll settles.)
        func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
            updateDraggedDie()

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
                // Fully excluded from everything below — attraction, gathering, and flick-assist
                // are all "what should the other dice be doing while something else is going on"
                // logic, none of which should touch a die that's actively being individually
                // dragged (`updateDraggedDie`, called earlier this same physics step, already owns
                // this die's position/rotation/opacity completely). Most of these were already
                // incidentally gated by `touchTarget == nil` — true during a die-drag too, since
                // that path never sets `touchTarget` — but a stale flick-assist from a throw just
                // before this pickup could still reach it, so this is an explicit guarantee rather
                // than a side effect of what else happens to be nil right now.
                guard index != draggedDieIndex else { continue }
                let v = body.velocity
                recentSpeed[ObjectIdentifier(node)] = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
                if touchTarget != nil {
                    // Only while a finger is actively dragging dice around — otherwise, nothing
                    // pulls or nudges a die on its own; it just sits wherever it landed or slides
                    // under tilt like a real object on a real table.
                    // Re-projected per die at that die's own current height rather than reusing a
                    // single table-height point: with a perspective camera, the ray through the
                    // finger's screen point spreads out with depth, so a raised die's target needs
                    // to be where that ray crosses *its* height, not where it crosses the table —
                    // otherwise the target visibly lags toward the table-projected point instead
                    // of tracking the finger itself as the die rises. Dice still bump into each
                    // other converging on roughly the same point, which is the intended feel.
                    let target: SCNVector3
                    if let point = touchScreenPoint, let view = trackedView {
                        target = pointOnPlane(forScreenPoint: point, atHeight: node.presentation.position.y, in: view)
                    } else {
                        target = touchTarget ?? node.presentation.position
                    }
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
                reportSettledValuesIfGatheringDone()
            } else if let start = gatherStartTime, Date().timeIntervalSince(start) > Self.maxGatherDuration {
                cancelGathering()
                reportSettledValuesIfGatheringDone()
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

            // Excludes any die currently being hidden while shelved, and the one (if any) actively
            // being carried toward the shelf — neither should count toward what the camera needs
            // to keep in frame; a die en route to the shelf is headed off the table on purpose, not
            // something the zoom should try to chase.
            let positions = diceNodes.enumerated()
                .filter { index, node in !node.isHidden && index != draggedDieIndex }
                .map { $1.presentation.position }
            guard !positions.isEmpty else { return }

            var sumX: Float = 0, sumZ: Float = 0
            for p in positions { sumX += p.x; sumZ += p.z }
            let count = Float(positions.count)
            let centroidX = sumX / count
            let centroidZ = sumZ / count

            // Tracked per axis, not as a single radial distance — a spread that's wide along one
            // screen axis and narrow along the other needs that axis's own visible-extent
            // reference (see `restVisibleHalfWidth`/`restVisibleHalfDepth`), not a circle's worth
            // of margin in every direction. Measured from the dice's own centroid, not the
            // camera's current (possibly still-lagging) position — this is "how big a frame would
            // fit every die if centered on them," independent of whether the pan spring has caught
            // up yet. Measuring from the camera's position instead (the previous approach) meant a
            // single die sitting near the wall while the camera was still centered elsewhere read
            // as needing a huge zoom-out, when really the camera just needed to pan toward it — a
            // pure pan move was getting reported as a zoom need. The trade-off: right after a very
            // fast/wide throw, the pan spring can take a few frames to catch up, during which the
            // frame (sized for the *converged* centroid) could clip a die that's still mid-flight
            // near the edge — acceptable since that's a couple frames of a throw's own motion, not
            // a static "why did it just zoom out for no reason" moment.
            // Also looks a fraction of a second ahead using each die's current velocity, not just
            // its current position — a settled or slow die contributes nothing extra (its
            // extrapolated position is ~its current one, so the fix above still holds: a single
            // die sitting still near a wall still just needs a pan, not a zoom), but a die still
            // scattering fast right after a throw makes the camera pull back *before* it actually
            // needs the room. That's what actually covers the pan spring's catch-up lag: the frame
            // is already sized for where the dice are heading, not just where they are this
            // instant, so lag in the pan alone doesn't cost visible clipping.
            let lookahead: Float = 0.3
            var maxDeltaX: Float = 0, maxDeltaZ: Float = 0
            for node in diceNodes {
                let p = node.presentation.position
                let v = node.physicsBody?.velocity ?? SCNVector3(0, 0, 0)
                let futureX = p.x + v.x * lookahead
                let futureZ = p.z + v.z * lookahead
                maxDeltaX = max(maxDeltaX, abs(p.x - centroidX), abs(futureX - centroidX))
                maxDeltaZ = max(maxDeltaZ, abs(p.z - centroidZ), abs(futureZ - centroidZ))
            }

            // restVisibleHalfWidth/Depth is exactly how much half-width/half-depth is visible at
            // the camera's resting height (measured by ray-casting through the camera at that
            // height — see updateContainerIfNeeded) — reusing them as the zoom's reference means
            // the zoom math is derived from those same real measurements instead of a hand-picked
            // scale factor. Visible extent scales linearly with camera height at a fixed field of
            // view, so scaling the resting height by the same ratio the required half-extent
            // exceeds its resting half-extent by gives the exact height needed to fit the spread
            // on that axis; taking the larger of the two ratios guarantees both axes fit at once.
            // `maxDeltaX`/`maxDeltaZ` above are measured to each die's *center*, not its edge — so
            // this needs to cover at least half a die's own width just to keep the die's outer
            // edge on screen, plus real margin on top of that so it doesn't read as glued to the
            // frame edge. Capped below by `maxCameraHeight` — that table-edge limit always wins
            // over this padding: once the dice are spread wide enough that fitting this margin
            // would need zooming out past the table, the camera stops at the table's edge and the
            // padding compresses instead of the frame showing past it.
            let edgePadding = Float(DiceGeometry.size) * 3.0
            let widthRatio = (maxDeltaX + edgePadding) / restVisibleHalfWidth
            let depthRatio = (maxDeltaZ + edgePadding) / restVisibleHalfDepth
            let zoomRatio = max(1, widthRatio, depthRatio)
            let targetHeight = min(cameraHeight * zoomRatio, maxCameraHeight)

            // Capping height alone only stops the frame from growing *wider than the table* — it
            // says nothing about *where* that frame sits. Panning toward an off-center centroid
            // (dice clustered near a wall) can still push the visible frustum's far edge past the
            // table even at a height that would fit the table fine if centered. So the pan target
            // itself needs clamping too: given how much half-width/half-depth is actually visible
            // at `targetHeight` (extent scales linearly with height, same as the zoom math above),
            // keep the camera close enough to center that the whole visible frustum stays on the
            // table, on both axes independently.
            let visibleHalfWidthAtTarget = restVisibleHalfWidth * (targetHeight / cameraHeight)
            let visibleHalfDepthAtTarget = restVisibleHalfDepth * (targetHeight / cameraHeight)
            let maxPanX = max(0, tableHalfWidth - visibleHalfWidthAtTarget)
            let maxPanZ = max(0, tableHalfDepth - visibleHalfDepthAtTarget)
            let clampedCentroidX = min(max(centroidX, -maxPanX), maxPanX)
            let clampedCentroidZ = min(max(centroidZ, -maxPanZ), maxPanZ)
            let target = SCNVector3(clampedCentroidX, targetHeight, clampedCentroidZ)

            // Same critically-damped spring integration either way (see `cameraVelocity`), but
            // *growing* (needs more room) uses a much stiffer, faster-converging spring than
            // *shrinking* (settling into a tighter frame, or zooming in after a drag) — an instant
            // teleport-to-target here reads as a jarring pop, but the plain slow spring left a real
            // gap: for a beat after the required frame grows, the camera's still easing toward the
            // new target at the same gentle rate as a settle, so a fast-moving die can outrun it.
            // The fast preset (still critically damped, so it still eases in with no
            // overshoot/wobble, just quickly) closes that gap while still reading as smooth camera
            // motion rather than a cut. Reads current `cameraNode.position` as the starting point
            // every step, so it naturally picks up from wherever the camera actually is, including
            // right after the drag freeze above releases it, with no separate "catch up" state.
            let position = cameraNode.position
            let isGrowing = target.y > position.y
            let springStrength = isGrowing ? Self.cameraGrowSpringStrength : Self.cameraSpringStrength
            let springDamping = isGrowing ? Self.cameraGrowSpringDamping : Self.cameraSpringDamping
            let toTarget = SCNVector3(target.x - position.x, target.y - position.y, target.z - position.z)
            cameraVelocity = SCNVector3(
                cameraVelocity.x + (toTarget.x * springStrength - cameraVelocity.x * springDamping) * Self.cameraStepDT,
                cameraVelocity.y + (toTarget.y * springStrength - cameraVelocity.y * springDamping) * Self.cameraStepDT,
                cameraVelocity.z + (toTarget.z * springStrength - cameraVelocity.z * springDamping) * Self.cameraStepDT
            )
            cameraNode.position = SCNVector3(
                position.x + cameraVelocity.x * Self.cameraStepDT,
                position.y + cameraVelocity.y * Self.cameraStepDT,
                position.z + cameraVelocity.z * Self.cameraStepDT
            )

            updateWallColliders()
        }
    }
}
