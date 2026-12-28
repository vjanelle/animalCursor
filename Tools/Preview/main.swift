import AnimalKit
import AppKit

// Render with the same camera, joints and artwork as the live desktop window.
func render(width: Int, height: Int, draw: (CGContext) -> Void) -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0), let graphics = NSGraphicsContext(bitmapImageRep: bitmap)
    else { fatalError("Bitmap creation failed") }
    let c = graphics.cgContext
    c.clear(CGRect(x: 0, y: 0, width: width, height: height))
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 1, y: -1)
    draw(c)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG encoding failed") }
    return png
}

let folder = CommandLine.arguments.dropFirst().first ?? ".build"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

// ICNS chunks store a four-byte tag, big-endian total length and a PNG payload.
func chunk(_ tag: String, _ data: Data) -> Data {
    let length = UInt32(data.count + 8).bigEndian
    return Data(tag.utf8) + withUnsafeBytes(of: length) { Data($0) } + data
}
var icons = Data()
for (tag, size) in [("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
                    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)] {
    let image = render(width: size, height: size) { c in
        let side = CGFloat(size)
        c.translateBy(x: side / 2, y: side / 2)
        c.scaleBy(x: side / 64, y: side / 64)
        Artwork.icon(in: c)
    }
    icons.append(chunk(tag, image))
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: folder + "/AnimalCursor.icns"))

let poses = render(width: 1080, height: 720) { c in
    c.setFillColor(CGColor(srgbRed: 0.94, green: 0.97, blue: 0.96, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 1080, height: 480))
    c.setFillColor(CGColor(srgbRed: 0.12, green: 0.15, blue: 0.20, alpha: 1))
    c.fill(CGRect(x: 0, y: 480, width: 1080, height: 240))
    for i in 0..<12 {
        var pose = Pose()
        pose.time = 0.4
        pose.yaw = Double(i) * .pi / 4
        if i >= 4 && i < 8 { pose.gait = 0.92; pose.stride = Double(i) * 1.5 }
        if i >= 8 { pose.yaw = 1.18 }
        switch i {
        case 8: pose.reach = 1; pose.target = V2(13, 15)
        case 9: pose.sleep = 1
        case 10: pose.reach = 1; pose.dragging = true; pose.target = V2(12, 16)
        default: break
        }
        c.saveGState()
        c.translateBy(x: CGFloat(135 + (i % 4) * 270), y: CGFloat(120 + (i / 4) * 240))
        c.scaleBy(x: 2.95, y: 2.95)
        Artwork.draw(pose, in: c, coat: i == 9 ? .tuxedo : i == 10 ? .mist : .marmalade, bones: i == 11)
        c.restoreGState()
    }
}
try poses.write(to: URL(fileURLWithPath: folder + "/poses.png"))

// Match desktop angles on a dark background, both enlarged and at cursor size.
let faces = render(width: 960, height: 496) { c in
    c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 960, height: 496))
    for (i, angle) in [0, 50, 90, 115, 180, 0, 50, 90, 115, 180].enumerated() {
        var pose = Pose()
        pose.yaw = Double(angle) * .pi / 180
        pose.time = 0.4
        let x = CGFloat(96 + 192 * (i % 5)), y = CGFloat(89 + 248 * (i / 5))
        for scale: CGFloat in [2, 1] {
            c.saveGState()
            c.translateBy(x: x, y: scale == 1 ? y + 112 : y)
            c.scaleBy(x: scale, y: scale)
            Artwork.draw(pose, in: c, coat: i < 5 ? .marmalade : .tuxedo, breed: i < 5 ? .shorthair : .fold)
            c.restoreGState()
        }
    }
}
try faces.write(to: URL(fileURLWithPath: folder + "/faces.png"))

let fiona = render(width: 960, height: 544) { c in
    c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 960, height: 544))
    for (i, angle) in [0, 48, 90, 180, -60, 54].enumerated() {
        var pose = Pose()
        pose.time = 0.6
        pose.yaw = Double(angle) * .pi / 180
        if i == 4 { pose.gait = 0.85; pose.stride = 1.3 }
        if i == 5 { pose.sleep = 1 }
        c.saveGState()
        c.translateBy(x: CGFloat(160 + i % 3 * 320), y: CGFloat(156 + i / 3 * 264))
        c.scaleBy(x: 3.45, y: 3.45)
        Artwork.draw(pose, in: c, coat: .marmalade, breed: .fiona)
        c.restoreGState()
    }
}
try fiona.write(to: URL(fileURLWithPath: folder + "/fiona.png"))

