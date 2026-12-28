import XCTest
@testable import AnimalKit

final class RestTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let point = V2(640, 460)

    func testWalksOneLoopThenSleepsSmoothly() {
        var pet = Motion(pointer: point, scale: 1, time: 0)
        pet.step(pointer: point, bounds: screen, scale: 1, time: 6.9)
        let origin = pet.center, yaw = pet.pose.yaw, stride = pet.pose.stride
        var distance = 0.0
        for frame in 415...660 {
            let last = pet.center
            pet.step(pointer: point, bounds: screen, scale: 1, time: Double(frame) / 60)
            let step = (last - pet.center).length
            distance += step
            XCTAssertEqual(pet.framesPerSecond, 60)
            XCTAssertLessThan(step, 1.5)
            if step > 0.1 {
                XCTAssertGreaterThan(pet.pose.gait, 0)
                XCTAssertEqual(pet.pose.sleep, 0)
            }
        }
        XCTAssertEqual(abs(pet.pose.yaw - yaw), 2 * .pi, accuracy: 0.001)
        XCTAssertGreaterThan(pet.pose.stride - stride, 6 * .pi)
        XCTAssertGreaterThan(distance, 45)
        XCTAssertLessThan((pet.center - origin).length, 0.01)
        XCTAssertEqual(pet.pose.sleep, 1)
        XCTAssertEqual(pet.pose.gait, 0)
    }

    func testMovingOrClickingInterruptsCircle() {
        for click in [false, true] {
            var pet = Motion(pointer: point, scale: 1, time: 0)
            for i in 1...480 {
                pet.step(pointer: point, bounds: screen, scale: 1, time: Double(i) / 60)
            }
            let before = pet.center
            let to = point + V2(24, 5)
            if click { pet.press(.left, at: to, twice: false, time: 8) }
            pet.step(pointer: to, bounds: screen, scale: 1, time: 8.016)
            XCTAssertLessThan((pet.center - before).length, 5)
            XCTAssertEqual(pet.pose.sleep, 0)
            XCTAssertEqual(pet.pose.stretch, 0)
            for i in 1...150 {
                pet.step(pointer: to, bounds: screen, scale: 1, time: 8.016 + Double(i) / 60)
            }
            XCTAssertEqual(pet.pose.sleep, 0)
            XCTAssertEqual(pet.pose.reach, click ? 1 : 0)
        }
    }

    func testTailClearsSkullThroughoutMotion() {
        for breed in Breed.allCases {
            var minClearance = Double.infinity
            var nearest = ""
            for i in 0...120 {
                for j in 0...12 {
                    var pose = Pose()
                    pose.time = Double(i) / 15
                    pose.yaw = Double(i) * .pi / 60
                    pose.sleep = Double(j) / 12
                    pose.gait = 1 - pose.sleep
                    pose.stride = Double(i) / 5
                    let rig = Skeleton(pose, breed: breed)
                    let shell = breed.headSize + V3(repeating: 4.3)
                    for (a, b) in zip(rig.tail, rig.tail.dropFirst()) {
                        XCTAssertEqual((b - a).length, breed.tailLink, accuracy: 1e-7)
                        let local = { (v: V3) -> V3 in
                            let d = v - rig.head
                            return V3(d.dot(rig.earAxis), d.dot(rig.headDown), d.dot(rig.headForward)) / shell
                        }
                        let from = local(a), axis = local(b) - from
                        let t = max(0, min(1, -from.dot(axis) / axis.dot(axis)))
                        let clearance = (from + axis * t).length
                        if clearance < minClearance {
                            nearest = "yaw \(i) sleep \(j)"
                            minClearance = clearance
                        }
                    }
                }
            }
            XCTAssertGreaterThanOrEqual(minClearance, 1, nearest)
        }
    }
}
