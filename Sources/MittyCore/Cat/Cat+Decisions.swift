import CoreGraphics
import Foundation

extension Cat {
    // MARK: decisions

    private var mouseOnMyScreen: Bool { env.screenFrame.contains(mouse) }

    func decide() {
        if let s = scenario { act(s); return }
        if followCursor { startChase(duration: .infinity); return }
        refreshEnvironment()                    // choose with the windows as they are now
        envTimer = 0
        let calm = lowPower ? 0.3 : 1.0         // Low Power Mode: less running about
        var options: [(Double, () -> Void)] = []
        let tired = energy < 0.3
        options.append(((tired ? 8 : 0.5) / calm, { [unowned self] in self.goSleep() }))
        options.append((3.0, { [unowned self] in self.wander(run: false) }))
        options.append(((energy > 0.5 ? 1.2 : 0.3) * calm, { [unowned self] in self.wander(run: true) }))
        options.append((1.0, { [unowned self] in self.stretch() }))
        options.append((1.3 * calm, { [unowned self] in self.playYarn() }))
        options.append((1.4, { [unowned self] in self.groom() }))
        options.append((energy < 0.5 ? 1.0 : 0.3, { [unowned self] in self.yawn { [unowned self] in self.settle() } }))
        options.append((0.8, { [unowned self] in self.tailFlick(for: Double.random(in: 3...6, using: &rng)) { [unowned self] in self.settle() } }))
        options.append((0.7 + 2 * affection, { [unowned self] in self.bellyRoll() }))
        if now - lastInteraction > 20 * 60 && energy > 0.3 && mouseOnMyScreen {
            options.append((5.0, { [unowned self] in self.demandAttention() }))
        }
        options.append((1.5, { [unowned self] in self.sitIdle(Double.random(in: 4...10, using: &rng)) }))
        if let p = perchTarget() {
            options.append((supportID == 0 ? 1.8 : 0.8, { [unowned self] in self.perch(p) }))
        }
        if supportID != 0 {
            options.append((1.5, { [unowned self] in self.hopDown() }))
        }
        if energy > 0.45 && mouseOnMyScreen {
            options.append((0.6 * calm, { [unowned self] in self.startChase(duration: Double.random(in: 5...10, using: &rng)) }))
        }
        let total = options.reduce(0) { $0 + $1.0 }
        var r = Double.random(in: 0..<total, using: &rng)
        for (w, action) in options {
            if r < w { action(); return }
            r -= w
        }
        options.last?.1()
    }
}
