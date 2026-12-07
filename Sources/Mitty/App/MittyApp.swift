// Mitty — a little desktop cat for macOS.
// Build with ./build.sh (needs Xcode Command Line Tools).

import AppKit

@main
struct MittyApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
