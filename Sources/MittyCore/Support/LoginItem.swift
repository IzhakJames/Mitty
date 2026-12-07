import Foundation

/// What the "Open at Login" menu item shows and does, decided without AppKit so it can be tested.
/// The app maps `SMAppService.mainApp.status` to `Status` and carries out the `Action`.
public enum LoginItem {
    /// `SMAppService.Status`, mirrored.
    public enum Status: Sendable, Equatable {
        case notRegistered, enabled, requiresApproval, notFound
    }

    public enum Action: Sendable, Equatable {
        case register
        case unregister
        /// The user must switch Mitty on in System Settings › General › Login Items.
        case openSystemSettings
        /// Running from somewhere else than an Applications folder: say how to install instead.
        case explainInstall
    }

    public struct Menu: Sendable, Equatable {
        public let title: String
        public let checked: Bool
        public let action: Action
    }

    /// Whether `app` lives in /Applications or ~/Applications (a login item elsewhere, such as
    /// the project's build/ folder, breaks when that copy is rebuilt or moved).
    public static func isInstalled(_ app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let dir = app.standardizedFileURL.deletingLastPathComponent().path
        return dir == "/Applications" || dir == home.appendingPathComponent("Applications").standardizedFileURL.path
    }

    public static func menu(status: Status, installed: Bool) -> Menu {
        switch status {
        case .enabled:
            // switching off always works, wherever this copy is
            return Menu(title: "Open at Login", checked: true, action: .unregister)
        case .requiresApproval:
            return Menu(title: "Open at Login (Approve in Settings…)", checked: false, action: .openSystemSettings)
        case .notRegistered, .notFound:
            return Menu(title: "Open at Login", checked: false, action: installed ? .register : .explainInstall)
        }
    }
}
