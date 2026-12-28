import Foundation

/// Pigment evaluated at a triangle's interpolated bind coordinate. No camera
/// angle or screen-space masking is involved in the placement of the eyes.
struct Markings {
    let coat: Coat
    let breed: Breed
    let open: Double
    let cream = 0xFFF3DA
    let dark = 0x2B1C2F

    init(_ coat: Coat, _ breed: Breed, _ pose: Pose) {
        self.coat = coat
        self.breed = breed
        let phase = (pose.time + 0.7).truncatingRemainder(dividingBy: 3.9)
        open = (1 - pose.sleep) * smooth(abs(phase - 2) / 0.105)
    }

    func color(_ surface: CatMesh.Surface, _ rest: V3) -> Int {
        if breed == .fiona { return fiona(surface, rest) }
        if surface == .body {
            if rest.y > 18.6 || rest.z < -45 { return cream }
            if rest.z < -19 {
                let ring = (-rest.z - 14).truncatingRemainder(dividingBy: 9)
                return ring < 2.6 ? coat.stripe : coat.fur
            }
            if rest.z > 8 && abs(rest.x) < 7.2 && rest.y < 14 { return cream }
            if rest.y < 6 && abs(rest.z + 5 - 0.12 * rest.y) < 2 - 0.14 * rest.y { return coat.stripe }
            return coat.fur
        }
        let p = rest - Bind.head
        let x = abs(p.x), y = p.y, z = p.z
        if surface == .ear {
            if breed == .fold {
                if y > -9.5 && z > 4 { return coat.stripe }
                return coat.fur
            }
            let width = (y + 20.8) * 0.41
            let dx = abs(x - 14.2 + 0.28 * (y + 21))
            if z > -1 && dx < width && y < -10.7 { return 0xF49093 }
            return coat.fur
        }
        if z < 0 {
            if y < 6 - x * 0.37 && (x < 1.7 || abs(x - 7 + 0.16 * y) < 1.5) { return coat.stripe }
            return coat.fur
        }

        let u = x - (breed == .fold ? 7.65 : 7.15)
        let v = y + 0.45
        if abs(u) < 3.55 {
            if open < 0.19 {
                if abs(v - 0.8 + u * u * 0.123) < 0.65 && abs(u) < 3 { return dark }
            } else {
                let radius = u * u / 10.4 + v * v / (13.1 * open * open)
                if radius < 1 {
                    let glint = p.x > 0 ? u + 0.96 : u - 0.96
                    if glint * glint + pow(v + 1.27 * open, 2) < 1.12 * open { return 0xFFFDF6 }
                    if radius > 0.67 && coat == .tuxedo { return 0xFFD889 }
                    if v > 1.8 && radius < 0.73 { return 0x93594A }
                    return 0x24182A
                }
            }
        }
        if x < 1.85 - (y - 2.55) * 0.67 && y >= 2.55 && y < 4.45 { return 0x6B3541 }
        if x < 3.5 && abs(y - 4.26 - 1.18 * sin(x * 0.91)) < 0.49 { return dark }
        if pow((x - 10.6) / 2.5, 2) + pow((y - 3.65) / 1.18, 2) < 1 { return 0xFF938D }
        if pow((x - 3.6) / 5.1, 2) + pow((y - 6.3) / 4.35, 2) < 1
            || (x * x / 134 + pow((y - 11.6) / 6.4, 2) < 1) { return cream }
        if coat == .tuxedo {
            if y >= -2 && x < 0.68 * sqrt(y + 2) + 0.075 * (y + 2) { return cream }
        } else {
            if y < -6 && x < (-y - 6) * 0.22 + 0.55 { return coat.stripe }
            if y < -7.5 && abs(x - 4.1 + (y + 8) * 0.16) < (-y - 7.5) * 0.23 + 0.4 { return coat.stripe }
            if x > 13 && (abs(y - 1) < 0.65 || abs(y + 2.6) < 0.7) { return coat.stripe }
        }
        return coat.fur
    }

    private func fiona(_ surface: CatMesh.Surface, _ rest: V3) -> Int {
        let tan = 0xE4A568, sable = 0x986044
        let p = rest - Bind.head
        let x = abs(p.x), y = p.y, z = p.z
        switch surface {
        case .body:
            if rest.y > 18.6 || (rest.z > 9 && x < 6.5) { return cream }
            if rest.z < -20 { return rest.y < 7 ? 0xCE864A : tan }
            if rest.y < 0.5 && rest.z < 2 { return 0xDC985C }
            return tan
        case .collar:
            let h = (rest.y - 2) - 0.38 * (rest.z - 6)
            let phase = atan2(rest.x, rest.z - 6) * 7
            if abs(cos(phase) - cos(h * 1.9)) < 0.7 && abs(h) < 1.7 { return 0x97BDD5 }
            return 0x203958
        case .tag:
            if rest.y < 8.2 { return 0xFFE6AC }
            if rest.y < 10.9 && (abs(rest.x + 0.6) < 0.37 ||
                (rest.x > -0.6 && rest.x < 1 && (rest.y < 8.9 || abs(rest.y - 9.6) < 0.29))) { return 0x704127 }
            return rest.y < 10.6 ? 0xFFDC83 : 0xC18239
        case .ear:
            let dx = x - 8, dy = y + 4
            let t = (10.5 * dx - 21.7 * dy) / 581.14
            let w = (dx - 10.5 * t) / 6.1
            let front = z + 1 + 0.6 * t - 2.4 * w * w + 1.6 * w
            if front > 0 && w * w + pow((t - 0.51) / 0.4, 2) < 0.59 {
                return t < 0.4 ? 0xB56759 : 0xEDAB93
            }
            if t > 0.46 || front > 0 { return 0x684034 }
            return sable
        case .nose:
            if z > 20 && pow((p.x + 1.15) / 1.36, 2) + pow((y - 3.25) / 0.52, 2) < 1 { return 0x726878 }
            return 0x251E29
        case .head:
            break
        }
        if z < 0 { return tan }

        let u = x - 7.2, v = y + 1.15
        if open < 0.19 {
            if abs(v - 0.8 + u * u * 0.123) < 0.68 && abs(u) < 3.3 { return dark }
        } else {
            let radius = u * u / 12.6 + v * v / (14.4 * open * open)
            if radius < 1 {
                let glint = p.x > 0 ? u + 1.05 : u - 1.05
                if glint * glint + pow(v + 1.3 * open, 2) < 1.28 * open { return 0xFFFDF6 }
                if radius > 0.7 { return 0x3A2727 }
                if v > 0.5 && radius > 0.28 { return 0x995A37 }
                return 0x24182A
            }
        }
        if z > 13 {
            if abs(y - 8.1 + 0.075 * x * x) < 0.45 || (x < 0.42 && y < 8.1 && y > 5) { return dark }
            if pow(x - 4.1, 2) + pow(y - 5, 2) < 0.24 || pow(x - 3.15, 2) + pow(y - 6.3, 2) < 0.24 { return sable }
        }
        if y < -3 && x < 0.35 + 0.4 * (-y - 3) && y > -11.7 + x * x * 0.25 { return sable }
        if y > -3 && y < 5 && x < 0.42 + 0.54 * (y + 3) { return 0x77655F }
        if z > 11 && y > 1 && y < 8.5 { return 0xD7C9BB }
        if u * u / 22 + v * v / 28 < 1 || y > 0.05 * x * x - 2 { return 0xFCE5C5 }
        return tan
    }
}
