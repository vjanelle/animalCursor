import CoreGraphics
import Foundation

package enum Coat: String, CaseIterable {
    case marmalade = "Marmalade"
    case tuxedo = "Tuxedo"
    case mist = "Silver tabby"

    var fur: Int {
        switch self {
        case .marmalade: 0xFFA34B
        case .tuxedo: 0x47435A
        case .mist: 0xADC4DA
        }
    }

    var stripe: Int {
        switch self {
        case .marmalade: 0xD9692F
        case .tuxedo: 0x302D42
        case .mist: 0x6B829F
        }
    }
}

private let ink = 0x332334
private let cream = 0xFFF3D8

private func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

package enum Artwork {
    /// Caller supplies a y-down drawing context, centered on the pet.
    package static func draw(_ pose: Pose, in context: CGContext, coat: Coat, breed: Breed = .shorthair, bones: Bool = false) {
        Artist(c: context, coat: coat, p: pose, rig: Skeleton(pose, breed: breed)).draw(bones: bones)
    }

    package static func icon(in context: CGContext) {
        var pose = Pose()
        pose.yaw = 0.28
        let artist = Artist(c: context, coat: .marmalade, p: pose, rig: Skeleton(pose))
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let tile = CGPath(roundedRect: CGRect(x: -27, y: -27, width: 54, height: 54),
                          cornerWidth: 12, cornerHeight: 12, transform: nil)
        context.addPath(tile)
        context.setFillColor(color(0x137C79))
        context.fillPath()
        context.translateBy(x: -artist.rig.head.screen.x, y: 2 - artist.rig.head.screen.y)
        MeshRenderer(artist.rig, pose: pose, coat: .marmalade, density: 12, headOnly: true).draw(in: context)
        context.restoreGState()
    }
}

extension Skeleton {
    // Keep the sleep marks and stars clear of Fiona's tall ears.
    func effectOrigin(_ pose: Pose) -> V2 {
        breed == .fiona ? head.screen + V2(11 * pose.sleep, -10) : head.screen
    }
}

private struct Artist {
    let c: CGContext
    let coat: Coat
    let p: Pose
    let rig: Skeleton

    func oval(_ center: V2, _ rx: Double, _ ry: Double, _ fill: Int, _ outline: Double = 0) {
        c.addEllipse(in: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2))
        c.setFillColor(color(fill))
        if outline > 0 {
            c.setLineWidth(outline)
            c.setStrokeColor(color(ink))
            c.drawPath(using: .fillStroke)
        } else {
            c.fillPath()
        }
    }

    func line(_ points: [V2], _ width: Double, _ rgb: Int) {
        c.addLines(between: points.map(\.point))
        c.setStrokeColor(color(rgb))
        c.setLineWidth(width)
        c.strokePath()
    }

    func draw(bones: Bool) {
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setAlpha(0.15)
        oval(V2(0, 20), 21 - 6 * p.pounce, 4.2, ink)
        c.setAlpha(1)
        let tuck = abs(sin(p.roll / 2))
        c.translateBy(x: 0, y: -6 * tuck)
        c.rotate(by: p.roll + p.dizzy * sin(p.time * 8) * 0.16)
        c.scaleBy(x: 1 - 0.1 * tuck, y: 1 - 0.19 * tuck)

        MeshRenderer(rig, pose: p, coat: coat).draw(in: c)
        if p.sleep > 0.25 { drawSleep() }
        if p.dizzy > 0 { drawStars() }
        if bones { drawRig() }
    }

    func drawSleep() {
        c.setAlpha(p.sleep)
        for i in 0...1 {
            let u = Double(i)
            let a = rig.effectOrigin(p) + V2(13 + 7 * u, -20 - 9 * u + sin(p.time * 2 + u) * 1.6)
            let z = [a, a + V2(5, 0), a + V2(0, 5), a + V2(5, 5)]
            line(z, 3.5, ink)
            line(z, 1.55, cream)
        }
        c.setAlpha(1)
    }

    func drawStars() {
        c.setAlpha(p.dizzy)
        for i in 0...2 {
            let a = p.time * 6 + Double(i) * 2 * .pi / 3
            let center = rig.effectOrigin(p) + V2(cos(a) * 17, -21 + sin(a) * 4)
            for d in [V2(0, 3), V2(2.1, 0)] {
                line([center - d, center + d], 3.2, ink)
                line([center - d, center + d], 1.8, 0xFFDC57)
            }
        }
        c.setAlpha(1)
    }

    func drawRig() {
        let chains = [[rig.hip, rig.chest, rig.head], [rig.ears[0], rig.head, rig.ears[1]],
                      [rig.hip] + rig.tail] + rig.legs.map { leg in
            [leg.front ? rig.chest : rig.hip, leg.root, leg.elbow, leg.paw]
        }
        // X-ray view: see through the coat, while preserving joint-to-joint occlusion.
        let depth = DepthBuffer()
        for (index, chain) in chains.enumerated() {
            let pts = chain.map(\.screen)
            let tint = [0xFFEA58, 0xFFAF78, 0xBF92FF, 0xFF719C, 0x5FE2FF][min(4, index)]
            for (a, b) in zip(chain, chain.dropFirst()) { depth.capsule(a, b, radius: 1.4) }
            for joint in chain { depth.capsule(joint, joint, radius: 2.05) }
            depth.paint(in: c) {
                line(pts, 2.8, ink)
                line(pts, 1.3, tint)
                for pt in pts { oval(pt, 1.65, 1.65, tint, 0.8) }
            }
        }
    }
}
