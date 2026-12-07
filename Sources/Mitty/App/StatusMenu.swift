import AppKit
import MittyCore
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
        let li = item("Open at Login", #selector(loginItemClicked))
        menu.addItem(li)
        loginItem = li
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
        if let li = loginItem {
            let m = loginMenu()
            li.title = m.title
            li.state = m.checked ? .on : .off
        }
    }

    @objc private func callCat() { cat.summon(); nudge() }
    @objc private func napTime() { cat.goSleep(); nudge() }
    @objc private func chaseNow() { cat.startChase(duration: 12); nudge() }

    @objc private func toggleFollow() {
        cat.followCursor.toggle()
        defaults.set(cat.followCursor, forKey: "followCursor")
        nudge()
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
        nudge()
    }

    @objc private func toggleHidden() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        nudge()
    }

    private func loginMenu() -> LoginItem.Menu {
        let status: LoginItem.Status = switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        default: .notRegistered
        }
        return LoginItem.menu(status: status, installed: LoginItem.isInstalled(Bundle.main.bundleURL))
    }

    @objc private func loginItemClicked() {
        let svc = SMAppService.mainApp
        do {
            switch loginMenu().action {
            case .register:
                try svc.register()
                Log.app.notice("registered as a login item from \(Bundle.main.bundlePath, privacy: .public)")
                // macOS may still want the user's OK (it then shows its own notification)
                if svc.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            case .unregister:
                try svc.unregister()
                Log.app.notice("no longer a login item")
            case .openSystemSettings:
                SMAppService.openSystemSettingsLoginItems()
            case .explainInstall:
                let alert = NSAlert()
                alert.messageText = "Install Mitty first"
                alert.informativeText = """
                    This copy of Mitty is running from \(Bundle.main.bundleURL.deletingLastPathComponent().path), \
                    which changes with every build. To open him at login, install him in Applications \
                    (./build.sh --install), open that copy, and choose Open at Login there.
                    """
                alert.runModal()
            }
        } catch {
            Log.app.error("login item: \(String(describing: error), privacy: .public)")
            let alert = NSAlert(error: error)
            alert.messageText = "Mitty couldn't change his login item"
            alert.runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
