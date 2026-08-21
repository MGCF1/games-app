# Dice Throw & SceneKit Mechanics

Reference for [`DiceModels.swift`](../../Models/DiceModels.swift) (geometry/face-mapping) and
[`DiceSceneView.swift`](DiceSceneView.swift) (scene, physics, camera, gestures). Formulas, not
full code — check the source for exact constants/comments.

## Scene setup
- Camera: top-down. `position = (0, 10, 0)`, `eulerAngles = (-π/2, 0, 0)` (looks along -Y), FOV 60°.
- Gravity: `(0, -gravityMagnitude=20, 0)` baseline; tilt adds a horizontal term (see Tilt below).
  Raised well past literal-Earth (9.8) — a die is 0.85 world units vs. a real die's ~1.6cm, so
  world units are far bigger than real-world meters here, and 9.8 read as weak at that scale:
  throws hung in the air and travelled much farther than intended before gravity pulled them down.
- Felt: one large static plane (half-size 150), no walls — dice roam freely.

## Face ↔ value mapping
SCNBox materials are `[front, right, back, top... ]` → `[+Z, +X, -Z, -X, +Y, -Y]` order.
`faceOrder = [1, 2, 6, 5, 3, 4]` assigns:
```
+Z → 1   +X → 2   +Y → 3
-Y → 4   -X → 5   -Z → 6
```
Reading a settled die (`topValue`):
```
up = normalize(-gravity)
value = argmax_v( dot(worldNormal(localNormal[v]), up) )
```

## Mass & friction
Die `body.mass = 0.85`. Impulses are flat magnitudes (below), so actual velocity change is
`Δv = impulse / mass` — this is the single lever to make every throw path (button and flick
alike) feel heavier/lighter without retuning each formula. Eased back down from a heavier 1.0
once stronger gravity took over as the main thing keeping throws grounded (see Scene setup),
leaving room for a lighter, livelier die.

Die `friction = 0.85`, `rollingFriction = 0.3`; felt `floorBody.friction = 0.9` — SceneKit
combines both surfaces' friction into the actual contact value, so die and table were raised
together to make dice grip the felt harder and slide to a stop sooner. Die `angularDamping =
0.75` is the separate, direct lever for how fast *spin* itself decays (acts even mid-air, not
just on contact like `rollingFriction` does).

## Throw impulse
**Button / hold-to-roll** (no gesture):
```
impulse = (rand(-3,3), rand(7,10), rand(-3,3))
torque  = rand(4,7), axis = fully random unit vector
```
**Flick** (measured release velocity `v`):
```
speed    = min(|v.xz|, maxFlickSpeed=6)      // hard ceiling on throw strength — see below
dir      = normalize(v.xz)
strength = flickBaseStrength(6.0) + speed * flickImpulseScale(0.7)
impulse  = (dir.x*strength + jitter, rand(6,10), dir.z*strength + jitter)   // vertical is a flat "hop", not scaled by strength
torque   = 6 + strength*1.2
```
`maxFlickSpeed` is the actual cap on throw strength, kept deliberately separate from
`flickBaseStrength`/`flickImpulseScale` (the "how hard does a *typical* flick feel" tuning,
otherwise untouched) — this alone controls how far a fast/noisy release sample can push a maxed-
out flick. The vertical component is deliberately *not* scaled by `strength` — that used to be
what sent a hard flick arcing high into the air; more power should mean "travels farther across
the felt," not "launches higher off it," though the flat hop itself was raised so the overall
throw reads as reaching more height than before. Torque is dampened at the start relative to
older tunings — initial spin was winding up faster than the throw itself warranted, on top of
`angularDamping` (see Mass & friction) bleeding it off quicker too.
Both applied as impulses (`applyForce`/`applyTorque`, `asImpulse: true`).

**Flick spin axis** — blended toward "rolling forward" along `dir` instead of a fully random
tumble, so the spin visually agrees with the throw direction:
```
rollAxis = up × dir = (dir.z, 0, -dir.x)        // horizontal axis a wheel rolling along `dir` spins on
axis     = normalize(rollAxis*rollAxisWeight(0.65) + randomAxis*(1-rollAxisWeight))
```

