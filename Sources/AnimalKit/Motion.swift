import CoreGraphics
import Foundation

package typealias V2 = SIMD2<Double>

extension V2 {
    var length: Double { sqrt((self * self).sum()) }
    var unit: Self { self / Swift.max(0.0001, length) }
    var point: CGPoint { CGPoint(x: x, y: y) }
}

func smooth(_ t: Double) -> Double {
    let u = min(1, max(0, t))
    return u * u * (3 - 2 * u)
}

package enum Button: Int { case left, right, middle }

package struct Pose {
    package var time = 0.0
    package var yaw = 0.85
    package var stride = 0.0
    package var gait = 0.0
    package var sleep = 0.0
    package var stretch = 0.0
    package var pounce = 0.0
    var jumpHeight = 14.0
    package var roll = 0.0
    package var dizzy = 0.0
    var play = 0.0
    var tug = 0.0
    var jawOpen = 0.0
    package var reach = 0.0
    package var target = V2.zero
    package var button = Button.left
    package var dragging = false
    var doubleClick = false
    // Latch a side for the whole gesture, even while turning in flight.
    var selectedSide: Double?
    func cameraSide(yaw: Double) -> Double {
        let facing = sin(yaw)
        if abs(facing) < 0.08 { return button == .left ? -1 : 1 }
        return facing > 0 ? -1 : 1
    }
    var bothPaws: Bool { button == .middle || dragging || doubleClick }
    static let pawDepth = 4.0

    func usesPaw(_ side: Double) -> Bool {
        bothPaws || side == (selectedSide ?? cameraSide(yaw: yaw))
    }

    func pawOffset(_ side: Double) -> V2 {
        V2(bothPaws ? side * 2.7 : 0, 0)
    }

    package init() {}
}

