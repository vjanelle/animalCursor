import XCTest
@testable import AnimalKit

final class ClickMotionTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let pointer = V2(650, 450)

    func testStationaryPointerPreservesHeadingAndPlantedFeet() {
        for d in [V2(1, 0), V2(-1, 0), V2(0, -1), V2(0, 1), V2(0.6, -0.8)] {
            var pet = Motion(pointer: pointer, scale: 1, time: 0)
            let point = pet.center + d * 110
            for frame in 1...60 {
                pet.step(pointer: point, bounds: screen, scale: 1, time: Double(frame) / 60)
            }
            let angle = pet.pose.yaw
            let feet = Skeleton(pet.pose).legs.map { $0.paw.screen }
            let center = pet.center
            var drift = 0.0, slip = 0.0
            for frame in 61...400 {
                pet.step(pointer: point, bounds: screen, scale: 1, time: Double(frame) / 60)
                drift = max(drift, abs(pet.pose.yaw - angle))
                for (foot, leg) in zip(feet, Skeleton(pet.pose).legs) {
                    slip = max(slip, (leg.paw.screen - foot).length)
                }
            }
            XCTAssertEqual(pet.center, center)
            XCTAssertLessThan(drift, 0.0001)
            XCTAssertLessThan(slip, 0.02)
        }
    }

    func testApproachFromBelowDoesNotSwapSides() {
        for scale in [0.72, 1.0, 1.48] {
            for button in [Button.left, .right, .middle] {
                var pet = Motion(pointer: pointer, scale: scale, time: 0)
                let target = pet.center - V2(0, 85 * scale)
                for frame in 1...60 {
                    pet.step(pointer: target, bounds: screen, scale: scale, time: Double(frame) / 60)
                }
                let origin = pet.center
                pet.press(button, at: target, twice: false, time: 1)
                pet.lift(button, time: 1.01)
                var minGap = Double.infinity, maxLeap = 0.0
                var previousY = origin.y + Skeleton(pet.pose).chest.screen.y * scale
                for frame in 1...75 {
                    pet.step(pointer: target, bounds: screen, scale: scale, time: 1 + Double(frame) / 60)
                    if frame == 1 { XCTAssertLessThan((pet.center - origin).length / scale, 1.5) }
                    let rig = Skeleton(pet.pose)
                    let y = pet.center.y + rig.chest.screen.y * scale
                    if frame <= 13 {
                        XCTAssertLessThan(y - previousY, 0.2 * scale)
                        previousY = y
                    }
                    minGap = min(minGap, (y - target.y) / scale)
                    maxLeap = max(maxLeap, pet.pose.pounce)
                    if frame == 16 {
                        let paws = rig.legs.filter(\.reaching)
                        let mid = paws.reduce(V2.zero) { $0 + $1.paw.screen } / Double(paws.count)
                        XCTAssertLessThan((pet.center + mid * scale - target).length, 1e-6)
                    }
                }
                XCTAssertGreaterThan(maxLeap, 0.95)
                XCTAssertGreaterThan(minGap, 0)
                XCTAssertGreaterThan(pet.center.y, target.y)
            }
        }
    }

    func testClickOnVisibleHeadOrTailStaysPut() {
        for scale in [0.72, 1.0, 1.48] {
            for breed in Breed.allCases {
                for button in [Button.left, .right, .middle] {
                    var pet = Motion(pointer: pointer, scale: scale, time: 0)
                    let rig = Skeleton(pet.pose, breed: breed)
                    for offset in [rig.head.screen - V2(0, 13), rig.tail.last!.screen] {
                        let origin = pet.center
                        let target = origin + offset * scale
                        pet.press(button, at: target, twice: false, time: 0, breed: breed)
                        pet.step(pointer: target, bounds: screen, scale: scale, time: 0.08)
                        XCTAssertEqual(pet.center, origin)
                        XCTAssertEqual(pet.pose.pounce, 0)
                        XCTAssertEqual(pet.pose.reach, 1)
                        pet = Motion(pointer: pointer, scale: scale, time: 0)
                    }
                }
            }
        }
    }

    func testSmallMovementAfterOverlappingClickDoesNotTeleportIntoDragPose() {
        var pet = Motion(pointer: pointer, scale: 1, time: 0)
        let origin = pet.center
        pet.press(.left, at: origin, twice: false, time: 0)
        pet.step(pointer: origin + V2(4, 0), bounds: screen, scale: 1, time: 1.0 / 60)
        XCTAssertLessThan((pet.center - origin).length, 5)
        XCTAssertEqual(pet.pose.pounce, 0)
    }
}
