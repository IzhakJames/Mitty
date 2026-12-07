import AppKit
import MittyCore

/// The real screens and windows, copied as reported; MittyCore's World does the filtering.
@MainActor
final class SystemWorldSource: WorldSource {
    var screens: [ScreenInfo] { NSScreen.screens.map(ScreenInfo.init) }
    var mainScreen: ScreenInfo? { NSScreen.main.map(ScreenInfo.init) }

    func windows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.map { w in
            let bounds = (w[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            return WindowInfo(number: (w[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0,
                              ownerPID: (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                              layer: (w[kCGWindowLayer as String] as? NSNumber)?.intValue,
                              alpha: (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue,
                              bounds: bounds)
        }
    }
}

extension ScreenInfo {
    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visibleFrame: screen.visibleFrame)
    }
}
