import AnimalKit
import AppKit

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let pet = Companion()
    private let settings = UserDefaults.standard
    private var status: NSStatusItem!
    private var paused = false
    private let sizes = [("Small", 0.72), ("Medium", 1.0), ("Large", 1.48)]

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.toolTip = "Animal Cursor (\(pet.backend))"
        pet.breed = Breed(rawValue: settings.string(forKey: "breed") ?? "") ?? .fold
        pet.coat = Coat(rawValue: settings.string(forKey: "coat") ?? "") ?? .marmalade
        let size = settings.integer(forKey: "size")
        if sizes.indices.contains(size), settings.object(forKey: "size") != nil {
            pet.scale = sizes[size].1
        }
        pet.playful = !settings.bool(forKey: "disablePlayful")
        updateMenu()
        pet.start()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { pet.refreshScreens() }
    func applicationWillTerminate(_ notification: Notification) { pet.stop() }

    private func updateMenu() {
        status.button?.image = NSImage(systemSymbolName: paused ? "pawprint" : "pawprint.fill",
                                       accessibilityDescription: "Animal Cursor")
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector?, in parent: NSMenu, key: String = "") -> NSMenuItem {
            let entry = parent.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            return entry
        }
        _ = item(paused ? "Resume Animal Cursor" : "Pause Animal Cursor", #selector(togglePause), in: menu)
        menu.addItem(.separator())
        let breeds = NSMenu()
        for (i, breed) in Breed.allCases.enumerated() {
            let entry = item(breed.rawValue, #selector(selectBreed(_:)), in: breeds)
            entry.tag = i
            entry.state = pet.breed == breed ? .on : .off
        }
        item("Breed", nil, in: menu).submenu = breeds
        if pet.breed != .fiona {
            let colors = NSMenu()
            for (i, coat) in Coat.allCases.enumerated() {
                let entry = item(coat.rawValue, #selector(selectCoat(_:)), in: colors)
                entry.tag = i
                entry.state = pet.coat == coat ? .on : .off
            }
            item("Coat", nil, in: menu).submenu = colors
        }
        let sizeMenu = NSMenu()
        for (i, size) in sizes.enumerated() {
            let entry = item(size.0, #selector(selectSize(_:)), in: sizeMenu)
            entry.tag = i
            entry.state = pet.scale == size.1 ? .on : .off
        }
        item("Size", nil, in: menu).submenu = sizeMenu
        item("Roll on Scroll and React to Shaking", #selector(togglePlayful), in: menu).state = pet.playful ? .on : .off
        item("Show Skeleton", #selector(toggleBones), in: menu).state = pet.showBones ? .on : .off
        menu.addItem(.separator())
        _ = item("Quit Animal Cursor", #selector(quit), in: menu, key: "q")
        status.menu = menu
    }

    @objc private func togglePause() {
        paused.toggle()
        if paused { pet.stop() } else { pet.start() }
        updateMenu()
    }

    @objc private func selectBreed(_ sender: NSMenuItem) {
        pet.breed = Breed.allCases[sender.tag]
        settings.set(pet.breed.rawValue, forKey: "breed")
        updateMenu()
    }

    @objc private func selectCoat(_ sender: NSMenuItem) {
        pet.coat = Coat.allCases[sender.tag]
        settings.set(pet.coat.rawValue, forKey: "coat")
        updateMenu()
    }

    @objc private func selectSize(_ sender: NSMenuItem) {
        pet.scale = sizes[sender.tag].1
        settings.set(sender.tag, forKey: "size")
        updateMenu()
    }

    @objc private func togglePlayful() {
        pet.playful.toggle()
        settings.set(!pet.playful, forKey: "disablePlayful")
        updateMenu()
    }

    @objc private func toggleBones() {
        pet.showBones.toggle()
        updateMenu()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
