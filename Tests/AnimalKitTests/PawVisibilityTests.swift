import XCTest
@testable import AnimalKit

final class PawVisibilityTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)

    func testSingleClicksUseVisiblePawAtLanding() {
        checkVisiblePawAtLanding(.fold)
        checkVisiblePawAtLanding(.fiona)
    }

    private func checkVisiblePawAtLanding(_ breed: Breed) {
        for i in 0..<24 {
            let angle = Double(i) * .pi / 12
            for button in [Button.left, .right] {
                var pet = Motion(pointer: V2(500, 500), scale: 1, time: 0)
                let target = pet.center + V2(sin(angle), cos(angle)) * 100
                pet.press(button, at: target, twice: false, time: 0, breed: breed)
                let side = pet.pose.selectedSide
                if abs(sin(angle)) > 0.1 { XCTAssertEqual(side, sin(angle) > 0 ? -1 : 1) }
                for frame in 1...23 {
                    pet.step(pointer: target, bounds: screen, scale: 1, time: Double(frame) / 60)
                    XCTAssertEqual(pet.pose.selectedSide, side)
                }
                let rig = Skeleton(pet.pose, breed: breed)
                let paw = rig.legs.filter(\.reaching)
                XCTAssertEqual(paw.count, 1)
                XCTAssertLessThan((pet.center + paw[0].paw.screen - target).length, 1e-7)
                // Sample actual depth-tested sock pixels around the click.
                let render = MeshRenderer(rig, pose: pet.pose, coat: .tuxedo, density: 1)
                let x = Int(floor(pet.pose.target.x)) + render.width / 2
                let y = Int(floor(pet.pose.target.y)) + render.width / 2
                let cream = Markings(.tuxedo, breed, pet.pose).cream
                let count = (-2...2).reduce(0) { total, dy in
                    total + (-2...2).filter { dx in
                        render.pigment[(y + dy) * render.width + x + dx] == cream
                    }.count
                }
                XCTAssertGreaterThan(count, 15, "\(breed), heading \(i * 15), \(button)")
            }
        }
    }

    func testCanUseOtherPawForCloseSwatWithoutJumping() {
        var pet = Motion(pointer: V2(500, 500), scale: 1, time: 0)
        let origin = pet.center
        let point = origin + V2(21, 4)
        pet.press(.left, at: point, twice: false, time: 0)
        pet.step(pointer: point, bounds: screen, scale: 1, time: 0.05)
        let legs = Skeleton(pet.pose).legs.filter(\.reaching)
        XCTAssertEqual(legs.first?.side, 1)
        XCTAssertEqual(origin, pet.center)
        XCTAssertEqual(pet.pose.pounce, 0)
    }
}