/// Screen coordinates in points, with y increasing down. Times use system uptime.
package struct Motion {
    package private(set) var center: V2
    package private(set) var pose = Pose()
    package let framesPerSecond = 60
    private var circle: SleepCircle?
    private var lastPoint: V2
    private var velocity = V2.zero
    private var direction = V2(0.90, 0.436)
    private var lastTime: Double
    private var lastInput: Double
    private var downPoint = V2.zero
    private var held: Button?
    private var release = -1.0e6
    private var lastScale: Double
    private var launch = -1.0e6
    private var flight = 0.0
    private var origin = V2.zero
    private var launchYaw = 0.0
    private var landingYaw = 0.0
    private var dragStart = 0.0
    private var gripOffset = V2.zero
    private var wake = -1.0e6
    private var tumble = -1.0e6
    private var rollSign = 1.0
    private var shake = -1.0e6
    private var previousFlick = V2.zero
    private var lastFlick = -1.0e6
    private var reversals = 0
    private var wiggle = Wiggle()
    private var fight: PlayFight?

    package init(pointer: V2, scale: Double, time: Double) {
        center = pointer - direction * (48 * scale)
        lastPoint = pointer
        lastScale = scale
        lastTime = time
        lastInput = time
    }

    private mutating func active(_ now: Double) {
        if pose.sleep > 0.5 && circle != nil { wake = now }
        circle = nil
        lastInput = now
    }

    package mutating func press(_ button: Button, at point: V2, twice: Bool, time: Double,
                                breed: Breed = .fold) {
        let visiblePose = pose
        fight = nil
        wiggle = Wiggle()
        active(time)
        held = button
        wake = -1.0e6
        downPoint = point
        pose.button = button
        pose.dragging = false
        pose.doubleClick = twice
        launch = time
        origin = center
        launchYaw = pose.yaw
        let offset = (point - center) / lastScale
        let rig = Skeleton(visiblePose, breed: breed)
        let shoulders = rig.legs.filter(\.front)
        let reachable = shoulders.filter { leg in
            let span = offset + pose.pawOffset(leg.side) - leg.root.screen
            return hypot(span.length, Pose.pawDepth) <= 2 * Leg.boneLength(front: true)
        }
        let outOfRange = pose.bothPaws ? reachable.count < 2 : reachable.isEmpty
        // A point on the visible cat can be outside a particular shoulder's
        // reach. Swat in place and let the leg solver limit that paw.
        if twice {
            flight = 0.34
        } else if outOfRange && !rig.covers(offset, pose: visiblePose) {
            flight = min(0.34, 0.155 + offset.length * 0.0012)
        } else {
            flight = 0
        }
        // For a short upward jump the approach itself supplies most of
        // the apparent lift. Keep a full arc on longer, unobstructed jumps.
        let shortfall = 1 - smooth((offset.length - 20) / 48)
        pose.jumpHeight = 14 - 12 * shortfall * max(0, -offset.unit.y)
        landingYaw = flight > 0 ? approachAngle(offset) : pose.yaw
        pose.selectedSide = flight == 0 && reachable.count == 1
            ? reachable[0].side : pose.cameraSide(yaw: landingYaw)
        if flight > 0 && offset.length > 1 { direction = offset.unit }
        velocity = .zero
        tumble = -1.0e6
        shake = -1.0e6
    }

    private func approachAngle(_ offset: V2) -> Double {
        atan2(offset.x * Camera.tilt, offset.y)
    }

    // Stay on the incoming side of the target. Intersect the approach segment
    // with each paw's reachable circle, leaving a little room for breathing.
    private func landingCenter(target: V2, yaw: Double, scale: Double, inside: (V2) -> V2) -> V2 {
        let f = V3(sin(yaw), 0, cos(yaw))
        let r = V3(cos(yaw), 0, -sin(yaw))
        let nearest = inside(target)
        let farthest = inside(target - f.screen.unit * (23 * scale))
        let axis = (farthest - nearest).unit
        var distance = (farthest - nearest).length / scale
        let length = 2 * Leg.boneLength(front: true) - 1.5
        let radiusSquared = length * length - Pose.pawDepth * Pose.pawDepth
        let radius = sqrt(radiusSquared)
        // A straight approach can put either paw directly behind the head.
        // Search the reachable arc of the nearer shoulder for a clear landing.
        if !pose.bothPaws, let side = pose.selectedSide {
            let shoulder = (f * 5 + V3(0, 4, 0) + r * (side * 6)).screen
            let skull = (f * 11 - V3(0, 9, 0)).screen
            let approach = f.screen.unit
            var best = -Double.infinity
            var landing: V2?
            for i in 0..<48 {
                let angle = Double(i) * .pi / 24
                let aim = shoulder + V2(cos(angle), sin(angle)) * radius
                let candidate = inside(target - aim * scale)
                let actual = (target - candidate) / scale
                guard (actual - shoulder).length <= radius + 0.01 else { continue }
                let progress = (actual * approach).sum()
                let clearance = (actual - skull).length
                let overshoot = max(0, -approach.y) * max(0, actual.y + 4)
                let score = progress - 4 * max(0, 21 - clearance) - 6 * overshoot
                if score > best {
                    best = score
                    landing = candidate
                }
            }
            if let landing { return landing }
        }
        for side in [-1.0, 1.0] where pose.usesPaw(side) {
            let shoulder = f * 5 + V3(0, 4, 0) + r * (side * 6)
            let v = (target - nearest) / scale + pose.pawOffset(side) - shoulder.screen
            let along = (v * axis).sum()
            let across = v - axis * along
            let reach = sqrt(max(0, radiusSquared - (across * across).sum()))
            distance = min(distance, max(0, along + reach))
        }
        return nearest + axis * (distance * scale)
    }

    package mutating func lift(_ button: Button, time: Double) {
        guard held == button else { return }
        if pose.dragging { downPoint = lastPoint }
        held = nil
        release = time
        active(time)
    }

    package mutating func scroll(_ delta: Double, time: Double) {
        guard delta != 0, held == nil else { return }
        fight = nil
        wiggle = Wiggle()
        active(time)
        if time - tumble > 0.62 {
            tumble = time
            rollSign = delta < 0 ? -1 : 1
        }
    }

    private mutating func detectShake(_ motion: V2, time: Double) {
        guard held == nil, motion.length > 7, time - shake > 2 else { return }
        if time - lastFlick > 0.19 { reversals = 0 }
        if (motion.unit * previousFlick).sum() < -0.68 { reversals += 1 }
        previousFlick = motion.unit
        lastFlick = time
        if reversals >= 4 {
            shake = time
            previousFlick = .zero
            reversals = 0
        }
    }

    package mutating func step(pointer: V2, bounds: CGRect, scale: Double, time: Double,
                               playful: Bool = true, breed: Breed = .fold) {
        let dt = min(0.08, max(0, time - lastTime))
        lastTime = time
        lastScale = scale
        let motion = pointer - lastPoint
        lastPoint = pointer
        if motion != .zero || held != nil { active(time) }
        pose.play = 0
        pose.tug = 0
        pose.jawOpen = 0
        let idle = time - lastInput
        if idle >= SleepCircle.start {
            fight = nil
            if circle == nil {
                circle = SleepCircle(center: center, pose: pose, bounds: bounds, scale: scale)
            }
            if let circle {
                pose.time = time
                center = circle.step(idle: idle, pose: &pose)
                pose.target = (pointer - center) / scale
                velocity = .zero
                return
            }
        }
        if held != nil && !pose.dragging && (pointer - downPoint).length > 3 {
            pose.dragging = true
            if flight == 0 {
                dragStart = time
                gripOffset = origin - downPoint
                landingYaw = approachAngle(pointer - center)
            }
        }
        // A quick mouse-up must not cancel the flight. Finish at the original
        // click unless the button is still down and a drag has actually begun.
        let landing = launch + flight
        let hold = held != nil ? 1 : 1 - smooth((time - max(release, landing) - 0.09) / 0.16)
        if playful && breed == .fiona && hold == 0 && time - tumble > 0.55 {
            if playFight(pointer: pointer, motion: motion, bounds: bounds, scale: scale, time: time) { return }
        } else {
            fight = nil
            wiggle = Wiggle()
            if playful { detectShake(motion, time: time) }
        }
        let flightPhase = flight > 0 ? min(1, max(0, (time - launch) / flight)) : 1
        pose.pounce = flightPhase < 1 ? sin(.pi * smooth(flightPhase)) : 0
        pose.reach = hold * smooth((flightPhase - 0.68) / 0.32)
        if hold == 0 { pose.dragging = false }
        let contact = hold > 0
        let old = center
        let target = contact && (held == nil || !pose.dragging) ? downPoint : pointer
        let gap = (target - center) / scale
        // Recover along the original approach after a sideways reach.
        if gap.length > 12 && (!contact || pose.dragging) { direction = gap.unit }

        let pad = min((32 - 26 * hold) * scale, min(bounds.width, bounds.height) / 2)
        let safe = bounds.insetBy(dx: pad, dy: pad)
        func inside(_ p: V2) -> V2 {
            V2(min(safe.maxX, max(safe.minX, p.x)), min(safe.maxY, max(safe.minY, p.y)))
        }

        if hold == 1 {
            // Move the whole body along the approach. Dragging then moves the
            // supporting shoulders with the pointer, keeping both paws in range.
            let swat = flight == 0 && !pose.dragging
            var yaw = landingYaw
            if pose.dragging {
                // Turn into the screen edge as we run out of room alongside
                // the pointer. This keeps the far shoulder in reach on drags.
                let edge = min(target.x - bounds.minX, bounds.maxX - target.x)
                let turn = 1 - smooth(edge / (38 * scale))
                let inward = target.x < bounds.midX ? -0.95 : 0.95
                let delta = inward - yaw
                yaw += atan2(sin(delta), cos(delta)) * turn
            }
            let goal = swat ? origin : landingCenter(target: target, yaw: yaw, scale: scale, inside: inside)
            // Blend the stance change at drag onset without delaying the
            // pointer's translation or teleporting to the two-paw pose.
            let fromSwat = pose.dragging && flight == 0
            let phase = fromSwat ? (time - dragStart) / 0.12 : flightPhase
            let start = fromSwat ? target + gripOffset : origin
            let delta = yaw - launchYaw
            pose.yaw = launchYaw + atan2(sin(delta), cos(delta)) * smooth(phase * 1.35)
            center = inside(start + (goal - start) * smooth(phase))
            velocity = .zero
        } else {
            let radius = 48 * scale
            var goal = inside(pointer - direction * radius)
            if (goal - pointer).length < radius * 0.65 {
                let side = pointer.x < bounds.midX ? 1.0 : -1.0
                let vertical = pointer.y < bounds.midY ? 1.0 : -1.0
                goal = inside(pointer + V2(side * 0.87, vertical * 0.49) * radius)
            }

            // Exact solution of a critically damped spring, stable across missed frames.
            let omega = 21.0
            let decay = exp(-omega * dt)
            let error = center - goal
            let impulse = velocity + error * omega
            center = inside(goal + (error + impulse * dt) * decay)
            velocity = (velocity - impulse * (omega * dt)) * decay
            let limit = 116.0 * scale
            if (center - pointer).length > limit {
                let anchor = inside(pointer)
                let axis = (center - anchor).unit
                let offset = anchor - pointer
                let projection = (offset * axis).sum()
                let discriminant = projection * projection + limit * limit - (offset * offset).sum()
                center = anchor + axis * (sqrt(max(0, discriminant)) - projection)
                velocity = .zero
            }
            if (center - goal).length < 0.05 && velocity.length < 1 {
                center = goal
                velocity = .zero
            }
        }

        pose.time = time
        pose.target = (target - center) / scale
        let distance = (center - old).length / scale
        // A leap moves the center, but does not advance the walking cycle.
        let walkingDistance = hold == 1 ? 0 : distance
        let speed = walkingDistance / max(0.001, dt)
        pose.gait += (smooth((speed - 4) / 215) - pose.gait) * (1 - exp(-15 * dt))
        pose.stride += min(walkingDistance * 0.16, dt * 22)
        let aim = pose.target
        if aim.length > 1 && !contact && (distance > 0.01 || pose.gait > 0.02) {
            // Invert the camera foreshortening before turning the animal.
            let yaw = approachAngle(aim)
            let delta = yaw - pose.yaw
            pose.yaw += atan2(sin(delta), cos(delta)) * (1 - exp(-12 * dt))
        }
        pose.sleep *= exp(-12 * dt)
        pose.stretch = time - wake < 0.62 ? sin(.pi * smooth((time - wake) / 0.62)) * (1 - hold) : 0
        pose.roll = playful && time - tumble < 0.55 ? rollSign * 2 * .pi * smooth((time - tumble) / 0.55) : 0
        pose.dizzy = playful ? 1 - smooth((time - shake - 0.65) / 0.85) : 0
    }

    private mutating func playFight(pointer: V2, motion: V2, bounds: CGRect, scale: Double, time: Double) -> Bool {
        if fight == nil {
            let offset = (pointer - center) / scale
            let forward = V2(sin(pose.yaw), Camera.tilt * cos(pose.yaw)).unit
            guard (9...86).contains(offset.length), (offset.unit * forward).sum() > 0.45,
                  motion.length < 52 * scale else {
                wiggle = Wiggle()
                detectShake(motion, time: time)
                return false
            }
            guard wiggle.update(motion / scale, time: time) else { return false }
            wiggle = Wiggle()
            shake = -1.0e6
            reversals = 0
            velocity = .zero
            wake = -1.0e6
            fight = PlayFight(start: time, origin: center, pointer: pointer, yaw: pose.yaw,
                              aim: approachAngle(offset))
        }
        guard let fight, time - fight.start < PlayFight.duration,
              (pointer - fight.pointer).length < 65 * scale, motion.length < 52 * scale else {
            self.fight = nil
            return false
        }
        center = fight.step(time: time, pointer: pointer, scale: scale, pose: &pose)
        center.x = min(bounds.maxX, max(bounds.minX, center.x))
        center.y = min(bounds.maxY, max(bounds.minY, center.y))
        pose.target = (pointer - center) / scale
        if pose.target.length > 1 { direction = pose.target.unit }
        return true
    }
}

