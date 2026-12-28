import AnimalKit
import AppKit
import MetalKit

private final class Overlay: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Transparent padding can extend beyond a screen, including above the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class MetalCatView: MTKView {
    weak var cat: CatView?
    var renderer: MetalRenderer?
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let cat, let renderer, let drawable = currentDrawable, bounds.width > 0 else { return }
        do {
            let density = Double(drawable.texture.width) / bounds.width * cat.scale
            try renderer.present(cat.pose, breed: cat.breed, coat: cat.coat,
                                 pixelsPerPoint: density, bones: cat.showBones, on: drawable)
        } catch {
            cat.useSoftwareRenderer(error)
        }
    }
}

private final class CatView: NSView {
    private var metal: MetalCatView?
    var backend: String { metal == nil ? "Software" : "Metal" }

    func configureRenderer() {
        do {
            let renderer = try MetalRenderer()
            let surface = MetalCatView(frame: bounds, device: renderer.device)
            surface.cat = self
            surface.renderer = renderer
            surface.isPaused = true
            surface.enableSetNeedsDisplay = false
            surface.colorPixelFormat = .bgra8Unorm
            surface.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            surface.layer?.isOpaque = false
            metal = surface
            addSubview(surface)
        } catch {
            useSoftwareRenderer(error)
        }
    }

    func useSoftwareRenderer(_ error: Error) {
        NSLog("Animal Cursor using software rendering: %@", String(describing: error))
        metal?.removeFromSuperview()
        metal = nil
        needsDisplay = true
    }

    func render(_ current: Pose) {
        pose = current
        if let metal { metal.draw() } else { needsDisplay = true }
    }

    var pose = Pose()
    var breed = Breed.fold
    var coat = Coat.marmalade
    var scale = 1.0
    var showBones = false

    override func draw(_ dirtyRect: NSRect) {
        guard metal == nil, let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(bounds)
        c.saveGState()
        c.translateBy(x: bounds.midX, y: bounds.midY)
        c.scaleBy(x: scale, y: -scale)
        Artwork.draw(pose, in: c, coat: coat, breed: breed, bones: showBones)
        c.restoreGState()
    }
}

@MainActor
final class Companion: NSObject {
    private let panel: Overlay
    private let view: CatView
    private var motion: Motion
    private var screens = [NSRect]()
    private var lastOrigin: NSPoint?
    private var timer: Timer?
    private var monitor: Any?
    private var pressed: Button?
    var playful = true
    var backend: String { view.backend }
    var breed: Breed {
        get { view.breed }
        set { view.breed = newValue; view.needsDisplay = true }
    }
    var coat: Coat {
        get { view.coat }
        set { view.coat = newValue; view.needsDisplay = true }
    }
    var showBones: Bool {
        get { view.showBones }
        set { view.showBones = newValue; view.needsDisplay = true }
    }
    var scale: Double {
        get { view.scale }
        set { view.scale = newValue; view.needsDisplay = true }
    }

    override init() {
        let rect = NSRect(x: 0, y: 0, width: 204, height: 204)
        panel = Overlay(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        view = CatView(frame: rect)
        motion = Motion(pointer: .zero, scale: 1, time: 0)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isExcludedFromWindowsMenu = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle,
                                    .stationary, .canJoinAllApplications]
        view.configureRenderer()
        panel.contentView = view
        refreshScreens()
    }

    func refreshScreens() {
        lastOrigin = nil
        screens = NSScreen.screens.map(\.frame)
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var pointer: V2 {
        let location = NSEvent.mouseLocation
        return V2(location.x, -location.y)
    }

    func start() {
        guard timer == nil else { return }
        motion = Motion(pointer: pointer, scale: scale, time: now)
        let mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp, .scrollWheel
        ]
        // AppKit delivers global monitor callbacks on the main thread. Input goes
        // straight through the panel. The monitor only gets a copy of each event.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
        }
        let next = Timer(timeInterval: 1 / Double(motion.framesPerSecond), target: self,
                         selector: #selector(tick), userInfo: nil, repeats: true)
        next.tolerance = 0.001
        RunLoop.main.add(next, forMode: .common)
        timer = next
        tick()
        panel.orderFrontRegardless()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pressed = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel.orderOut(nil)
    }

    private func receive(_ event: NSEvent) {
        guard timer != nil else { return }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard let button = Button(rawValue: event.buttonNumber) else { return }
            pressed = button
            motion.press(button, at: pointer, twice: event.clickCount == 2, time: now, breed: breed)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard let button = Button(rawValue: event.buttonNumber), button == pressed else { return }
            motion.lift(button, time: now)
            pressed = nil
        case .scrollWheel:
            guard playful else { return }
            let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
            motion.scroll(delta, time: now)
        default: break
        }
    }

    @objc private func tick() {
        let mouse = pointer
        let point = NSPoint(x: mouse.x, y: -mouse.y)
        // AppKit can report the exact upper edge of a secondary display.
        guard let screen = screens.first(where: { $0.contains(point) })
            ?? screens.first(where: { $0.insetBy(dx: -0.5, dy: -0.5).contains(point) })
            ?? screens.first else { return }
        let bounds = CGRect(x: screen.minX, y: -screen.maxY, width: screen.width, height: screen.height)
        let time = now
        // An app can begin tracking a drag and swallow the corresponding up event.
        if let button = pressed, NSEvent.pressedMouseButtons & (1 << button.rawValue) == 0 {
            motion.lift(button, time: time)
            pressed = nil
        }
        motion.step(pointer: mouse, bounds: bounds, scale: scale, time: time, playful: playful, breed: breed)
        let location = NSPoint(x: (motion.center.x - view.bounds.midX).rounded(),
                               y: (-motion.center.y - view.bounds.midY).rounded())
        if lastOrigin != location {
            panel.setFrameOrigin(location)
            lastOrigin = location
        }
        view.render(motion.pose)
    }
}
