import CoreGraphics
import Foundation

extension Cat {
    // MARK: watchdog
    //
    // Whatever goes wrong (a display unplugged under him, a window vanishing mid-jump, a plan
    // that never finishes), he shouldn't be lost. After each tick: a position or speed that
    // isn't a number gets him summoned at once; being off every display or well below the
    // floor for `lostLimit` seconds gets him summoned; and sitting in one state without any
    // new plan for `stuckLimit` seconds (asleep, held, following the cursor, or while you're
    // playing with him don't count) makes him settle down afresh. Each rescue is logged.

    /// The longest step `tick` takes at once (s): longer gaps are cut to this.
    static let maxStep = 1.0
    static let lostLimit = 2.0
    static let stuckLimit = 120.0

    func watchdog(_ dt: Double, cursor: CGPoint) {
        if ![x, y, vx, vy, tilt, tiltSpeed].allSatisfy(\.isFinite) {
            vx = 0; vy = 0; tilt = 0; tiltSpeed = 0
            x = cursor.x.isFinite ? cursor.x : env.minX + margin
            y = cursor.y.isFinite ? cursor.y : env.floorY
            rescue("position wasn't a number", summon: true)
            return
        }
        let here = CGPoint(x: x, y: y + 20 * sc)
        let lost = state != .dragged && (!env.isOnAnyScreen(here, slack: 2) || y < env.floorY - 40 * sc)
        lostFor = lost ? lostFor + dt : 0
        if lostFor > Cat.lostLimit {
            rescue("off every screen or below the floor at (\(Int(x)), \(Int(y)))", summon: true)
            return
        }
        let busyByDesign = state == .sleep || state == .dragged || chasing && followCursor
            || now - lastInteraction < Cat.stuckLimit
        if !busyByDesign && activeTime - stateSince > Cat.stuckLimit {
            rescue("stuck in \(state) for \(Int(activeTime - stateSince)) s", summon: state == .air)
        }
    }

    private func rescue(_ why: String, summon again: Bool) {
        Log.cat.notice("watchdog: \(why, privacy: .public); \(again ? "summoning him" : "settling him", privacy: .public)")
        recoveries.append(why)
        if recoveries.count > 50 { recoveries.removeFirst() }
        lostFor = 0
        if again {
            isDragging = false
            droppedFromCarry = false
            inBellyRoll = false
            summon()
        } else {
            cancelPlans()
            settle()
        }
        stateSince = activeTime
    }
}