/// Accumulate short samples so the gesture also works with a slow pointer.
private struct Wiggle {
    var stroke = V2.zero
    var previous = V2.zero
    var lastTurn = -Double.infinity
    var turns = 0

    mutating func update(_ delta: V2, time: Double) -> Bool {
        if time - lastTurn > 0.26 {
            self = Wiggle()
            lastTurn = time
        }
        stroke += delta
        guard stroke.length >= 7 else { return false }
        if (stroke.unit * previous).sum() < -0.65 {
            turns += 1
            lastTurn = time
        } else if previous == .zero {
            lastTurn = time
        }
        previous = stroke.unit
        stroke = .zero
        return turns >= 3
    }
}

private struct PlayFight {
    static let duration = 1.65
    let start: Double
    let origin, pointer: V2
    let yaw, aim: Double

    func step(time: Double, pointer: V2, scale: Double, pose: inout Pose) -> V2 {
        let t = time - start
        let leap = smooth((t - 0.16) / 0.22)
        let release = smooth((t - (Self.duration - 0.25)) / 0.25)
        let grip = leap * (1 - release)
        pose.time = time
        pose.play = smooth(t / 0.14) * (1 - release)
        pose.tug = grip * sin((t - 0.38) * 19)
        pose.stretch = pose.play * (1 - leap)
        pose.jumpHeight = 6
        pose.pounce = leap < 1 ? sin(.pi * leap) : 0
        pose.jawOpen = smooth((t - 0.15) / 0.12) * (1 - smooth((t - 0.32) / 0.08))
            + sin(.pi * release)
        pose.gait = 0
        pose.sleep = 0
        pose.dizzy = 0
        pose.roll = 0
        pose.reach = 0
        // Keep the muzzle visible even when the invitation came from above.
        let turn = min(1.45, max(-1.45, aim)) - yaw
        pose.yaw = yaw + atan2(sin(turn), cos(turn)) * smooth(t / 0.36) - 0.20 * pose.tug
        // The dog moves around the real pointer. Never move the pointer itself.
        let mouth = Skeleton(pose, breed: .fiona).mouth.screen
        let catchPoint = pointer - mouth * scale
        return origin + (catchPoint - origin) * leap - mouth.unit * (12 * scale * release)
    }
}

