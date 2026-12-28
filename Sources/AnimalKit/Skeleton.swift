import CoreGraphics
import Foundation

typealias V3 = SIMD3<Double>

extension V3 {
    var length: Double { sqrt((self * self).sum()) }
    var unit: Self { self / Swift.max(length, 0.00001) }
    var screen: V2 { V2(x, y * Camera.level + z * Camera.tilt) }
    var depth: Double { z * Camera.level - y * Camera.tilt }
}

/// Orthographic camera looking slightly down. World axes are right, down, toward the viewer.
enum Camera {
    static let tilt = 0.52
    static let level = sqrt(1 - tilt * tilt)

    static func unproject(_ p: V2, depth: Double) -> V3 {
        V3(p.x, p.y * level - depth * tilt, p.y * tilt + depth * level)
    }
}

struct Leg {
    let root, elbow, paw: V3
    let front: Bool
    let side: Double
    let reaching: Bool

    static func boneLength(front: Bool) -> Double { front ? 9 : 8.5 }

    // Solve the two-link chain in the plane of the target and the preferred bend direction.
    init(root: V3, target: V3, pole: V3, front: Bool, side: Double, reaching: Bool) {
        self.root = root
        self.front = front
        self.side = side
        self.reaching = reaching
        let bone = Self.boneLength(front: front)
        let delta = target - root
        let length = min(delta.length, 2 * bone)
        let axis = delta.length < 1e-5 ? V3(0, 1, 0) : delta.unit
        var bend = pole - axis * axis.dot(pole)
        if bend.length < 1e-5 {
            bend = axis.cross(abs(axis.x) < 0.9 ? V3(1, 0, 0) : V3(0, 1, 0))
        }
        let half = length / 2
        let height = sqrt(max(0, bone * bone - half * half))
        paw = root + axis * length
        elbow = (root + paw) / 2 + bend.unit * height
    }
}

/// The coat and the diagnostic overlay share the same pose and joint positions.
struct Skeleton {
    let hip, chest, head: V3
    let forward, right, earAxis: V3
    let breed: Breed
    let headDown, headForward: V3
    let ears: [V3]
    let legs: [Leg]
    let tail: [V3]
    let jawOpen: Double

    // Center of the lip line on Fiona's closed muzzle, in world coordinates.
    var mouth: V3 { head + headDown * 8.1 + headForward * 18.1 }

