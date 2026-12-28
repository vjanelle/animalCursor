import XCTest
import Metal
@testable import AnimalKit

final class MetalRendererTests: XCTestCase {
    func testGPUAgainstReferenceSilhouette() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("No Metal device exposed in this environment")
        }
        let renderer = try MetalRenderer()
        let side = MeshRenderer.extent * 2
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let target = renderer.device.makeTexture(descriptor: descriptor) else {
            throw XCTSkip("Shared Metal textures unavailable")
        }
        let cases: [(Breed, Double)] = [(.shorthair, 0), (.fold, -1.4), (.shorthair, 3.14),
                                       (.fold, 0.8), (.shorthair, 1.5), (.fiona, 0),
                                       (.fiona, -1.4), (.fiona, 3.14), (.fiona, 0.8), (.fiona, 1.1)]
        for (index, (breed, yaw)) in cases.enumerated() {
            var pose = Pose()
            pose.time = 0.4
            pose.yaw = yaw
            pose.sleep = yaw == 0.8 ? 1 : 0
            if yaw == 1.1 {
                pose.play = 1
                pose.jawOpen = 1
                pose.tug = -0.75
            }
            let command = try renderer.encode(pose, breed: breed, coat: .marmalade, pixelsPerPoint: 2,
                                              bones: index == 4, to: target)
            command.commit()
            command.waitUntilCompleted()
            XCTAssertEqual(command.status, .completed, String(describing: command.error))
            var pixels = [UInt32](repeating: 0, count: side * side)
            pixels.withUnsafeMutableBytes {
                target.getBytes($0.baseAddress!, bytesPerRow: side * 4,
                                from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            let reference = MeshRenderer(Skeleton(pose, breed: breed), pose: pose, coat: .marmalade, density: 2)
            var covered = 0, missing = 0, opaque = 0
            for i in pixels.indices {
                let alpha = pixels[i] >> 24
                if alpha > 230 { opaque += 1 }
                if reference.pigment[i] != 0 {
                    covered += 1
                    if alpha < 230 { missing += 1 }
                }
            }
            XCTAssertEqual(pixels[0], 0)
            XCTAssertGreaterThan(covered, 2000)
            XCTAssertLessThan(missing, covered / 100)
            XCTAssertLessThan(opaque, covered * 2)
            if breed == .fiona && yaw == 0 {
                // A silhouette alone cannot detect a cat coat on Fiona's mesh.
                let blue = pixels.filter { ($0 & 255) > (($0 >> 16) & 255) + 30 }
                XCTAssertGreaterThan(blue.count, 80)
            }
        }
    }
}
