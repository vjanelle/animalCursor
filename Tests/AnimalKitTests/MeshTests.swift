import XCTest
@testable import AnimalKit

final class MeshTests: XCTestCase {
    func testClosedMeshAndValidSkin() {
        for breed in Breed.allCases {
            let mesh = CatMesh.mesh(for: breed)
            let palette = Skeleton(Pose(), breed: breed).palette
            var edges = [SIMD2<Int>: Int]()
            var used = Set<Int>()
            for f in mesh.faces {
                for (a, b) in [(f.a, f.b), (f.b, f.c), (f.c, f.a)] {
                    XCTAssertTrue(mesh.vertices.indices.contains(a))
                    XCTAssertNotEqual(a, b)
                    edges[SIMD2(min(a, b), max(a, b)), default: 0] += 1
                }
            }
            for (edge, count) in edges where count != 2 {
                XCTFail("\(breed) edge at \(mesh.vertices[edge.x].rest) to \(mesh.vertices[edge.y].rest) has \(count) faces")
            }
            for vertex in mesh.vertices {
                let w = vertex.weights
                XCTAssertTrue((0...1).contains(w.blend))
                XCTAssertTrue(palette.indices.contains(w.first) && palette.indices.contains(w.second))
                if w.blend < 1 { used.insert(w.first) }
                if w.blend > 0 { used.insert(w.second) }
            }
            XCTAssertEqual(used, Set(palette.indices))
        }
    }

    func testFionaEarsStayInsideOutlineDuringPounce() {
        let mesh = CatMesh.fiona
        let ears = mesh.vertices.filter { $0.weights.second == 3 || $0.weights.second == 4 }
        XCTAssertFalse(ears.isEmpty)
        var top = 0.0
        for step in 0..<72 {
            var pose = Pose()
            pose.yaw = Double(step) * .pi / 36
            pose.pounce = 1
            pose.time = 1.8
            let rig = Skeleton(pose, breed: .fiona)
            let palette = rig.palette
            for vertex in ears {
                top = min(top, vertex.weights.deform(vertex.rest, palette).screen.y)
            }
        }
        // Reserve space for the rim and the transparent edge in the Metal pass.
        XCTAssertGreaterThan(top, -Double(MeshRenderer.extent) / 2 + 5)
    }

    func testFionaKeepsHerMarkingsAndClosesHerEyes() {
        var pose = Pose()
        pose.yaw = 0
        func frame(_ coat: Coat) -> [Int] {
            MeshRenderer(Skeleton(pose, breed: .fiona), pose: pose, coat: coat, density: 2).pigment
        }
        let awake = frame(.marmalade)
        XCTAssertEqual(awake, frame(.tuxedo))
        for color in [0xE4A568, 0x203958, 0xFFDC83, 0x251E29, 0xEDAB93, 0x24182A] {
            XCTAssertTrue(awake.contains(color), "Missing color \(String(color, radix: 16))")
        }
        pose.sleep = 1
        XCTAssertFalse(frame(.marmalade).contains(0x24182A))
    }

    func testEveryLegAndTailJointMatchesSkinnedBindPoint() {
        var pose = Pose()
        pose.yaw = 2.1
        pose.stride = 1.3
        pose.gait = 1
        pose.reach = 0.8
        pose.target = V2(-25, 3)
        let rig = Skeleton(pose)
        let palette = rig.palette
        for (i, leg) in rig.legs.enumerated() {
            let root = Bind.root(i)
            let half = V3(0, (21 - root.y) / 2, 0)
            let joint = root + half
            let end = joint + half
            let w = Bind.weights(at: joint)
            XCTAssertGreaterThan(w.blend, 0)
            XCTAssertLessThan(w.blend, 1)
            XCTAssertLessThan((w.deform(joint, palette) - leg.elbow).length, 1e-7)
            XCTAssertLessThan((Bind.weights(at: end).deform(end, palette) - leg.paw).length, 1e-7)
        }
        for (i, joint) in rig.tail.enumerated() {
            let rest = Bind.tail - V3(0, 0, 3.8 * Double(i))
            XCTAssertLessThan((Bind.weights(at: rest).deform(rest, palette) - joint).length, 1e-7)
        }
    }

    func testFoldHasForwardDroopingTipsAndWiderCheeks() {
        for side in [-1.0, 1.0] {
            let tip = Breed.fold.earTip(side)
            XCTAssertGreaterThan(tip.z, Breed.shorthair.earTip(side).z + 9)
            let ear = CatMesh.fold.vertices.filter { $0.weights.second == (side < 0 ? 3 : 4) }
            let ridge = ear.map { $0.rest.y - Bind.head.y }.min()!
            XCTAssertLessThan(ridge, tip.y - 8)
        }
        XCTAssertGreaterThan(Breed.fold.headSize.x, Breed.shorthair.headSize.x)
    }

    func testEyesOccludedByHeadDuringRotation() {
        for breed in Breed.allCases {
            func pupilPixels(_ degrees: Double) -> Int {
                var pose = Pose()
                pose.yaw = degrees * .pi / 180
                let rig = Skeleton(pose, breed: breed)
                let frame = MeshRenderer(rig, pose: pose, coat: .tuxedo, density: 2)
                return frame.pigment.filter { $0 == 0x24182A }.count
            }
            let front = pupilPixels(0)
            XCTAssertGreaterThan(front, 100)
            for side in [-1.0, 1.0] {
                let profile = pupilPixels(side * 90)
                XCTAssertGreaterThan(profile, 0)
                XCTAssertLessThan(profile, front / 2)
                XCTAssertEqual(pupilPixels(side * 145), 0)
            }
            XCTAssertEqual(pupilPixels(180), 0)
        }
    }
}