    init(_ pose: Pose, breed: Breed = .shorthair) {
        self.breed = breed
        jawOpen = pose.jawOpen
        let t = pose.time
        let sleep = pose.sleep
        let walk = pose.gait * (1 - sleep) * (1 - pose.reach) * (1 - pose.pounce)
        let arc = pose.pounce * pose.jumpHeight
        let bounce = 1.6 * walk * cos(2 * pose.stride) - arc
        let breathing = sin(t * 2.6) * (0.55 + sleep * 0.55)
        let yaw = pose.yaw + pose.dizzy * 0.25 * sin(t * 13)
        let f = V3(sin(yaw), 0, cos(yaw))
        let r = V3(cos(yaw), 0, -sin(yaw))
        let down = V3(0, 1, 0)
        forward = f
        right = r
        let pelvis = f * (-10 + 2 * sleep) + down * (7 + bounce + 5 * sleep - 4 * pose.stretch)
        let shoulder = f * 5 + down * (4 + bounce + breathing + 8 * sleep + 5 * pose.stretch)
        hip = pelvis
        chest = shoulder
        let look = yaw - sin(yaw) * (0.13 + 0.25 * max(0, cos(yaw)) + 0.16 * sleep)
            + 0.022 * sin(t * 2) + 0.46 * pose.tug
        let facing = V3(sin(look), 0, cos(look))
        let across = V3(cos(look), 0, -sin(look))
        let pitch = 0.1 + 0.39 * max(0, facing.z) - 0.32 * sleep - 0.24 * pose.play
        let vertical = down * cos(pitch) + facing * sin(pitch)
        let tilt = breed == .fiona ? 0.13 * sin(t * 1.6) * (1 - walk) * (1 - sleep) * (1 - pose.pounce)
            + 0.31 * pose.tug : 0
        let localDown = vertical * cos(tilt) - across * sin(tilt)
        let lateral = across * cos(tilt) + vertical * sin(tilt)
        let localFront = facing * cos(pitch) - down * sin(pitch)
        earAxis = lateral
        headDown = localDown
        headForward = localFront
        var skull = shoulder + f * (6 + 3 * pose.stretch) - down * (13 - 7 * sleep)
        if breed == .fiona { skull -= down * (1.5 - 4 * sleep) }
        if !pose.bothPaws && pose.reach > 0 {
            // A small neck lean exposes the reaching paw without changing
            // either the pointer target or the depth order of the mesh.
            let away = skull.screen - pose.target
            let lean = min(5, max(0, breed.headSize.x + 4.5 - away.length))
            skull += Camera.unproject(away.unit * (lean * pose.reach * (1 - sleep)), depth: 0)
        }
        head = skull
        ears = [-1.0, 1.0].map { side in
            let flick = pow(max(0, cos(t * 1.8 + side * 2)), 38) * (1 - sleep)
            var tip = breed.earTip(side)
            if breed == .fiona {
                // Sweep the ears back in flight and let them relax during sleep.
                tip += V3(1.5 * side, 6.5, -5) * pose.pounce + V3(3 * side, 3, -2) * sleep
                tip += V3(2 * side, 3 - 1.4 * side * pose.tug, -4) * pose.play
            }
            let bend = breed == .fold ? 0.34 : 1.0
            return skull + lateral * (tip.x + 1.8 * side * flick * bend)
                + localDown * (tip.y + bend * (3.5 * sleep + 2.5 * flick)) + localFront * tip.z
        }

        var limbs = [Leg]()
        for front in [false, true] {
            for side in [-1.0, 1.0] {
                let offset = r * (side * 6)
                let root = (front ? shoulder : pelvis) + offset
                let phase = pose.stride + ((side < 0) == front ? 0 : .pi)
                let step = walk * sin(phase)
                let lift = walk * max(0, cos(phase)) * 6
                // Leave enough bend at rest for a full breath without
                // pulling a planted paw away from the ground.
                let advance = front ? 8.6 + 1.4 * walk + 9.4 * pose.stretch : -10 - 5 * pose.stretch
                let ground = 21 - lift - arc - pose.pounce * 3
                var paw = offset + f * (advance + 7 * step + (front ? 6 : -7) * pose.pounce) + down * ground
                let reaches = front && pose.usesPaw(side) && pose.reach > 0
                if reaches {
                    let target = pose.target + pose.pawOffset(side)
                    let aim = Camera.unproject(target, depth: root.depth + Pose.pawDepth)
                    paw += (aim - paw) * pose.reach
                }
                let pole = f * (front ? -1 : 1) + down * 0.75 + r * (side * 0.35)
                limbs.append(Leg(root: root, target: paw, pole: pole, front: front, side: side, reaching: reaches))
            }
        }
        legs = limbs

        func tailChain(lower: Double) -> [V3] {
            var chain = [pelvis - f * 6]
            chain.reserveCapacity(10)
            // Enclose the skull plus the tail radius and a margin for the
            // rounded mesh between joints. Resolve contact by rotating each link.
            let clearance = breed.headSize.x + 5.3
            let link = breed.tailLink
            for i in 0..<9 {
                let u = Double(i) / 8
                let sway: Double, raised: Double
                if breed == .fiona {
                    sway = (0.32 + 0.44 * walk) * sin(t * 8 - u * 1.8)
                        + 0.75 * pose.play * sin(t * 17 - u * 2)
                    raised = 0.12 + 0.75 * u * u + 0.18 * walk
                } else {
                    sway = sin(t * 2.4 - u * 2.2) * 0.38 + walk * 0.28 * sin(pose.stride - u)
                    raised = 0.08 + u * u * 1.95 + 0.13 * sin(t * 2 + u * 3)
                }
                let curl = (raised * (1 - lower) - 0.38 * lower) * (1 - sleep)
                let bias = 1.24 * f.z * f.z
                let angle = sway * (1 - 0.4 * f.z * f.z) - bias * (1 - sleep) - (0.38 + u * 3.6) * sleep
                let horizontal = r * sin(angle) - f * cos(angle)
                var direction = horizontal * cos(curl) - down * sin(curl)
                let delta = chain[i] - skull
                let distance = delta.length
                if distance < clearance + link {
                    let normal = delta.unit
                    let along = normal.dot(direction)
                    // The cosine rule gives the inward limit for a link of fixed length.
                    let limit = min(1, (clearance * clearance - distance * distance - link * link)
                                        / (2 * distance * link))
                    if along < limit {
                        var tangent = direction - normal * along
                        if tangent.length < 1e-5 {
                            tangent = normal.cross(abs(normal.y) < 0.9 ? down : f)
                        }
                        direction = normal * limit + tangent.unit * sqrt(max(0, 1 - limit * limit))
                    }
                }
                chain.append(chain[i] + direction * link)
            }
            return chain
        }

        // A distant tip behind the skull can look like a third ear. Lower
        // the entire curl as it crosses behind the head, preserving depth.
        let raised = tailChain(lower: 0)
        let tip = raised[raised.count - 1]
        let behind = smooth((skull.depth - tip.depth - 10) / 12)
        let overlap = smooth((breed.headSize.x + 13 - abs(tip.x - skull.x)) / 15)
        let lower = behind * overlap * (1 - sleep)
        tail = lower > 0.001 ? tailChain(lower: lower) : raised
    }
}
