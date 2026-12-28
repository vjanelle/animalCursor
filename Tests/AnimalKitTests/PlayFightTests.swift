import XCTest
@testable import AnimalKit

final class PlayFightTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let start = V2(500, 400)

    private func invite(breed: Breed = .fiona, playful: Bool = true) -> Motion {
        var pet = Motion(pointer: start, scale: 1, time: 0)
        for i in 1...4 {
            let point = start + V2(i.isMultiple(of: 2) ? 0 : 16, 0)
            pet.step(pointer: point, bounds: bounds, scale: 1, time: Double(i) * 0.06,
                     playful: playful, breed: breed)
        }
        pet.step(pointer: start, bounds: bounds, scale: 1, time: 0.8, playful: playful, breed: breed)
        return pet
    }

    func testShortStrokesAtDifferentFrameRatesLeadToBowCatchTugAndRelease() {
        for scale in [0.72, 1.0, 1.48] {
            for rate in [30, 60, 120] {
                var pet = Motion(pointer: start, scale: scale, time: 0)
                var bow = 0.0, leap = 0.0, jaw = 0.0, left = 0.0, right = 0.0
                var caught = 0
                for i in 1...(rate * 3) {
                    let t = Double(i) / Double(rate)
                    let point = start + V2(13, -4) * (scale * sin(6 * .pi * min(t, 1)))
                    pet.step(pointer: point, bounds: bounds, scale: scale, time: t, breed: .fiona)
                    let pose = pet.pose
                    bow = max(bow, pose.stretch)
                    leap = max(leap, pose.pounce)
                    jaw = max(jaw, pose.jawOpen)
                    left = min(left, pose.tug)
                    right = max(right, pose.tug)
                    XCTAssertEqual(pose.dizzy, 0)
                    if abs(pose.tug) > 0.2 && pose.play == 1 && pose.pounce < 1e-6 && pose.jawOpen == 0 {
                        let mouth = Skeleton(pose, breed: .fiona).mouth.screen
                        XCTAssertLessThan((pet.center + mouth * scale - point).length, 0.001)
                        caught += 1
                    }
                }
                XCTAssertGreaterThan(min(bow, leap, jaw, -left, right), 0.9)
                XCTAssertGreaterThan(caught, rate / 2)
                XCTAssertEqual(pet.pose.play, 0)
                XCTAssertEqual(pet.pose.jawOpen, 0)
                XCTAssertEqual((pet.center - start).length, 48 * scale, accuracy: 0.1)
            }
        }
    }

    func testIgnoresJitterSlowTurnsAndWigglesBehindHer() {
        for (offset, amplitude, interval) in [(V2.zero, 2.0, 0.05), (.zero, 14, 0.35),
                                              (V2(-76, -40), 14, 0.005)] {
            var pet = Motion(pointer: start, scale: 1, time: 0)
            for i in 1...10 {
                let point = start + offset + V2(i.isMultiple(of: 2) ? 0 : amplitude, 0)
                pet.step(pointer: point, bounds: bounds, scale: 1, time: Double(i) * interval, breed: .fiona)
                XCTAssertEqual(pet.pose.play, 0)
            }
        }
        XCTAssertEqual(invite(breed: .fold).pose.play, 0)
        XCTAssertEqual(invite(playful: false).pose.play, 0)
    }

    func testRealClickAndDragTakePriority() {
        var pet = invite()
        XCTAssertEqual(pet.pose.play, 1)
        pet.press(.left, at: start, twice: false, time: 0.81, breed: .fiona)
        for i in 1...30 {
            let point = start + V2(i.isMultiple(of: 2) ? 0 : 18, 0)
            pet.step(pointer: point, bounds: bounds, scale: 1, time: 0.81 + Double(i) / 60, breed: .fiona)
            XCTAssertEqual(pet.pose.play, 0)
            XCTAssertTrue(pet.pose.dragging)
        }
        XCTAssertEqual(pet.pose.reach, 1)
        XCTAssertTrue(pet.pose.bothPaws)
    }

    func testPullAwayScrollDisableAndSwitchBreedCancelTheGrab() {
        for action in 0..<4 {
            var pet = invite()
            XCTAssertEqual(pet.pose.play, 1)
            if action == 1 { pet.scroll(2, time: 0.81) }
            let point = action == 0 ? start + V2(90, 0) : start
            pet.step(pointer: point, bounds: bounds, scale: 1, time: 0.85,
                     playful: action != 2, breed: action == 3 ? .shorthair : .fiona)
            XCTAssertEqual(pet.pose.play, 0)
            XCTAssertEqual(pet.pose.tug, 0)
            XCTAssertEqual(pet.pose.jawOpen, 0)
            if action == 1 { XCTAssertGreaterThan(pet.pose.roll, 0) }
        }
    }
}