// Optional, repeatable sweep through the profile in both directions.
if CommandLine.arguments.contains("--turn") {
    let directory = folder + "/turn"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    for index in 0..<120 {
        var pose = Pose()
        let phase = 2 * Double.pi * Double(index) / 120
        pose.yaw = phase
        pose.time = Double(index) / 30
        pose.gait = 0.62
        pose.stride = phase * 6
        let width = 384 * Breed.allCases.count
        let frame = render(width: width, height: 352) { c in
            c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: width, height: 352))
            for (i, breed) in Breed.allCases.enumerated() {
                c.saveGState()
                c.translateBy(x: CGFloat(192 + i * 384), y: 194)
                c.scaleBy(x: 4, y: 4)
                Artwork.draw(pose, in: c, coat: i == 0 ? .marmalade : .tuxedo, breed: breed)
                c.restoreGState()
            }
        }
        try frame.write(to: URL(fileURLWithPath: directory + "/frame-\(index).png"))
    }
}

// Exercise the same gesture detector and animation as the menu bar app.
if CommandLine.arguments.contains("--play") {
    let directory = folder + "/play"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let bounds = CGRect(x: 0, y: 0, width: 176, height: 120)
    let start = V2(114, 76)
    var motion = Motion(pointer: start, scale: 1, time: 0)
    for i in 0..<192 {
        let t = Double(i) / 60
        let wiggle = min(1, max(0, t - 0.25))
        let pointer = start + V2(13, -4) * sin(6 * .pi * wiggle)
        motion.step(pointer: pointer, bounds: bounds, scale: 1, time: t, breed: .fiona)
        let frame = render(width: 528, height: 360) { c in
            c.scaleBy(x: 3, y: 3)
            c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            c.fill(bounds)
            c.saveGState()
            c.translateBy(x: motion.center.x, y: motion.center.y)
            Artwork.draw(motion.pose, in: c, coat: .marmalade, breed: .fiona)
            c.restoreGState()
            c.translateBy(x: pointer.x, y: pointer.y)
            c.setFillColor(CGColor(gray: 0.05, alpha: 1))
            c.setStrokeColor(CGColor(gray: 1, alpha: 1))
            c.setLineJoin(.round)
            c.addLines(between: [.zero, CGPoint(x: 0, y: 14), CGPoint(x: 3.5, y: 10.5),
                                 CGPoint(x: 6.2, y: 16), CGPoint(x: 9, y: 14.7),
                                 CGPoint(x: 6.3, y: 9), CGPoint(x: 11, y: 9)])
            c.closePath()
            c.drawPath(using: .fillStroke)
        }
        try frame.write(to: URL(fileURLWithPath: directory + "/frame-\(i).png"))
    }
}

// Drive real mouse-down/up timing through Motion. The ring marks the click.
if CommandLine.arguments.contains("--pounce") {
    let directory = folder + "/pounce"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let bounds = CGRect(x: 0, y: 0, width: 228, height: 112)
    let target = V2(173, 74)
    var motion = Motion(pointer: V2(107, 69), scale: 1, time: 0)
    for i in 0..<90 {
        let time = Double(i) / 60
        if i == 20 { motion.press(.left, at: target, twice: false, time: time) }
        if i == 23 { motion.lift(.left, time: time) }
        motion.step(pointer: i < 20 ? V2(107, 69) : target, bounds: bounds, scale: 1, time: time)
        let frame = render(width: 684, height: 336) { c in
            c.scaleBy(x: 3, y: 3)
            c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            c.fill(bounds)
            let x = i < 20 ? 107.0 : target.x
            let y = i < 20 ? 69.0 : target.y
            c.setStrokeColor(CGColor(srgbRed: 0.98, green: 0.72, blue: 0.36, alpha: 1))
            c.setLineWidth(1.4)
            if i >= 20 && i < 45 { c.strokeEllipse(in: CGRect(x: x-6, y: y-6, width: 12, height: 12)) }
            c.translateBy(x: motion.center.x, y: motion.center.y)
            Artwork.draw(motion.pose, in: c, coat: .mist, breed: .fold)
            c.setFillColor(CGColor(srgbRed: 1, green: 0.75, blue: 0.26, alpha: 1))
            c.setStrokeColor(CGColor(srgbRed: 0.15, green: 0.1, blue: 0.16, alpha: 1))
            c.addEllipse(in: CGRect(x: x-motion.center.x-2.2, y: y-motion.center.y-2.2, width: 4.4, height: 4.4))
            c.drawPath(using: .fillStroke)
        }
        try frame.write(to: URL(fileURLWithPath: directory + "/frame-\(i).png"))
    }
}

