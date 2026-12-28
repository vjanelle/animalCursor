import XCTest
import CoreGraphics
@testable import AnimalKit

final class DepthBufferTests: XCTestCase {
    private func point(_ x: Double, _ y: Double, _ z: Double) -> V3 {
        Camera.unproject(V2(x, y), depth: z)
    }

    func testOneBoneCanPassFromBehindToInFront() {
        for reverse in [false, true] {
            let buffer = DepthBuffer()
            buffer.ellipsoid(.zero, width: 14, height: 10, depth: 3)
            XCTAssertTrue(buffer.commit().isEmpty)
            let a = point(-10, 0, -10), b = point(10, 0, 10)
            buffer.capsule(reverse ? b : a, reverse ? a : b, radius: 1.5)
            let clip = buffer.commit()
            XCTAssertTrue(clip.contains { $0.contains(CGPoint(x: -6.1, y: 0.1)) })
            XCTAssertFalse(clip.contains { $0.contains(CGPoint(x: 6.1, y: 0.1)) })
            // Outside the hidden stroke, its antialiased edge must not leak through.
            XCTAssertTrue(clip.contains { $0.contains(CGPoint(x: -6.1, y: 1.8)) })
        }
    }

    func testHeadCoversElbowButNotReachingPaw() {
        var pose = Pose()
        pose.yaw = 1.18
        pose.reach = 1
        pose.selectedSide = 1 // Exercise the far arm in the diagnostic depth buffer.
        pose.target = V2(13, 17)
        let rig = Skeleton(pose)
        let arm = rig.legs.first(where: { $0.reaching })!
        let buffer = DepthBuffer()
        buffer.ellipsoid(rig.head, width: 19.45, height: 16.25, depth: 16)
        _ = buffer.commit()
        buffer.capsule(arm.root, arm.elbow, radius: 4.55)
        buffer.capsule(arm.elbow, arm.paw, radius: 4.55)
        let clip = buffer.commit()
        XCTAssertTrue(clip.contains { $0.contains(arm.elbow.screen.point) })
        XCTAssertFalse(clip.contains { $0.contains(arm.paw.screen.point) })
    }

    func testEndOnBoneUsesNearCapAndClearsPreviousPart() {
        let buffer = DepthBuffer()
        buffer.capsule(point(0, 0, 6), point(0, 0, -6), radius: 2)
        _ = buffer.commit()
        buffer.capsule(.zero, .zero, radius: 2)
        XCTAssertTrue(buffer.commit().contains { $0.contains(CGPoint(x: 0.1, y: 0.1)) })
        buffer.ellipsoid(point(0, 0, 10), width: 5, height: 4, depth: 2)
        XCTAssertTrue(buffer.commit().isEmpty)
        XCTAssertTrue(buffer.commit().isEmpty)
    }
}