**Flick drift-assist** — collisions between dice are otherwise free to redirect a flick however
they land; for a short window right after release, a small constant push keeps the *overall*
motion reading as "toward where it was flicked":
```
for flickAssistDuration(0.4s) after a flick, each physics step:
  F.xz += dir * flickAssistStrength(2.2)     // continuous force, not an impulse
```
Cancelled immediately by a new throw or a finger touching the tray; not applied to held dice.

## Settle detection
Poll every 0.2s (first check after 0.5s):
```
allSlow = every die: |y - restY| < 0.15  AND  |angularVelocity.w| < 0.15
streak  = allSlow ? streak+1 : 0
settled when streak >= 3  OR  elapsed > 4.0s
```
On settle: `values = map(topValue)` → `onSettled(values)` → start **Gather**.

## Camera follow / zoom
Frozen entirely while a finger is dragging dice (`touchTarget != nil`) — direct manipulation
takes priority, so the camera doesn't fight it or keep rescaling what the finger tracks against
(velocity below is zeroed too, so it resumes from rest, not mid-motion). Otherwise, every physics
step, re-derive a *target* framing:
```
centroid   = mean(diePositions.xz)                              // pan target
Δx         = max |x - camera.pos.x|;  Δz = max |z - camera.pos.z|   // zoom reference — NOT centroid
pad        = dieSize
zoomRatio  = max(1, (Δx+pad)/restHalfWidth, (Δz+pad)/restHalfDepth)
target     = (centroid.x, min(restHeight * zoomRatio, maxCamHeight=120), centroid.z)
```
`restHalfWidth`/`restHalfDepth` = visible half-extent at resting height, measured once by
unprojecting screen-edge rays onto the table plane (independent per axis — guarantees both fit).

The zoom half-extent (`Δx`/`Δz`) is deliberately measured from the camera's own *current* X/Z, not
the dice centroid the pan is heading toward — a die far from a not-yet-centered camera reports a
bigger required half-extent than the same die would relative to an already-centered one, so zoom
automatically compensates for however far panning currently lags, instead of assuming panning is
instantaneous. This is what lets panning stay slow/natural (below) without ever risking a die
clipping outside the frame.

Height alone snaps immediately when the target is *taller* than the camera's current height (the
spread — relative to the camera's real position — has grown since last frame):
```
if target.y > camera.pos.y: camera.pos.y = target.y; cameraVelocity.y = 0
```
A scalar zoom pulling back reads as a natural "fitting more in," unlike an instant *pan* jump —
combined with measuring Δx/Δz off the camera's real position above, this is what actually
guarantees every die stays on screen through a hard throw, without requiring panning to already be
centered. Panning (X/Z) and height when it's shrinking back in both go through a critically-damped
spring instead of a flat lerp, integrated by hand each step since the camera isn't a physics body:
```
toTarget       = target - camera.pos
cameraVelocity += (toTarget * springStrength(100) - cameraVelocity * springDamping(20)) * dt(1/60)
camera.pos     += cameraVelocity * dt
```
A flat "close some fraction of the distance every frame" lerp jumps a distance directly
proportional to how far away the target *currently* is — when the target itself is moving fast
(dice still tumbling right after a throw/flick), that produces a large jump every single frame,
which is what made panning right after a flick's release read as snapping rather than easing. The
spring instead ramps velocity up smoothly. Panning never gets a boosted tier (an earlier tuning
had one, tied to the same "expanding" condition as the height snap) — since zoom alone already
guarantees every die stays framed regardless of how far pan lags, pan is free to stay purely the
plain spring at all times: it eases toward center gradually rather than snapping to catch up,
which is what keeps the very start of a throw from feeling like it doesn't blend into normal
tracking.