/// Walk a small circle tangent to the current heading. Store the initial
/// transform so the pointer spring cannot fight the turn or accumulate drift.
private struct SleepCircle {
    static let start = 7.0
    static let duration = 2.05
    let origin: V2
    let yaw, stride, radius: Double

    init(center: V2, pose: Pose, bounds: CGRect, scale: Double) {
        origin = center
        yaw = pose.yaw
        stride = pose.stride
        let right = V3(cos(pose.yaw), 0, -sin(pose.yaw)).screen
        let room = V2(bounds.midX, bounds.midY) - center
        radius = ((right * room).sum() < 0 ? -12 : 12) * scale
    }

    func step(idle: Double, pose: inout Pose) -> V2 {
        let elapsed = idle - Self.start
        let u = min(1, max(0, elapsed / Self.duration))
        let phase = smooth(u) * (2 * Double.pi)
        let sign = radius < 0 ? -1.0 : 1.0
        pose.yaw = yaw + sign * phase
        pose.stride = stride + 4 * phase
        pose.gait = 0.85 * smooth(u * 7) * smooth((1 - u) * 7)
        pose.sleep = smooth((elapsed - Self.duration) / 0.85)
        pose.reach = 0
        pose.pounce = 0
        pose.roll = 0
        pose.dizzy = 0
        pose.stretch = 0
        pose.dragging = false
        if u == 1 { return origin }
        let displacement = V3(cos(yaw) - cos(pose.yaw), 0, sin(pose.yaw) - sin(yaw))
        return origin + displacement.screen * radius
    }
}
