import CoreGraphics
import Foundation

/// Small orthographic software rasterizer for the transparent AppKit panel.
/// Higher depth is nearer. All surfaces compete in the same per-sample buffer.
struct MeshRenderer {
    let width: Int
    let density: Int
    private(set) var depth: [Double]
    private(set) var pigment: [Int]
    static let extent = 112

    init(_ rig: Skeleton, pose: Pose, coat: Coat, density: Int = 3, headOnly: Bool = false) {
        self.density = density
        width = Self.extent * density
        depth = .init(repeating: -.infinity, count: width * width)
        pigment = .init(repeating: 0, count: width * width)
        let mesh = CatMesh.mesh(for: rig.breed)
        let palette = rig.palette
        let markings = Markings(coat, rig.breed, pose)
        let center = Double(width) / 2 - 0.5
        let points = mesh.vertices.map { vertex -> V3 in
            let world = vertex.weights.deform(vertex.rest, palette)
            let screen = world.screen * Double(density)
            return V3(screen.x + center, screen.y + center, world.depth)
        }
        for f in mesh.faces {
            if headOnly && f.surface == .body { continue }
            let a = points[f.a], b = points[f.b], c = points[f.c]
            let ab = b - a, ac = c - a
            let area = ab.x * ac.y - ab.y * ac.x
            if abs(area) < 0.00001 { continue }
            let x0 = max(0, Int(ceil(min(a.x, b.x, c.x))))
            let x1 = min(width - 1, Int(max(a.x, b.x, c.x)))
            let y0 = max(0, Int(ceil(min(a.y, b.y, c.y))))
            let y1 = min(width - 1, Int(max(a.y, b.y, c.y)))
            if x0 > x1 || y0 > y1 { continue }
            let origin = mesh.vertices[f.a].rest
            let du = mesh.vertices[f.b].rest - origin
            let dv = mesh.vertices[f.c].rest - origin
            let ux = ac.y / area, uy = -ac.x / area, vx = -ab.y / area, vy = ab.x / area
            for y in y0...y1 {
                let dy = Double(y) - a.y
                var index = y * width + x0
                var u = (Double(x0) - a.x) * ux + dy * uy
                var v = (Double(x0) - a.x) * vx + dy * vy
                for _ in x0...x1 {
                    if u >= -1e-8 && v >= -1e-8 && u + v <= 1.00000001 {
                        let z = a.z + ab.z * u + ac.z * v
                        if z > depth[index] {
                            depth[index] = z
                            pigment[index] = markings.color(f.surface, origin + du * u + dv * v)
                        }
                    }
                    u += ux
                    v += vx
                    index += 1
                }
            }
        }
    }

    func draw(in c: CGContext) {
        guard let bitmap = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                                     bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt32.self) else { return }
        pixels.initialize(repeating: 0, count: width * width)
        let ink = UInt32(0x332334FF).bigEndian
        let cream = UInt32(0xFFF3DAFF).bigEndian
        // Distance to silhouette in thirds of a sample. Two chamfer sweeps
        // give the whole character a continuous border, including the ears.
        var distance = pigment.map { $0 == 0 ? 255 : 0 }
        for i in (width + 1)..<(distance.count - width - 1) where distance[i] != 0 {
            distance[i] = min(255, min(distance[i - 1], distance[i - width]) + 3,
                              min(distance[i - width - 1], distance[i - width + 1]) + 4)
        }
        let r = max(1, density)
        for i in stride(from: distance.count - width - 2, through: width + 1, by: -1) {
            if distance[i] != 0 {
                distance[i] = min(distance[i], min(distance[i + 1], distance[i + width]) + 3,
                                  min(distance[i + width + 1], distance[i + width - 1]) + 4)
                if distance[i] <= 7 * r { pixels[i] = distance[i] <= 4 * r ? ink : cream }
                continue
            }
            guard i >= r * width && i < distance.count - r * width else { continue }
            let z = depth[i]
            let left = depth[i - r], right = depth[i + r], up = depth[i - r * width], down = depth[i + r * width]
            if max(left, right, up, down) > z + 6.5 {
                pixels[i] = ink
                continue
            }
            // Gradient of the visible surface, with a soft key from above left.
            let dx = right.isFinite && left.isFinite ? right - left : 0
            let dy = up.isFinite && down.isFinite ? down - up : 0
            let light = (1.4 + 0.34 * dx + 0.68 * dy) / sqrt(4 + dx * dx + dy * dy)
            let factor = 0.87 + 0.18 * light
            let rgb = pigment[i]
            func channel(_ n: Int) -> UInt32 { UInt32(min(255, Double(n & 255) * factor)) }
            let rgba = channel(rgb >> 16) << 24 | channel(rgb >> 8) << 16 | channel(rgb) << 8 | 255
            pixels[i] = rgba.bigEndian
        }
        guard let image = bitmap.makeImage() else { return }
        c.saveGState()
        c.scaleBy(x: 1, y: -1)
        c.interpolationQuality = .high
        let size = CGFloat(Self.extent)
        c.draw(image, in: CGRect(x: -size / 2, y: -size / 2, width: size, height: size))
        c.restoreGState()
    }
}
