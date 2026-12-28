import Foundation

package enum Breed: String, CaseIterable, Sendable {
    case shorthair = "Shorthair"
    case fold = "Scottish Fold"
    case fiona = "Fiona"

    var headSize: V3 {
        switch self {
        case .shorthair: V3(17.9, 15, 14.9)
        case .fold: V3(19.2, 16.0, 15.6)
        case .fiona: V3(14.8, 12.8, 12.4)
        }
    }

    var tailLink: Double { self == .fiona ? 2.75 : 3.8 }

    func earTip(_ side: Double) -> V3 {
        switch self {
        case .shorthair: V3(14.6 * side, -23.2, -1.6)
        case .fold: V3(13.2 * side, -6.4, 11.0)
        case .fiona: V3(18.5 * side, -25.7, -1.6)
        }
    }
}

extension V3 {
    func dot(_ v: V3) -> Double { (self * v).sum() }
    func cross(_ v: V3) -> V3 {
        V3(y * v.z - z * v.y, z * v.x - x * v.z, x * v.y - y * v.x)
    }
}

/// Affine map from a bone's bind frame to its current pose.
struct SkinTransform {
    let x, y, z, translation: V3

    init(_ x: V3, _ y: V3, _ z: V3, at origin: V3, bind: V3 = .zero) {
        self.x = x
        self.y = y
        self.z = z
        translation = origin - x * bind.x - y * bind.y - z * bind.z
    }

    func apply(_ p: V3) -> V3 { translation + x * p.x + y * p.y + z * p.z }

    func shifted(_ delta: V3) -> Self {
        Self(x, y, z, at: translation + delta)
    }
}

struct Weights: Sendable {
    let first, second: Int
    let blend: Double

    init(_ first: Int, _ second: Int? = nil, _ blend: Double = 0) {
        self.first = first
        self.second = second ?? first
        self.blend = blend
    }

    func deform(_ p: V3, _ palette: [SkinTransform]) -> V3 {
        let a = palette[first].apply(p)
        if blend == 0 { return a }
        return a + (palette[second].apply(p) - a) * blend
    }
}

enum Bind {
    static let hip = V3(0, 7, -10)
    static let chest = V3(0, 4, 5)
    static let head = V3(0, -9, 11)
    static let tail = V3(0, 7, -16)
    static func root(_ i: Int) -> V3 {
        (i < 2 ? hip : chest) + V3(i % 2 == 0 ? -6 : 6, 0, 0)
    }
    static func leg(_ i: Int) -> Int { 5 + i * 3 }
    static let tailBone = 17
    static let jawBone = tailBone + 9

    static func weights(at p: V3, breed: Breed = .shorthair) -> Weights {
        let tailDistance = (tail.z - p.z) / breed.tailLink
        if tailDistance > 0 {
            let index = min(8, Int(tailDistance))
            let t = tailDistance - Double(index)
            return Weights(index == 0 ? 0 : tailBone + index - 1, tailBone + index, smooth(t))
        }
        let i = (p.z > -2.5 ? 2 : 0) + (p.x > 0 ? 1 : 0)
        let base = root(i)
        let knee = (base.y + 21) * 0.5
        let axis = V2(p.x - base.x, p.z - base.z)
        if axis.length < 6.6 && p.y > base.y {
            let upper = leg(i)
            if p.y < knee - 2.2 {
                let mix = smooth((p.y - base.y) / (knee - base.y - 2.2))
                return Weights(i < 2 ? 0 : 1, upper, mix * smooth((6.6 - axis.length) / 1.9))
            }
            if p.y < 17.5 {
                return Weights(upper, upper + 1, smooth((p.y - knee + 2.2) / 4.4))
            }
            return Weights(upper + 1, upper + 2, smooth((p.y - 17.5) / 3.5))
        }
        return Weights(0, 1, smooth((p.z + 10) / 15))
    }
}

extension Skeleton {
    var palette: [SkinTransform] {
        let down = V3(0, 1, 0)
        let headFrame = SkinTransform(earAxis, headDown, headForward, at: head, bind: Bind.head)
        var transforms = [
            SkinTransform(right, down, forward, at: hip, bind: Bind.hip),
            SkinTransform(right, down, forward, at: chest, bind: Bind.chest),
            headFrame
        ]
        for (i, tip) in ears.enumerated() {
            let rest = Bind.head + breed.earTip(i == 0 ? -1 : 1)
            transforms.append(headFrame.shifted(tip - headFrame.apply(rest)))
        }

        for (i, leg) in legs.enumerated() {
            let root = Bind.root(i)
            let half = (21 - root.y) / 2
            func segment(_ a: V3, _ b: V3, _ bind: V3) -> SkinTransform {
                let axis = (b - a).unit
                // Shortest rotation taking the bind direction (+Y) to the bone.
                let x = axis.y < -0.9999 ? right : right - (down + axis) * (right.dot(axis) / (1 + axis.y))
                return SkinTransform(x, (b - a) / half, x.cross(axis), at: a, bind: bind)
            }
            transforms.append(segment(leg.root, leg.elbow, root))
            transforms.append(segment(leg.elbow, leg.paw, root + down * half))
            transforms.append(SkinTransform(right, down, forward, at: leg.paw, bind: root + down * (2 * half)))
        }

        // Transport the tail frame along the curve so its rings don't twist at a bend.
        var lateral = right
        for i in 0..<(tail.count - 1) {
            let axis = (tail[i] - tail[i + 1]).unit
            lateral = (lateral - axis * lateral.dot(axis)).unit
            transforms.append(SkinTransform(lateral, axis.cross(lateral), axis,
                                           at: tail[i], bind: Bind.tail - V3(0, 0, breed.tailLink * Double(i))))
        }
        if breed == .fiona {
            transforms.append(headFrame.shifted((headDown * 3.3 - headForward * 0.6) * jawOpen))
        }
        return transforms
    }
}
