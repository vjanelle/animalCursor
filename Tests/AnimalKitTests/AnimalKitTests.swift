import XCTest
@testable import AnimalKit

final class AnimalKitTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let start = V2(650, 450)

    func testCameraRoundTrip() {
        let p = V3(8, -19, 36)
        XCTAssertLessThan((Camera.unproject(p.screen, depth: p.depth) - p).length, 1e-9)
    }

    func testTurnAndReachAtAllAngles() {
        for degrees in stride(from: 0, to: 360, by: 5) {
            var pose = Pose()
            pose.yaw = Double(degrees) * .pi / 180
            pose.reach = 1
            pose.target = V2(sin(pose.yaw) * 37, cos(pose.yaw) * 37)
            let rig = Skeleton(pose)
            XCTAssertEqual(rig.legs.filter(\.reaching).count, 1)
            for leg in rig.legs {
                XCTAssertEqual((leg.root - leg.elbow).length, (leg.elbow - leg.paw).length, accuracy: 1e-6)
                XCTAssertEqual((leg.root - leg.elbow).length, leg.front ? 9 : 8.5, accuracy: 1e-6)
                if leg.reaching { XCTAssertEqual((leg.paw - leg.root).length, 18, accuracy: 1e-8) }
            }
            for (a, b) in zip(rig.tail, rig.tail.dropFirst()) {
                XCTAssertEqual((b - a).length, 3.8, accuracy: 1e-8)
            }
        }
    }

    func testFrontAndBackExchangeDepth() {
        var pose = Pose()
        pose.yaw = 0
        let front = Skeleton(pose)
        pose.yaw = .pi
        let back = Skeleton(pose)
        XCTAssertGreaterThan(front.head.depth, front.hip.depth)
        XCTAssertLessThan(back.head.depth, back.hip.depth)
        // Check the middle joint. The curled tip can rise toward the camera.
        XCTAssertLessThan(front.tail[4].depth, front.hip.depth)
        XCTAssertGreaterThan(back.tail[4].depth, back.hip.depth)
    }

    func testQuickTapBetweenFramesAndDoubleClick() {
        var pet = Motion(pointer: start, scale: 1, time: 0)
        pet.press(.right, at: start, twice: false, time: 0.01)
        pet.lift(.right, time: 0.012)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 0.018)
        XCTAssertEqual(pet.pose.button, .right)
        XCTAssertEqual(pet.pose.reach, 0)
        XCTAssertGreaterThan(pet.pose.pounce, 0)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 0.25)
        XCTAssertEqual(pet.pose.reach, 1)
        let swat = Skeleton(pet.pose).legs.first(where: \.reaching)!
        XCTAssertEqual(swat.side, -1)
        XCTAssertLessThan((swat.paw.screen + pet.center - start).length, 1e-7)
        pet.press(.left, at: start, twice: true, time: 0.26)
        pet.lift(.left, time: 0.27)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 0.43)
        XCTAssertGreaterThan(pet.pose.pounce, 0.99)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 1)
        XCTAssertEqual(pet.pose.reach, 0)
    }

    func testDragKeepsPawsAtPointerAndReleases() {
        var pet = Motion(pointer: start, scale: 1, time: 0)
        pet.press(.left, at: start, twice: false, time: 0)
        for frame in 1...55 {
            let point = start + V2(Double(frame) * 11, 25)
            pet.step(pointer: point, bounds: screen, scale: 1, time: Double(frame) / 60)
            XCTAssertTrue(pet.pose.dragging)
            if frame <= 12 {
                XCTAssertGreaterThan(pet.pose.pounce, 0)
                continue
            }
            let paws = Skeleton(pet.pose).legs.filter(\.reaching).map { $0.paw.screen }
            XCTAssertEqual(paws.count, 2)
            let mid = paws.reduce(V2.zero, +) / 2
            XCTAssertLessThan((mid + pet.center - point).length, 1e-8)
            XCTAssertLessThan((pet.center - point).length, 46.01)
        }
        pet.lift(.left, time: 1)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 1.4)
        XCTAssertFalse(pet.pose.dragging)
        XCTAssertEqual(pet.pose.reach, 0)
    }

    func testCloseClicksSwatInPlace() {
        for button in [Button.left, .right, .middle] {
            var pet = Motion(pointer: start, scale: 1, time: 0)
            let origin = pet.center
            let target = origin + V2(5, 14)
            pet.press(button, at: target, twice: false, time: 0)
            pet.step(pointer: target, bounds: screen, scale: 1, time: 0.04)
            XCTAssertEqual(pet.pose.reach, 1)
            XCTAssertEqual(pet.pose.pounce, 0)
            XCTAssertEqual(pet.center, origin)
            let legs = Skeleton(pet.pose).legs.filter(\.reaching)
            XCTAssertEqual(legs.count, button == .middle ? 2 : 1)
            let mid = legs.map { $0.paw.screen }.reduce(V2.zero, +) / Double(legs.count)
            XCTAssertLessThan((mid + origin - target).length, 1e-8)
        }
    }

    func testPounceFinishesAtQuickClickEvenIfPointerMoved() {
        for scale in [0.72, 1.0, 1.48] {
            for button in [Button.left, .right, .middle] {
                for i in 0..<12 {
                    var pet = Motion(pointer: start, scale: scale, time: 0)
                    let origin = pet.center
                    let angle = Double(i) * .pi / 6
                    let target = origin + V2(cos(angle), sin(angle)) * (120 * scale)
                    pet.press(button, at: target, twice: false, time: 0)
                    pet.lift(button, time: 0.01)
                    for frame in 1...19 {
                        pet.step(pointer: start, bounds: screen, scale: scale, time: Double(frame) / 60)
                        let rig = Skeleton(pet.pose)
                        if frame == 9 {
                            XCTAssertGreaterThan(pet.pose.pounce, 0.95)
                            XCTAssertEqual(pet.pose.reach, 0)
                            XCTAssertLessThan(rig.chest.y, -8)
                            XCTAssertTrue((40...80).contains((pet.center - origin).length / scale))
                        }
                        for leg in rig.legs {
                            XCTAssertEqual((leg.root - leg.elbow).length, leg.front ? 9 : 8.5, accuracy: 1e-7)
                            XCTAssertEqual((leg.elbow - leg.paw).length, leg.front ? 9 : 8.5, accuracy: 1e-7)
                        }
                    }
                    let paws = Skeleton(pet.pose).legs.filter(\.reaching).map { $0.paw.screen }
                    XCTAssertEqual(pet.pose.pounce, 0)
                    XCTAssertEqual(pet.pose.reach, 1)
                    let mid = paws.reduce(V2.zero, +) / Double(paws.count)
                    XCTAssertLessThan((mid * scale + pet.center - target).length, 1e-7)
                }
            }
        }
    }

    func testCornerLandings() {
        for target in [V2(0, 0), V2(1439, 0), V2(1439, 899), V2(0, 899)] {
            for button in [Button.left, .right, .middle] {
                var pet = Motion(pointer: start, scale: 1, time: 0)
                pet.press(button, at: target, twice: false, time: 0)
                pet.step(pointer: target, bounds: screen, scale: 1, time: 0.36)
                XCTAssertTrue(screen.contains(pet.center.point))
                let paws = Skeleton(pet.pose).legs.filter(\.reaching).map { $0.paw.screen }
                let mid = paws.reduce(V2.zero, +) / Double(paws.count)
                XCTAssertLessThan((mid + pet.center - target).length, 1e-7, "target \(target) \(button)")
            }
        }
    }

    func testDraggingIntoScreenEdges() {
        for i in 0..<8 {
            var pet = Motion(pointer: start, scale: 1, time: 0)
            let theta = Double(i) * .pi / 4
            let target = start + V2(cos(theta), sin(theta)) * 130
            pet.press(.left, at: target, twice: false, time: 0)
            let points = [V2(0, 0), V2(720, 0), V2(1439, 0), V2(1439, 450),
                          V2(1439, 899), V2(720, 899), V2(0, 899), V2(0, 450)]
            for (frame, point) in points.enumerated() {
                pet.step(pointer: point, bounds: screen, scale: 1, time: 0.4 + Double(frame) / 60)
                let paws = Skeleton(pet.pose).legs.filter(\.reaching)
                XCTAssertEqual(paws.count, 2)
                for leg in paws {
                    let aim = point + V2(leg.side * 2.7, 0)
                    XCTAssertLessThan((pet.center + leg.paw.screen - aim).length, 1e-7, "direction \(i), point \(point)")
                }
            }
        }
    }

    func testIdleThenWake() {
        var pet = Motion(pointer: start, scale: 1, time: 0)
        for i in 1...100 { pet.step(pointer: start, bounds: screen, scale: 1, time: Double(i) / 10) }
        XCTAssertGreaterThan(pet.pose.sleep, 0.99)
        XCTAssertEqual(pet.framesPerSecond, 60)
        let to = start + V2(60, 60)
        for i in 1...18 { pet.step(pointer: to, bounds: screen, scale: 1, time: 10 + Double(i) / 60) }
        XCTAssertGreaterThan(pet.pose.stretch, 0.9)
        XCTAssertLessThan(pet.pose.sleep, 0.05)
        XCTAssertEqual(pet.framesPerSecond, 60)
    }

    func testDisplaySwitchAndCornersStayBounded() {
        let left = CGRect(x: -1920, y: -365, width: 1920, height: 1080)
        var pet = Motion(pointer: start, scale: 1, time: 0)
        var time = 0.0
        for scale in [0.72, 1.0, 1.48] {
            for point in [V2(-1920, -365), V2(-1, -365), V2(-1, 715), V2(-1920, 715), V2(-250, 230)] {
                for _ in 0..<90 {
                    time += 1.0 / 60
                    pet.step(pointer: point, bounds: left, scale: scale, time: time)
                    XCTAssertTrue(left.contains(pet.center.point))
                    XCTAssertLessThan((point - pet.center).length, 117 * scale)
                }
                XCTAssertLessThan((point - pet.center).length, 50 * scale)
            }
        }
    }

    func testRollAndShakeAreOptional() {
        var pet = Motion(pointer: start, scale: 1, time: 0)
        pet.scroll(10, time: 0)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 0.27)
        XCTAssertGreaterThan(pet.pose.roll, 2)
        for i in 1...6 {
            pet.step(pointer: start + V2(i % 2 == 0 ? -25 : 25, 0), bounds: screen,
                     scale: 1, time: 1 + Double(i) * 0.05)
        }
        XCTAssertGreaterThan(pet.pose.dizzy, 0)
        pet.scroll(-1, time: 1.31)
        pet.step(pointer: start, bounds: screen, scale: 1, time: 1.4, playful: false)
        XCTAssertEqual(pet.pose.roll, 0)
        XCTAssertEqual(pet.pose.dizzy, 0)
    }
}
