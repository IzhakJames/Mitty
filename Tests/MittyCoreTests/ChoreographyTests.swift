import Foundation
import Testing
@testable import MittyCore

@Suite("Choreography")
struct ChoreographyTests {
    @Test("every named move uses frames its animation has", arguments: Moves.all.keys.sorted())
    func framesExist(name: String) throws {
        let move = try #require(Moves.all[name])
        let anim = try #require(TestSupport.library.anims[move.anim], "no \(move.anim) animation")
        #expect(!move.frames.isEmpty)
        for i in move.frames {
            #expect(i >= 0 && i < anim.frames.count, "\(name): \(move.anim) has no frame \(i)")
        }
    }

    @Test("the side-sitting frame exists and is where side turns start and end")
    func sideFrame() {
        let sit = TestSupport.library["sit"]
        #expect(Moves.sitSideFrame < sit.frames.count)
        #expect(Moves.sitStandToSide.frames.last == Moves.sitSideFrame)
        #expect(Moves.sitFrontToSide.frames.last == Moves.sitSideFrame)
        #expect(Moves.sitSideToFront.frames.first == Moves.sitSideFrame)
        #expect(Moves.sitSideToStand.frames.first == Moves.sitSideFrame)
    }

    @Test("sitting down and standing up mirror each other")
    func sitTurnsMirror() {
        #expect(Moves.sitFrontToStand.frames == Moves.sitStandToFront.frames.reversed())
        #expect(Moves.sitSideToStand.frames == Moves.sitStandToSide.frames.reversed())
        #expect(Moves.sitSideToFront.frames == Moves.sitFrontToSide.frames.reversed())
    }

    @Test("the real sprites have no problems; a library missing animations reports each one")
    func problems() throws {
        #expect(Moves.problems(in: TestSupport.library) == [])
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mitty-test-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.copyItem(at: TestSupport.framesURL.appendingPathComponent("idle_1.png"),
                                         to: dir.appendingPathComponent("a.png"))
        try Data(#"{"idle": {"frames": ["a.png"], "width": 99, "height": 95}, "sit": {"frames": ["a.png"], "width": 99, "height": 95}}"#.utf8)
            .write(to: dir.appendingPathComponent(MittyResources.manifestFile))
        let found = Moves.problems(in: try SpriteLibrary(framesURL: dir))
        #expect(found.contains("The animation “walk” is missing from the manifest."))
        #expect(found.contains { $0.hasPrefix("Move “sitFrontToSide” uses frame") })
        #expect(!found.contains { $0.contains("“idleRest”") })   // idle frame 1 exists
    }

    @Test("the table lists every move")
    func tableComplete() {
        // 34 named moves; update this when adding one, and add it to Moves.all
        #expect(Moves.all.count == 36)
    }
}

/// Pose changes go through `PoseTransitions` (P2.6).
@MainActor
struct PoseTransitionTests {
    @Test func tableRules() {
        // crossfades only between lying and sitting
        for (pair, vias) in PoseTransitions.allowed where vias.contains(.fade) {
            #expect(Set([pair.from, pair.to]) == [.lying, .sitting])
        }
        #expect(PoseTransitions.problem(from: .standing, to: .sitting, via: .fade, showing: .sideSitting, fading: true) != nil)
        #expect(PoseTransitions.problem(from: .standing, to: .sitting, via: .frames, showing: .standing, fading: false) != nil)
        #expect(PoseTransitions.problem(from: .standing, to: .sitting, via: .frames, showing: .frontSitting, fading: false) == nil)
        #expect(PoseTransitions.problem(from: .sitting, to: .lying, via: .fade, showing: .sideSitting, fading: false) != nil)
        #expect(PoseTransitions.problem(from: .lying, to: .standing, via: .airborne, showing: .lying, fading: false) != nil)
    }

    @Test func aWrongChangeIsRecorded() {
        let rig = Rig().settled()
        rig.cat.play("walk", loop: true)
        if rig.cat.pose == .sitting { rig.cat.setPose(.standing, via: .frames) }
        #expect(rig.cat.poseViolations.isEmpty)
        rig.cat.setPose(.sitting, via: .frames)      // still showing a walk frame
        #expect(rig.cat.poseViolations.count == 1)
    }
}
