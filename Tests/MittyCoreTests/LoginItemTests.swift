import Foundation
import Testing
@testable import MittyCore

@Suite("Open at Login")
struct LoginItemTests {
    let home = URL(fileURLWithPath: "/Users/someone")

    @Test("installed means /Applications or ~/Applications, not a build folder", arguments: [
        ("/Applications/Mitty.app", true),
        ("/Applications/../Applications/Mitty.app", true),
        ("/Users/someone/Applications/Mitty.app", true),
        ("/Users/someone/Desktop/Projects/Mitty/build/Mitty.app", false),
        ("/Applications/Games/Mitty.app", false),
        ("/Users/other/Applications/Mitty.app", false),
    ])
    func installed(path: String, expected: Bool) {
        #expect(LoginItem.isInstalled(URL(fileURLWithPath: path), home: home) == expected)
    }

    @Test("what the menu item shows and does")
    func menu() {
        typealias M = LoginItem
        #expect(M.menu(status: .notRegistered, installed: true) == .init(title: "Open at Login", checked: false, action: .register))
        #expect(M.menu(status: .notFound, installed: true).action == .register)
        #expect(M.menu(status: .notRegistered, installed: false).action == .explainInstall)
        // on: shown checked, and switching it off works from any copy
        #expect(M.menu(status: .enabled, installed: false) == .init(title: "Open at Login", checked: true, action: .unregister))
        let pending = M.menu(status: .requiresApproval, installed: true)
        #expect(!pending.checked && pending.action == .openSystemSettings && pending.title.contains("Approve"))
    }
}
