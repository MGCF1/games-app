import UIKit
import SceneKit

/// Draws a die face as a flat square with pip dots, entirely in code — no image assets. The
/// square is filled edge-to-edge, not rounded: the 3D box geometry already rounds its own edges
/// and corners via `chamferRadius`, so a rounded-rect *texture* on top of that double-rounds —
/// `UIGraphicsImageRenderer` images are transparent by default, so a rounded fill leaves each
/// texture's actual corners transparent, and those land on visible flat face area near the box's
/// real (3D) corners rather than safely inside the chamfer, showing through to whatever's behind
/// the die — worst at a vertex, where all three adjacent faces show the gap at once.
enum DiceFaceTexture {
    static func image(value: Int, faceColor: UIColor, pipColor: UIColor, size: CGFloat = 256) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { context in
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            faceColor.setFill()
            context.fill(rect)

            let pipRadius = size * 0.09
            for (fx, fy) in pipPositions(for: value) {
                let center = CGPoint(x: fx * size, y: fy * size)
                let pipRect = CGRect(x: center.x - pipRadius, y: center.y - pipRadius, width: pipRadius * 2, height: pipRadius * 2)
                pipColor.setFill()
                UIBezierPath(ovalIn: pipRect).fill()
            }
        }
    }

    /// Fractional (0...1) positions within the face, using the standard 3x3 pip layout.
    private static func pipPositions(for value: Int) -> [(CGFloat, CGFloat)] {
        let topLeft: (CGFloat, CGFloat) = (0.25, 0.25)
        let topRight: (CGFloat, CGFloat) = (0.75, 0.25)
        let middleLeft: (CGFloat, CGFloat) = (0.25, 0.5)
        let center: (CGFloat, CGFloat) = (0.5, 0.5)
        let middleRight: (CGFloat, CGFloat) = (0.75, 0.5)
        let bottomLeft: (CGFloat, CGFloat) = (0.25, 0.75)
        let bottomRight: (CGFloat, CGFloat) = (0.75, 0.75)

        switch value {
        case 1: return [center]
        case 2: return [topLeft, bottomRight]
        case 3: return [topLeft, center, bottomRight]
        case 4: return [topLeft, topRight, bottomLeft, bottomRight]
        case 5: return [topLeft, topRight, center, bottomLeft, bottomRight]
        default: return [topLeft, topRight, middleLeft, middleRight, bottomLeft, bottomRight]
        }
    }
}

/// Builds a 3D die node and maps each face value to the rotation that brings it to face the
/// camera (+Z), so a rolled value can be "landed on" by rotating to a known orientation.
enum DiceGeometry {
    /// `SCNBox.materials` are ordered front, right, back, left, top, bottom. Opposite faces
    /// sum to 7, matching a standard die.
    private static let faceOrder = [1, 2, 6, 5, 3, 4]

    static func eulerAngles(forValue value: Int) -> SCNVector3 {
        switch value {
        case 1: return SCNVector3(0, 0, 0)               // front already faces the camera
        case 2: return SCNVector3(0, -Float.pi / 2, 0)    // right face -> front
        case 3: return SCNVector3(Float.pi / 2, 0, 0)     // top face -> front
        case 4: return SCNVector3(-Float.pi / 2, 0, 0)    // bottom face -> front
        case 5: return SCNVector3(0, Float.pi / 2, 0)     // left face -> front
        default: return SCNVector3(0, Float.pi, 0)        // back face -> front
        }
    }

    /// World-space size (edge length) a thrown die is rendered at.
    static let size: CGFloat = 0.85

    static func makeNode(faceColor: UIColor, pipColor: UIColor, size: CGFloat = size) -> SCNNode {
        let box = SCNBox(width: size, height: size, length: size, chamferRadius: size * 0.08)
        box.materials = faceOrder.map { value in
            let material = SCNMaterial()
            material.diffuse.contents = DiceFaceTexture.image(value: value, faceColor: faceColor, pipColor: pipColor)
            material.locksAmbientWithDiffuse = true
            // Blinn-Phong specular so the new lights actually put a highlight on each face
            // instead of just changing its flat brightness — a plain diffuse material has no
            // shine at all regardless of how many lights hit it. Modest shininess keeps it
            // reading as smooth plastic rather than a glossy, blown-out highlight.
            material.lightingModel = .blinn
            material.specular.contents = UIColor.white
            material.shininess = 0.35
            return material
        }

        let node = SCNNode(geometry: box)
        let shape = SCNPhysicsShape(geometry: box, options: [.type: SCNPhysicsShape.ShapeType.boundingBox])
        let body = SCNPhysicsBody(type: .dynamic, shape: shape)
        // A physics body's mass is what a fixed impulse actually turns into: velocity change =
        // impulse / mass, so lighter dice pick up more speed from the same push. Eased back down
        // from 1.0 now that gravity (see `gravityMagnitude`) is doing the real work of keeping
        // throws grounded — a little lighter gives the boosted flick/roll impulses (see
        // `flickBaseStrength` etc.) some extra pop without them feeling like they're dragging.
        body.mass = 0.8
        
        body.restitution = 0.35
        
        // Sliding friction against the felt — raised from 0.6 so dice grip the table harder and
        // bleed off horizontal speed faster instead of skating across it. Paired with the floor's
        // own friction (see `buildTable`'s `floorBody.friction`), since SceneKit combines both
        // surfaces' values into the actual contact friction.
        body.friction = 0.85
        body.rollingFriction = 0.05
        body.damping = 0.1
        
        // Raised from 0.5 so a die's spin visibly winds down faster once it's tumbling/rolling —
        // this is the direct "how fast does rotation decay" lever, independent of `rollingFriction`
        // (which only acts while a face is in contact with the felt).
        body.angularDamping = 0.4
        // Report contacts with anything (other dice, walls, floor) so DiceSceneView's contact
        // delegate can trigger haptics on real hits — contactTestBitMask is what makes the
        // physics world actually generate those delegate callbacks at all.
        body.contactTestBitMask = -1
        node.physicsBody = body
        return node
    }