## Gather (post-settle recentering)
Not a fixed ring of slots — a die only moves if it landed *outside* the natural resting radius
(the same spacing `rebuild()` gives a fresh roll), and only far enough to get back inside it:
```
restRadius = dieSize*1.3
for each die: if |pos - centroid| > restRadius:
    target = centroid + (pos - centroid) * (restRadius / |pos - centroid|)   // nearest point on the boundary
```
A die already within `restRadius` gets no target at all — nothing pulls it. Each physics step,
for every die that still has a target:
```
F.xz             = (target - pos)*5.0 - velocity*4.5         // critically-damped horizontal pull
F.y              = (liftHeight - pos.y)*5.0 - velocity.y*4.5 // lifts clear of the table, softly
angularVelocity  = 0                                         // rotation frozen for the whole glide
```
`liftHeight = restY + dieSize*2.0` — clearly clear of the felt (dice glide past each other instead
of catching on table friction or shoving each other sideways mid-slide) without reading as "held
in the air" the way the touch-drag hover does. The lift spring is deliberately soft (strength 5,
not the sharper 12 an earlier tuning used) so the rise reads as a gentle draw upward — closer to
suction than a snap. Settles back down on its own once gathering ends and the force stops.
Rotation freezes because there's nothing left to visually reinforce — the settled face was already
reported via `onSettled` before gathering starts — and without it any residual spin, or a nudge
from bumping another die mid-slide, would read as the die still tumbling while it's actually just
sliding into place. A faint blue radial glow (`GlowTexture`, additive-blended) tracks each
gathering die's position on the felt beneath it for as long as it has a target, scaling from 35%
to 100% size as `(pos.y - restY) / (liftHeight - restY)` goes from 0 to 1 — grows with how far the
die has actually lifted, not on a scripted timer. A single light haptic fires once per die right
as it starts gathering, on top of (not instead of) the normal collision haptic — real bumps
between gathering dice should still be felt. See Haptics below for how that collision haptic
avoids buzzing continuously while two dice stay pressed together mid-glide.
Each die stops individually the instant its own distance drops below 0.05 (its glow and target are
removed right then, even if other dice are still gathering) — gathering as a whole ends once no
targets remain, or after 3s as a safety net, or immediately on a new throw/touch.

## Touch drag (toy mode)
```
target      = finger's world point on felt
F.xz        = (target - pos)*5.0 - velocity*3.5,  pull distance clamped ≤ 4.0
hoverHeight = restY + dieSize*6.0
F.y         = (hoverHeight - pos.y)*8.0 - velocity.y*5.7     // lifts while held, critically damped
torque      = persistent random axis (drifts slightly/frame), magnitude 12.0  // "shake in a cup"
```
On release: if peak drag speed > 1.5 → feed peak velocity into the **Flick** formula above.
`canRoll` (default: always true) gates every self-initiated roll this produces — Yahtzee passes
its own turn-state check so a flick can't exceed the 3-rolls-per-turn rule the Reroll button
already enforces. This is *not* gated by `onDieTapped`/tap-to-hold; see Tap-to-hold below for how
the two share one touch surface.

## Tilt / phone motion (CoreMotion)
```
gravity = (deviceGravity.x*4.0, -gravityMagnitude, deviceGravity.y*4.0)
nudge   = userAcceleration.xy * 16.0     // continuous push, every frame
```
Shake-to-roll: if `|userAcceleration| > 1.0` (debounced 0.35s) — pulls dice toward table
center (`accel*2.5`), small upward pop, random torque, then triggers a roll.

## Tap-to-hold (Yahtzee)
Layered onto the same touch drag above, not a separate gesture — a touch starting directly on a
die is ambiguous at first:
```
if tapToHold, hit-test at touch-down finds a die: touchedDieIndex = that index, no drag yet
else: normal drag/flick from the first frame, same as touch drag above
```
Resolved on release or movement, whichever comes first:
```
moved > tapMovementThreshold(8pt) before release → touchedDieIndex = nil, becomes a normal drag
released without moving that far → onDieTapped(touchedDieIndex)   // toggles hold
```
While ambiguous, nothing else starts (no drag attraction, no hold-to-roll timer) — a deliberate
tap on a die never accidentally triggers either. Held dice:
```
held:   physicsBody.type = .kinematic   // frozen, ignores gravity/forces/collisions
unheld: physicsBody.type = .dynamic
```
Get a colored ring plane drawn beneath them; skipped by throw impulses and gather.

## Haptics
Fires on a *new* contact only, not on every `didBegin` callback — two bodies resting/pressed
against each other (dice pressed together mid-gather, say) can make the physics engine re-fire
`didBegin` repeatedly as its contact manifold updates internally, which reads as constant buzzing
during ordinary sliding rather than one haptic per actual hit:
```
pair = unordered(nodeA, nodeB)
if pair already in activeContacts: skip           // manifold chatter, not a new touch
activeContacts.insert(pair)                        // cleared in didEnd, so a later real
                                                     // separation-and-recontact still fires
if max(recentSpeed[A], recentSpeed[B]) > 0.4, and > 0.06s since the last haptic:
  impact(speed > 2.5 ? medium : light)
```
