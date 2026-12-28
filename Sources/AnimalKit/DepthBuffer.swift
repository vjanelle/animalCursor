import CoreGraphics
import Foundation

/// Clip strokes in the optional skeleton overlay at bone crossings.
/// The cat itself uses MeshRenderer's triangle depth buffer.
final class DepthBuffer {
    private let samples = 3
    private let extent = 56
    private let side: Int
    private var surface: [Float]
    private var part: [Float]
    private var x0: Int
    private var y0: Int
    private var x1 = 0
    private var y1 = 0

    init() {
        side = 2 * extent * samples
        x0 = side
        y0 = side
        surface = .init(repeating: -.infinity, count: side * side)
        part = .init(repeating: -.infinity, count: side * side)
    }

    // All segments in a single part contribute to the same front surface.
    // Maximize depth over the spheres swept along each 3D bone, including
    // end caps and the case where the bone points straight at the camera.
    func capsule(_ start: V3, _ end: V3, radius: Double, thickness: Double = 1) {
        let a = start.screen, b = end.screen
        let v = b - a
        let length = v.length
        let dz = (end.depth - start.depth) / thickness
        let axis = length > 0.00001 ? v / length : V2.zero
        let slope = dz / max(0.00001, hypot(length, dz))
        let originDepth = start.depth
        raster(from: a, to: b, padding: radius) { pixel in
            let delta = pixel - a
            let along = (delta * axis).sum()
            let d2 = (delta * delta).sum()
            let height2 = radius * radius - d2 + along * along
            guard height2 >= 0 else { return -.infinity }
            guard length > 0.00001 else { return max(originDepth, end.depth) + thickness * sqrt(height2) }
            let nearest = min(length, max(0, along + slope * sqrt(height2)))
            let h2 = height2 - (nearest - along) * (nearest - along)
            guard h2 >= 0 else { return -.infinity }
            return originDepth + thickness * (dz * nearest / length + sqrt(h2))
        }
    }

    func ellipsoid(_ center: V3, width: Double, height: Double, depth: Double, angle: Double = 0) {
        let origin = center.screen
        let axis = V2(cos(angle), sin(angle))
        let normal = V2(-axis.y, axis.x)
        raster(from: origin, to: origin, padding: max(width, height)) { pixel in
            let offset = pixel - origin
            let x = (offset * axis).sum() / width
            let y = (offset * normal).sum() / height
            let h2 = 1 - x * x - y * y
            return h2 < 0 ? -.infinity : center.depth + depth * sqrt(h2)
        }
    }

    private func raster(from a: V2, to b: V2, padding: Double, depth: (V2) -> Double) {
        let scale = Double(samples)
        let half = Double(extent)
        let left = max(0, Int((min(a.x, b.x) - padding + half) * scale))
        let top = max(0, Int((min(a.y, b.y) - padding + half) * scale))
        let right = min(side, Int(ceil((max(a.x, b.x) + padding + half) * scale)))
        let bottom = min(side, Int(ceil((max(a.y, b.y) + padding + half) * scale)))
        guard right > left, bottom > top else { return }
        // Include the antialiased fringe of a hidden stroke in the clip.
        x0 = min(x0, max(0, left - samples))
        y0 = min(y0, max(0, top - samples))
        x1 = max(x1, min(side, right + samples))
        y1 = max(y1, min(side, bottom + samples))
        for y in top..<bottom {
            for x in left..<right {
                let p = (V2(Double(x), Double(y)) + 0.5) / scale - half
                let i = y * side + x
                part[i] = max(part[i], Float(depth(p)))
            }
        }
    }

    /// Return runs of hidden samples as a single even-odd clip, keeping curves
    /// and outlines crisp everywhere outside intersections.
    func commit() -> [CGRect] {
        guard x1 > x0, y1 > y0 else { return [] }
        let step = 1.0 / Double(samples)
        var hidden = [CGRect]()
        for y in y0..<y1 {
            var start = -1
            for x in x0...x1 {
                if x < x1 {
                    let i = y * side + x
                    let z = part[i]
                    part[i] = -.infinity
                    if z < surface[i] {
                        if start < 0 { start = x }
                        continue
                    }
                    surface[i] = z
                }
                if start >= 0 {
                    hidden.append(CGRect(x: Double(start) * step - Double(extent),
                                         y: Double(y) * step - Double(extent),
                                         width: Double(x - start) * step, height: step))
                    start = -1
                }
            }
        }
        x0 = side
        y0 = side
        x1 = 0
        y1 = 0
        return hidden
    }

    func paint(in context: CGContext, _ draw: () -> Void) {
        let hidden = commit()
        guard !hidden.isEmpty else { draw(); return }
        context.saveGState()
        context.addRect(CGRect(x: -extent, y: -extent, width: extent * 2, height: extent * 2))
        context.addRects(hidden)
        context.clip(using: .evenOdd)
        draw()
        context.restoreGState()
    }
}
