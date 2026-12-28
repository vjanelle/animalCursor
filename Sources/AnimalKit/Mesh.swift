import Foundation

/// Shared indexed geometry, built once in bind space. Rest coordinates also
/// serve as solid texture coordinates, so markings stay attached during motion.
struct CatMesh: Sendable {
    enum Surface: Int, Sendable { case body, head, ear, nose, collar, tag }
    struct Vertex: Sendable {
        let rest: V3
        let weights: Weights
    }
    struct Triangle: Sendable {
        let a, b, c: Int
        let surface: Surface
    }

    static let shorthair = CatMesh(.shorthair)
    static let fold = CatMesh(.fold)
    static let fiona = CatMesh(.fiona)

    static func mesh(for breed: Breed) -> CatMesh {
        switch breed {
        case .shorthair: .shorthair
        case .fold: .fold
        case .fiona: .fiona
        }
    }
    private(set) var vertices = [Vertex]()
    private(set) var faces = [Triangle]()

    private init(_ breed: Breed) {
        body(breed)
        head(breed)
        if breed == .fiona {
            fionaDetails()
        } else {
            ear(breed, side: -1)
            ear(breed, side: 1)
        }
    }

    private mutating func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ surface: Surface) {
        if a != b { faces.append(Triangle(a: a, b: b, c: c, surface: surface)) }
        if c != d { faces.append(Triangle(a: a, b: c, c: d, surface: surface)) }
    }

    private static func field(_ p: V3, _ breed: Breed) -> Double {
        func union(_ a: Double, _ b: Double, _ k: Double) -> Double {
            let h = max(0, k - abs(a - b))
            return min(a, b) - h * h / (4 * k)
        }
        let along = min(1, max(0, (p.z + 10) / 15))
        let spine = Bind.hip + (Bind.chest - Bind.hip) * along
        let torso = ((p - spine) * V3(1, 1.18, 1)).length - (10.6 - along * 0.8)
        let length = breed.tailLink * 9
        let alongTail = min(length, max(0, Bind.tail.z - p.z))
        let tail = p - Bind.tail + V3(0, 0, alongTail)
        let radius = breed == .fiona ? 3.15 - 1.95 * alongTail / length : 4.1
        var d = union(torso, tail.length - radius, 2.5)
        for root in [Bind.chest, Bind.hip] {
            let q = V3(abs(p.x) - 6, p.y, p.z - root.z)
            let taper = breed == .fiona ? 0.7 * smooth((p.y - 12) / 6) : 0
            let leg = V3(q.x, p.y - min(21, max(root.y, p.y)), q.z).length - (3.65 - taper)
            let paw = V3(q.x, (p.y - 21) * 1.31, (q.z - 0.8) * 0.91).length - 4.55
            d = union(d, union(leg, paw, 1.5), 2.4)
        }
        return d
    }

    /// Surface nets. One shared vertex per crossing cell, one quad around
    /// each crossing edge. The torso, four legs, paws and tail form one skin.
    private mutating func body(_ breed: Breed) {
        let nx = 23, ny = 27, nz = 53
        let row = nx, plane = nx * ny
        let pitch = 1.5
        let origin = V3(-16.5, -11, -57)
        let count = plane * nz
        var sample = [Double](repeating: 0, count: count)
        var ids = [Int](repeating: -1, count: count)
        func position(_ x: Int, _ y: Int, _ z: Int) -> V3 {
            origin + V3(Double(x), Double(y), Double(z)) * pitch
        }
        for z in 0..<nz {
            for y in 0..<ny {
                for x in 0..<nx {
                    sample[x + y * row + z * plane] = Self.field(position(x, y, z), breed)
                }
            }
        }
        let offsets = [1, row, plane]
        let axes = [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)]
        for z in 0..<(nz - 1) {
            for y in 0..<(ny - 1) {
                for x in 0..<(nx - 1) {
                    let i = x + y * row + z * plane
                    if abs(sample[i]) > 4 { continue }
                    var sum = V3.zero
                    var hits = 0.0
                    for axis in 0..<3 {
                        let a = (axis + 1) % 3, b = (axis + 2) % 3
                        for u in 0...1 {
                            for v in 0...1 {
                                let j = i + u * offsets[a] + v * offsets[b]
                                let lo = sample[j], hi = sample[j + offsets[axis]]
                                if (lo < 0) == (hi < 0) { continue }
                                sum += axes[a] * Double(u) + axes[b] * Double(v)
                                sum += axes[axis] * (lo / (lo - hi))
                                hits += 1
                            }
                        }
                    }
                    if hits == 0 { continue }
                    let p = position(x, y, z) + sum * (pitch / hits)
                    ids[i] = vertices.count
                    vertices.append(Vertex(rest: p, weights: Bind.weights(at: p, breed: breed)))
                    for axis in 0..<3 where (sample[i] < 0) != (sample[i + offsets[axis]] < 0) {
                        let a = offsets[(axis + 1) % 3], b = offsets[(axis + 2) % 3]
                        quad(ids[i], ids[i - a], ids[i - a - b], ids[i - b], .body)
                    }
                }
            }
        }
    }

    /// Closed rings with a single shared vertex at each pole.
    private mutating func shell(_ surface: Surface, rings: Int, sides: Int,
                                vertex: (Double, Double) -> Vertex) {
        var last = [Int]()
        for i in 0...rings {
            let pole = i == 0 || i == rings
            var ring = [Int]()
            for j in 0..<sides {
                if pole && j > 0 { ring.append(ring[0]); continue }
                ring.append(vertices.count)
                vertices.append(vertex(Double(i) / Double(rings), 2 * .pi * Double(j) / Double(sides)))
            }
            if i > 0 {
                for j in 0..<sides {
                    let k = (j + 1) % sides
                    quad(last[j], last[k], ring[k], ring[j], surface)
                }
            }
            last = ring
        }
    }

    private mutating func head(_ breed: Breed) {
        let size = breed.headSize
        shell(.head, rings: 28, sides: 56) { t, angle in
            let lat = Double.pi * (t - 0.5)
            let taper = breed == .fiona ? -0.08 : (breed == .fold ? 0.085 : 0.055)
            let width = 1 + taper * sin(2 * lat)
            let x = size.x * sin(angle) * cos(lat) * width
            let y = size.y * sin(lat)
            var z = size.z * cos(angle) * cos(lat)
            if z > 0 && breed == .fiona {
                // Extend the bridge and jaw together. Keep the brow behind the nose.
                let d = x * x / 39 + (y - 5.8) * (y - 5.8) / 31
                z += 8.8 * exp(-d * d) * smooth(z / 5)
            } else if z > 0 {
                let dy = y - 4
                z += 2.5 * exp(-x * x / 46 - dy * dy / 17)
                let cheek = abs(x) - 5
                z += 0.85 * exp(-cheek * cheek / 20 - dy * dy / 23)
            }
            let rest = Bind.head + V3(x, y, z)
            if breed == .fiona && z > 8 && y > 5 {
                let lip = 8.1 - 0.075 * x * x
                let jaw = smooth((z - 8) / 6) * smooth((y - lip + 0.6) / 1.2)
                return Vertex(rest: rest, weights: Weights(2, Bind.jawBone, jaw))
            }
            return Vertex(rest: rest, weights: Weights(2))
        }
    }

    private mutating func fionaDetails() {
        for side in [-1.0, 1.0] {
            let tip = Breed.fiona.earTip(side)
            let base = V3(side * 8, -4, -1)
            shell(.ear, rings: 22, sides: 32) { t, angle in
                let center = base + (tip - base) * t
                let span = sqrt(4 * t * (1 - t)) * (1.22 - 0.51 * t)
                let w = cos(angle) * span
                let cup = 2.5 * sin(angle) * span + 2.4 * w * w - 1.6 * w
                let offset = V3(side * 6.1 * w, 2.95 * w, cup)
                let weights = Weights(2, side < 0 ? 3 : 4, smooth(t))
                return Vertex(rest: Bind.head + center + offset, weights: weights)
            }
        }
        shell(.nose, rings: 12, sides: 24) { t, angle in
            let lat = Double.pi * (t - 0.5)
            let width = 3.4 - 0.72 * sin(lat)
            let offset = V3(width * cos(lat) * sin(angle), 2.45 * sin(lat), 2.45 * cos(lat) * cos(angle))
            return Vertex(rest: Bind.head + V3(0, 4.3, 19.2) + offset, weights: Weights(2))
        }
        // The band and tag follow the chest, independent of head tilt.
        shell(.collar, rings: 6, sides: 48) { t, angle in
            let r = min(1, min(t, 1 - t) * 6)
            let height = (t - 0.5) * 5.7
            let front = cos(angle) * 10.7 * r
            let offset = V3(11 * r * sin(angle), height + 0.38 * front, front - 0.38 * height)
            return Vertex(rest: V3(0, 2, 6) + offset, weights: Weights(1))
        }
        shell(.tag, rings: 10, sides: 20) { t, angle in
            let lat = Double.pi * (t - 0.5)
            let offset = V3(2.3 * sin(angle) * cos(lat), 2.6 * sin(lat), 0.9 * cos(angle) * cos(lat))
            return Vertex(rest: V3(0, 9.4, 16.7) + offset, weights: Weights(1))
        }
    }

    private mutating func ear(_ breed: Breed, side: Double) {
        let tip = breed.earTip(side)
        let fold = breed == .fold
        let base = V3(side * 10, -8, fold ? -4 : -1)
        let a = V3(side * 13, -19.2, -1)
        let b = V3(side * 15, -16.5, 10)
        shell(.ear, rings: 17, sides: 24) { t, angle in
            let s = 1 - t
            var center = base * s + tip * t
            var outward = V3(0, 0, 1)
            if fold {
                center = base * (s*s*s) + a * (3*t*s*s) + b * (3*s*t*t) + tip * (t*t*t)
                let tangent = (a - base) * (s*s) + (b - a) * (2*t*s) + (tip - b) * (t*t)
                outward = V3(0, tangent.z, -tangent.y).unit
            }
            let radius = min(1, t * 10) * (fold ? pow(1 - t*t, 0.72) * (1 - 0.22*t) : pow(s, 0.72))
            let offset = V3((fold ? 7.0 : 8.0) * cos(angle), 0, 0) + outward * ((fold ? 2.45 : 4.2) * sin(angle))
            let weights = Weights(2, side < 0 ? 3 : 4, smooth(t))
            return Vertex(rest: Bind.head + center + offset * radius, weights: weights)
        }
    }
}