    /// The face currently pointing away from gravity (i.e. "up" relative to whatever direction
    /// gravity is currently pulling, which the gyro can tilt) — read off a settled die to learn
    /// what it landed on.
    static func topValue(for node: SCNNode, gravity: SCNVector3) -> Int {
        let gLength = sqrt(gravity.x * gravity.x + gravity.y * gravity.y + gravity.z * gravity.z)
        let up = gLength > 0.0001
            ? SCNVector3(-gravity.x / gLength, -gravity.y / gLength, -gravity.z / gLength)
            : SCNVector3(0, 1, 0)

        let transform = node.presentation.transform
        let faces: [(SCNVector3, Int)] = [
            (SCNVector3(0, 0, 1), 1), (SCNVector3(1, 0, 0), 2), (SCNVector3(0, 1, 0), 3),
            (SCNVector3(0, -1, 0), 4), (SCNVector3(-1, 0, 0), 5), (SCNVector3(0, 0, -1), 6),
        ]

        var bestValue = 1
        var bestDot = -Float.greatestFiniteMagnitude
        for (localNormal, value) in faces {
            let world = rotate(localNormal, by: transform)
            let dot = world.x * up.x + world.y * up.y + world.z * up.z
            if dot > bestDot {
                bestDot = dot
                bestValue = value
            }
        }
        return bestValue
    }

    /// Rotates a direction vector by a transform's rotation component only (ignores translation).
    private static func rotate(_ v: SCNVector3, by m: SCNMatrix4) -> SCNVector3 {
        SCNVector3(
            v.x * m.m11 + v.y * m.m21 + v.z * m.m31,
            v.x * m.m12 + v.y * m.m22 + v.z * m.m32,
            v.x * m.m13 + v.y * m.m23 + v.z * m.m33
        )
    }
}

/// Draws a green felt table texture — a base color plus faint fiber speckle and a vignette —
/// entirely in code, no image assets.
enum FeltTexture {
    static func image(size: CGFloat = 512) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { context in
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            UIColor(red: 0.06, green: 0.32, blue: 0.18, alpha: 1).setFill()
            context.fill(rect)

            for _ in 0..<2200 {
                let x = CGFloat.random(in: 0...size)
                let y = CGFloat.random(in: 0...size)
                let alpha = CGFloat.random(in: 0.02...0.08)
                let speck = Bool.random() ? UIColor.white : UIColor.black
                speck.withAlphaComponent(alpha).setFill()
                context.fill(CGRect(x: x, y: y, width: 1.2, height: 1.2))
            }

            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.25).cgColor] as CFArray,
                locations: [0, 1]
            )!
            context.cgContext.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: size / 2, y: size / 2), startRadius: size * 0.3,
                endCenter: CGPoint(x: size / 2, y: size / 2), endRadius: size * 0.75,
                options: .drawsAfterEndLocation
            )
        }
    }
}

/// Draws a soft, faint radial glow — bright-ish at the center, fully transparent by the edge —
/// entirely in code. Used underneath a lifted/gathering die as a faint pool of light on the felt,
/// not a hard-edged spotlight.
enum GlowTexture {
    static func image(color: UIColor, size: CGFloat = 128) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { context in
            let center = CGPoint(x: size / 2, y: size / 2)
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    color.withAlphaComponent(0.35).cgColor,
                    color.withAlphaComponent(0.12).cgColor,
                    color.withAlphaComponent(0).cgColor,
                ] as CFArray,
                locations: [0, 0.5, 1]
            )!
            context.cgContext.drawRadialGradient(
                gradient,
                startCenter: center, startRadius: 0,
                endCenter: center, endRadius: size / 2,
                options: []
            )
        }
    }
}