// Inspect a click directly above the cat. Start with the pointer at rest.
if CommandLine.arguments.contains("--approach") {
    let directory = folder + "/approach"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let bounds = CGRect(x: 0, y: 0, width: 150, height: 148)
    var motion = Motion(pointer: V2(118.2, 140), scale: 1, time: 0)
    let target = motion.center - V2(0, 85)
    for frame in 1...180 {
        let t = Double(frame) / 60
        if frame == 108 { motion.press(.left, at: target, twice: false, time: t) }
        if frame == 112 { motion.lift(.left, time: t) }
        motion.step(pointer: target, bounds: bounds, scale: 1, time: t)
        guard frame >= 60 else { continue }
        let image = render(width: 450, height: 444) { c in
            c.scaleBy(x: 3, y: 3)
            c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            c.fill(bounds)
            c.saveGState()
            c.translateBy(x: motion.center.x, y: motion.center.y)
            Artwork.draw(motion.pose, in: c, coat: .tuxedo, breed: .fold)
            c.restoreGState()
            c.setStrokeColor(CGColor(srgbRed: 1, green: 0.75, blue: 0.26, alpha: 1))
            c.setLineWidth(1.2)
            if frame >= 108 && frame <= 125 {
                c.strokeEllipse(in: CGRect(x: target.x - 6, y: target.y - 6, width: 12, height: 12))
            }
            c.setFillColor(CGColor(srgbRed: 1, green: 0.75, blue: 0.26, alpha: 1))
            c.fillEllipse(in: CGRect(x: target.x - 2, y: target.y - 2, width: 4, height: 4))
        }
        try image.write(to: URL(fileURLWithPath: directory + "/frame-\(frame - 60).png"))
    }
}

if CommandLine.arguments.contains("--sleep") {
    let directory = folder + "/sleep"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let bounds = CGRect(x: 0, y: 0, width: 170, height: 120)
    let target = V2(124, 80)
    var motion = Motion(pointer: target, scale: 1, time: 0)
    var drawTimes = [Double]()
    for frame in 0..<300 {
        motion.step(pointer: target, bounds: bounds, scale: 1, time: 6.55 + Double(frame) / 60)
        let image = render(width: 510, height: 360) { c in
            c.scaleBy(x: 3, y: 3)
            c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            c.fill(bounds)
            c.translateBy(x: motion.center.x, y: motion.center.y)
            let started = ProcessInfo.processInfo.systemUptime
            Artwork.draw(motion.pose, in: c, coat: .marmalade, breed: .fold)
            drawTimes.append((ProcessInfo.processInfo.systemUptime - started) * 1000)
        }
        try image.write(to: URL(fileURLWithPath: directory + "/frame-\(frame).png"))
    }
    drawTimes.sort()
    print(String(format: "Circle and sleep draw times in ms, median %.2f, p95 %.2f, max %.2f",
                 drawTimes[150], drawTimes[285], drawTimes[299]))
}

if CommandLine.arguments.contains("--paws") {
    let sheet = render(width: 1200, height: 960) { c in
        c.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 1200, height: 960))
        for i in 0..<20 {
            let angle = Double(i) * .pi / 10
            var motion = Motion(pointer: V2(500, 500), scale: 1, time: 0)
            let target = motion.center + V2(sin(angle), cos(angle)) * 100
            motion.press(.left, at: target, twice: false, time: 0)
            motion.step(pointer: target, bounds: CGRect(x: 0, y: 0, width: 1000, height: 1000), scale: 1, time: 0.36)
            c.saveGState()
            c.translateBy(x: CGFloat(i % 5) * 240 + 120, y: CGFloat(i / 5) * 240 + 132)
            c.scaleBy(x: 2.45, y: 2.45)
            Artwork.draw(motion.pose, in: c, coat: .tuxedo, breed: .fold)
            let p = motion.pose.target
            c.setFillColor(CGColor(srgbRed: 1, green: 0.43, blue: 0.15, alpha: 1))
            c.fillEllipse(in: CGRect(x: p.x - 1.4, y: p.y - 1.4, width: 2.8, height: 2.8))
            c.restoreGState()
        }
    }
    try sheet.write(to: URL(fileURLWithPath: folder + "/paws.png"))
}