extension Skeleton {
    /// Only queried on mouse-down, when the selected paw cannot reach.
    /// Test the projected triangles directly. No color buffer, depth buffer
    /// or GPU readback is needed to find out if any surface covers one point.
    func covers(_ point: V2, pose: Pose) -> Bool {
        guard point.length <= Double(MeshRenderer.extent) / 2 else { return false }
        let tuck = abs(sin(pose.roll / 2))
        let angle = pose.roll + pose.dizzy * sin(pose.time * 8) * 0.16
        let p = point + V2(0, 6 * tuck)
        let x = (p.x * cos(angle) + p.y * sin(angle)) / (1 - 0.1 * tuck)
        let y = (p.y * cos(angle) - p.x * sin(angle)) / (1 - 0.19 * tuck)
        let q = V2(x, y)
        let mesh = CatMesh.mesh(for: breed)
        let transforms = palette
        let points = mesh.vertices.map { $0.weights.deform($0.rest, transforms).screen - q }
        let margin = 2.5
        func cross(_ a: V2, _ b: V2) -> Double { a.x * b.y - a.y * b.x }
        func nearEdge(_ a: V2, _ b: V2) -> Bool {
            let ab = b - a
            let t = -(a * ab).sum() / max(1e-12, (ab * ab).sum())
            let closest = a + ab * min(1, max(0, t))
            return (closest * closest).sum() <= margin * margin
        }
        for face in mesh.faces {
            let a = points[face.a], b = points[face.b], c = points[face.c]
            if min(a.x, b.x, c.x) > margin || max(a.x, b.x, c.x) < -margin ||
               min(a.y, b.y, c.y) > margin || max(a.y, b.y, c.y) < -margin { continue }
            let ab = cross(a, b), bc = cross(b, c), ca = cross(c, a)
            if min(ab, bc, ca) > 0 || max(ab, bc, ca) < 0 ||
               nearEdge(a, b) || nearEdge(b, c) || nearEdge(c, a) { return true }
        }
        return false
    }
}
