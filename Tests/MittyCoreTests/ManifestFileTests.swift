import Foundation
import ImageIO
import Testing
@testable import MittyCore

/// Checks on the real sprite files in Resources/frames. These run without a screen.
@Suite("Sprite manifest on disk")
struct ManifestFileTests {
    static let framesURL = TestSupport.framesURL

    struct Entry {
        let name: String
        let frames: [String]
        let width: Double
        let height: Double
        let anchor: Double?
    }

    static func load() throws -> [Entry] {
        let data = try Data(contentsOf: framesURL.appendingPathComponent(MittyResources.manifestFile))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try json.keys.sorted().map { name in
            let info = try #require(json[name] as? [String: Any], "\(name) isn't an object")
            return Entry(name: name,
                         frames: try #require(info["frames"] as? [String], "\(name) has no frames"),
                         width: try #require((info["width"] as? NSNumber)?.doubleValue, "\(name) has no width"),
                         height: try #require((info["height"] as? NSNumber)?.doubleValue, "\(name) has no height"),
                         anchor: (info["anchor"] as? NSNumber)?.doubleValue)
        }
    }

    @Test("parses and has the animations the app needs")
    func requiredAnimations() throws {
        let names = Set(try Self.load().map(\.name))
        // Cat.swift plays these by name; a missing one silently falls back to idle.
        for needed in ["idle", "walk", "run", "sit", "sleep", "jump", "play", "stretch",
                       "groom", "yawn", "tailflick", "bellyroll", "carry"] {
            #expect(names.contains(needed), "manifest has no \(needed)")
        }
    }

    @Test("every frame file exists and matches its animation's canvas size")
    func framesMatchManifest() throws {
        for entry in try Self.load() {
            #expect(!entry.frames.isEmpty, "\(entry.name) has no frames")
            for file in entry.frames {
                let url = Self.framesURL.appendingPathComponent(file)
                let source = CGImageSourceCreateWithURL(url as CFURL, nil)
                let image = source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
                guard let image else {
                    Issue.record("\(entry.name): can't read \(file)")
                    continue
                }
                #expect(Double(image.width) == entry.width && Double(image.height) == entry.height,
                        "\(file) is \(image.width)×\(image.height), manifest says \(entry.width)×\(entry.height)")
            }
        }
    }

    @Test("anchors lie inside their canvas")
    func anchorsInside() throws {
        for entry in try Self.load() {
            let anchor = entry.anchor ?? entry.width / 2
            #expect(anchor > 0 && anchor < entry.width, "\(entry.name) anchor \(anchor) outside 0…\(entry.width)")
        }
    }

    @Test("every animation has its metadata: facing, pose, kind")
    func metadata() throws {
        let data = try Data(contentsOf: Self.framesURL.appendingPathComponent(MittyResources.manifestFile))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        for (name, info) in json {
            #expect(info["facesRight"] is Bool, "\(name): facesRight")
            #expect((info["pose"] as? String).flatMap(AnimPose.init) != nil, "\(name): pose")
            #expect((info["kind"] as? String).flatMap(AnimKind.init) != nil, "\(name): kind")
        }
        let lib = TestSupport.library
        #expect(!lib["sleep"].facesRight && lib.anims.values.filter { !$0.facesRight }.count == 1)
        #expect(lib["walk"].kind == .gait && lib["run"].kind == .gait)
        #expect(Set(lib.anims.values.filter(\.blendsOut).map(\.name)) == ["bellyroll", "carry"])
        #expect(lib["sit"].pose(atFrame: Moves.sitSideFrame) == .sideSitting)
        #expect(lib["sleep"].pose(atFrame: 0) == .lying)
    }

    /// The rule `Cat.play` used before the manifest had poses.
    static func oldSideSitting(_ anim: String, last: Int) -> Bool {
        switch anim {
        case "groom", "yawn", "tailflick", "play", "bellyroll", "carry": true
        case "sit": last == Moves.sitSideFrame
        default: false
        }
    }

    @Test("for every move, the manifest's pose says he sits side-on exactly when the old name rule did")
    func sameSideSitting() {
        let lib = TestSupport.library
        for (name, move) in Moves.all {
            let last = move.frames.last ?? 0
            #expect((lib[move.anim].pose(atFrame: last) == .sideSitting) == Self.oldSideSitting(move.anim, last: last), "\(name)")
        }
        for name in Moves.playedByName {
            let anim = lib[name]
            #expect((anim.pose(atFrame: anim.frames.count - 1) == .sideSitting) == Self.oldSideSitting(name, last: anim.frames.count - 1), "\(name)")
        }
    }
}
