import AppKit
import MittyCore
import QuartzCore
import ServiceManagement

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: CatPanel!
    var view: CatView!
    var cat: Cat!
    var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var lastIgnore = true
    let defaults = UserDefaults.standard
    var sizeItems: [NSMenuItem] = []
    var followItem: NSMenuItem!
    var clickItem: NSMenuItem!
    var hideItem: NSMenuItem!
    var loginItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One Mitty at a time: a login launch while he's already running (or a second copy
        // opened from elsewhere) leaves quietly.
        let me = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
               .first(where: { $0.processIdentifier != me.processIdentifier && !$0.isTerminated }) {
            Log.app.notice("already running (pid \(other.processIdentifier)); quitting this copy")
            NSApp.terminate(nil)
            return
        }
        let lib: SpriteLibrary
        do {
            guard let url = SpriteLibrary.bundledFramesURL() else {
                throw SpriteLibrary.LoadError.invalidManifest("the app has no Resources folder")
            }
            lib = try SpriteLibrary(framesURL: url)
        } catch {
            Log.app.error("can't load sprites: \(String(describing: error), privacy: .public)")
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Mitty couldn't load his sprites"
            alert.informativeText = "\(error)\n\nRebuild the app with build.sh, or put the file back in Resources/frames."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let problems = Moves.problems(in: lib)
        if !problems.isEmpty {
            for p in problems { Log.app.error("sprites: \(p, privacy: .public)") }
            let alert = NSAlert()
            alert.messageText = "Some of Mitty's animations don't match his sprites"
            alert.informativeText = problems.prefix(6).joined(separator: "\n")
                + (problems.count > 6 ? "\n…and \(problems.count - 6) more (see Console)." : "")
                + "\n\nHe'll still run, sitting still in place of what's missing."
            alert.runModal()
        }
        let scale = CGFloat((defaults.object(forKey: "scale") as? NSNumber)?.doubleValue ?? 0.85)
        cat = Cat(lib: lib, scale: scale, world: World(source: SystemWorldSource()), clock: SystemClock(),
                  rng: .system(), mouse: NSEvent.mouseLocation)
        cat.clickThrough = defaults.bool(forKey: "clickThrough")
        buildPanel()
        buildMenu()
        cat.followCursor = defaults.bool(forKey: "followCursor")

        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func panelSize() -> NSSize {
        NSSize(width: ceil(cat.lib.maxHalfWidth * 2 * cat.sc + 70),
               height: ceil(cat.lib.maxHeight * cat.sc + 100 + CatView.bottomMargin))
    }

    private func buildPanel() {
        let size = panelSize()
        panel = CatPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        view = CatView(frame: NSRect(origin: .zero, size: size))
        view.cat = cat
        view.images = SpriteImages(lib: cat.lib)
        panel.contentView = view
        positionPanel()
        panel.orderFrontRegardless()
    }

    func positionPanel() {
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: cat.x - size.width / 2, y: cat.y - Cat.footPad * cat.sc - CatView.bottomMargin))
    }

    @objc private func tick() {
        let t = CACurrentMediaTime()
        let dt = min(max(t - lastTick, 0.001), 0.05)
        lastTick = t
        guard panel.isVisible else { return }
        let m = NSEvent.mouseLocation
        cat.tick(dt: dt, input: CatInput(mouse: m))
        positionPanel()
        let ignore = !cat.isDragging && (cat.clickThrough || cat.chasing || !cat.contains(point: m))
        if ignore != lastIgnore {
            panel.ignoresMouseEvents = ignore
            lastIgnore = ignore
        }
        view.needsDisplay = true
    }

    @objc private func screensChanged() {
        Log.app.notice("displays changed: \(NSScreen.screens.count) now")
        cat.refreshEnvironment()
    }
}
