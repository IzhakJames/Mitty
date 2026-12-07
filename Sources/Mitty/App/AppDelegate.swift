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
    /// Ticks him every display frame (60 or 30 Hz) while he moves; paused while he's calm.
    private var link: CADisplayLink?
    /// Wakes him when something is next due while he's calm.
    private var wakeTimer: Timer?
    private var mouseMonitors: [Any] = []
    /// Ticks at 30 Hz or more until then: the cursor has been moving near him.
    private var attentiveUntil: Double = 0
    /// Why he's not ticking at all right now (displays asleep, another user's session, his panel
    /// hidden or fully covered); empty when he's running.
    private var pausedFor: Set<String> = []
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
        // `-MittyScenario sleep|idle|walk|run` on the command line holds one behaviour (measuring)
        if let name = defaults.string(forKey: "MittyScenario") {
            if let s = Scenario(rawValue: name) {
                Log.app.notice("scenario: \(name, privacy: .public)")
                cat.pin(s)
            } else {
                Log.app.error("unknown scenario \(name, privacy: .public)")
            }
        }

        let l = view.displayLink(target: self, selector: #selector(frameTick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        // the cursor moving near him wakes him (to be petted, chased, or clicked); no permission
        // needed for mouse moves
        let near: (NSEvent) -> Void = { [weak self] e in
            let dragging = e.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.mouseMoved(dragging: dragging) }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: near) {
            mouseMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown],
                                                    handler: { e in near(e); return e }) {
            mouseMonitors.append(l)
        }
        schedule()
        // `-MittySnapshotDir DIR`: save what the panel shows as DIR/mitty_N.png every second
        // (checking the renderer without Screen Recording permission)
        if let dir = defaults.string(forKey: "MittySnapshotDir") {
            var n = 0
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    n += 1
                    self?.view.snapshot(to: URL(fileURLWithPath: dir).appendingPathComponent("mitty_\(n).png"))
                }
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        watchPowerAndVisibility()
    }

    // MARK: pausing and Low Power Mode

    private func watchPowerAndVisibility() {
        let ws = NSWorkspace.shared.notificationCenter
        let pairs: [(NSNotification.Name, String, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, "displays asleep", true),
            (NSWorkspace.screensDidWakeNotification, "displays asleep", false),
            (NSWorkspace.sessionDidResignActiveNotification, "another user's session", true),
            (NSWorkspace.sessionDidBecomeActiveNotification, "another user's session", false),
        ]
        for (name, reason, on) in pairs {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause(reason, on) }
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pause("not visible", !self.panel.occlusionState.contains(.visible))
            }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLowPower() }
        }
        updateLowPower()
    }

    private func updateLowPower() {
        let on = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard on != cat.lowPower else { return }
        cat.lowPower = on
        Log.app.notice("Low Power Mode \(on ? "on: calmer, 30 Hz at most" : "off", privacy: .public)")
        nudge()
    }

    private func pause(_ reason: String, _ on: Bool) {
        let was = pausedFor.isEmpty
        if on { pausedFor.insert(reason) } else { pausedFor.remove(reason) }
        guard was != pausedFor.isEmpty else { return }
        if pausedFor.isEmpty {
            Log.app.notice("resuming (\(reason, privacy: .public) ended)")
            lastTick = CACurrentMediaTime()       // no catching up on the time he was paused
            nudge()
        } else {
            Log.app.notice("pausing: \(reason, privacy: .public)")
            schedule()
        }
    }

    /// Room the panel leaves on each side of him: he walks across it, and the panel (a
    /// window-server round trip to move) only jumps ahead when he nears its edge.
    static let slack: CGFloat = 600

    func panelSize() -> NSSize {
        NSSize(width: ceil(cat.lib.maxHalfWidth * 2 * cat.sc + 70 + 2 * AppDelegate.slack),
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
        panel.contentView = view
        positionPanel()
        panel.orderFrontRegardless()
    }

    /// Follows his height exactly; sideways, moves only when he's within 40 pt of the slack's
    /// end, and then puts him at the other end, so he has the whole width ahead of him.
    func positionPanel() {
        let f = panel.frame
        var x = f.minX
        let off = cat.x - f.midX
        let reach = AppDelegate.slack - 40
        if abs(off) > reach { x = cat.x + (off > 0 ? reach : -reach) - f.width / 2 }
        let origin = NSPoint(x: x, y: cat.y - Cat.footPad * cat.sc - CatView.bottomMargin)
        if f.origin != origin { panel.setFrameOrigin(origin) }
    }

    @objc private func frameTick(_ link: CADisplayLink) { tick() }

    @objc private func timerTick() {
        wakeTimer = nil
        tick()
    }

    /// The cursor moved (or something is being dragged, `dragging`): wake him if it's near him,
    /// or if he's on a window, which might be the thing being dragged.
    private func mouseMoved(dragging: Bool) {
        guard let cat = cat, panel.isVisible, pausedFor.isEmpty else { return }
        let m = NSEvent.mouseLocation
        let near = hypot(m.x - cat.x, m.y - (cat.y + 40 * cat.sc)) < cat.attentionRadius
        guard near || dragging && cat.onWindow else { return }
        let wasCalm = link?.isPaused ?? true
        attentiveUntil = CACurrentMediaTime() + 0.6
        if wasCalm { tick() }
    }

    /// Ticks now, after something outside the tick changed him (a menu command, the displays).
    func nudge() { tick() }

    private func tick() {
        let t = CACurrentMediaTime()
        let dt = t - lastTick                  // the core caps long gaps at 1 s
        lastTick = t
        defer { schedule() }
        guard panel.isVisible else { return }
        let interval = Log.perf.beginInterval("tick")
        defer { Log.perf.endInterval("tick", interval) }
        let m = NSEvent.mouseLocation
        cat.tick(dt: dt, input: CatInput(mouse: m, mouseHeld: NSEvent.pressedMouseButtons != 0))
        positionPanel()
        let ignore = !cat.isDragging && (cat.clickThrough || cat.chasing || !cat.contains(point: m))
        if ignore != lastIgnore {
            panel.ignoresMouseEvents = ignore
            lastIgnore = ignore
        }
        view.render()
    }

    /// Picks how he's ticked next: by the display link at 60 or 30 Hz, or by a timer when calm.
    private func schedule() {
        guard let link = link else { return }
        guard pausedFor.isEmpty else {
            link.isPaused = true
            wakeTimer?.invalidate()
            wakeTimer = nil
            return
        }
        var pace = panel.isVisible ? cat.pace : .calm(1)
        if case .calm = pace, CACurrentMediaTime() < attentiveUntil { pace = .smooth }
        switch pace {
        case .fast, .smooth:
            let hz: Float = pace == .fast && !cat.lowPower ? 60 : 30
            if link.preferredFrameRateRange.preferred != hz {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: hz / 2, maximum: 60, preferred: hz)
            }
            wakeTimer?.invalidate()
            wakeTimer = nil
            if link.isPaused { lastTick = CACurrentMediaTime() - 1.0 / Double(hz) }
            link.isPaused = false
        case .calm(let delay):
            link.isPaused = true
            wakeTimer?.invalidate()
            let timer = Timer(timeInterval: delay, target: self, selector: #selector(timerTick), userInfo: nil, repeats: false)
            timer.tolerance = min(0.05, delay * 0.1)
            RunLoop.main.add(timer, forMode: .common)
            wakeTimer = timer
        }
    }

    @objc private func screensChanged() {
        Log.app.notice("displays changed: \(NSScreen.screens.count) now")
        cat.refreshEnvironment()
        nudge()
    }
}
