import Foundation
import ImageIO
import Testing
@testable import MittyCore

/// Checks on the real sprite files in Resources/frames. These run without a screen.
@Suite("Sprite manifest on disk")
struct ManifestFileTests {
    static let framesURL = URL(fileURLWithPath: #filePath)     // Tests/MittyCoreTests/this file
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")
        .appendingPathComponent(MittyResources.framesFolder)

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
                       "roll", "groom", "yawn", "tailflick"] {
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
}
