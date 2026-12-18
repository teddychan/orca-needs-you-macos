import DragonKit
import Foundation

/// The app's identity, read from the running bundle rather than hardcoded, so the local Debug
/// build ("Orca Needs You Debug", `com.dragonapp.orca-needs-you.debug`) names itself, keeps its
/// own settings and notification permission, and can never uninstall the release copy.
enum AppIdentity {
    static let releaseBundleID = "com.dragonapp.orca-needs-you"

    static let displayName: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        ?? "Orca Needs You"

    static var bundleID: String { Bundle.main.bundleIdentifier ?? releaseBundleID }

    static var settingsSuite: String { "\(bundleID).settings" }

    static var isDebug: Bool { DragonAbout.isDebugBuild() }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    private static let library = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library", directoryHint: .isDirectory)
    static var cachesDirectory: URL { library.appending(path: "Caches/\(bundleID)") }
    static var httpStoragesDirectory: URL { library.appending(path: "HTTPStorages/\(bundleID)") }

    /// The Homebrew cask token, only for the bundle Homebrew installed. Built by the kit so a
    /// Debug id, another id or a missing id all answer nil (a cask uninstall is not
    /// bundle-scoped and would remove the release app).
    static func homebrewCaskToken(actual: String? = Bundle.main.bundleIdentifier) -> String? {
        UninstallConfig.caskToken("orca-needs-you", ifBundleIs: releaseBundleID, actual: actual)
    }
}
