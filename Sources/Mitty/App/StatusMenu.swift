import AppKit
import ServiceManagement

extension AppDelegate {
    // MARK: menu bar

    func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Mitty") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "🐾"
            }
        }
        let menu = NSMenu()
        let title = NSMenuItem(title: "Mitty", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(item("Call Mitty Over Here", #selector(callCat)))
        menu.addItem(item("Nap Time", #selector(napTime)))
        menu.addItem(item("Play Chase", #selector(chaseNow)))
        menu.addItem(.separator())
        followItem = item("Always Follow My Cursor", #selector(toggleFollow))
        menu.addItem(followItem)
        clickItem = item("Let Clicks Pass Through Him", #selector(toggleClickThrough))
        menu.addItem(clickItem)
        let sizeMenu = NSMenu()
        let sizes: [(String, Double)] = [("Small", 0.6), ("Medium", 0.85), ("Large", 1.15)]
        for (name, value) in sizes {
            let it = item(name, #selector(setSize(_:)))
            it.representedObject = NSNumber(value: value)
            sizeMenu.addItem(it)
            sizeItems.append(it)
        }
        let sizeParent = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)
        hideItem = item("Hide Mitty", #selector(toggleHidden))
        menu.addItem(hideItem)
        if #available(macOS 13.0, *) {
            let li = item("Open at Login", #selector(toggleLogin))
            menu.addItem(li)
            loginItem = li
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit Mitty", #selector(quit), key: "q"))
        menu.delegate = self
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    func menuWillOpen(_ menu: NSMenu) {
        followItem.state = cat.followCursor ? .on : .off
        clickItem.state = cat.clickThrough ? .on : .off
        hideItem.title = panel.isVisible ? "Hide Mitty" : "Show Mitty"
        for it in sizeItems {
            let v = (it.representedObject as? NSNumber)?.doubleValue ?? 0
            it.state = abs(v - Double(cat.sc)) < 0.01 ? .on : .off
        }
        if #available(macOS 13.0, *), let li = loginItem {
            li.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    @objc private func callCat() { cat.summon() }
    @objc private func napTime() { cat.goSleep() }
    @objc private func chaseNow() { cat.startChase(duration: 12) }

    @objc private func toggleFollow() {
        cat.followCursor.toggle()
        defaults.set(cat.followCursor, forKey: "followCursor")
    }

    @objc private func toggleClickThrough() {
        cat.clickThrough.toggle()
        defaults.set(cat.clickThrough, forKey: "clickThrough")
    }

    @objc private func setSize(_ sender: NSMenuItem) {
        guard let v = (sender.representedObject as? NSNumber)?.doubleValue else { return }
        cat.sc = CGFloat(v)
        defaults.set(v, forKey: "scale")
        let size = panelSize()
        panel.setContentSize(size)
        view.frame = NSRect(origin: .zero, size: size)
        positionPanel()
    }

    @objc private func toggleHidden() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    @objc private func toggleLogin() {
        if #available(macOS 13.0, *) {
            let svc = SMAppService.mainApp
            do {
                if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
            } catch {
                NSSound.beep()
            }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
