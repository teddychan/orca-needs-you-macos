import DragonKit
import Foundation

/// Content for DragonKit's shared About pane. Only values live here; the kit owns every row
/// title, symbol and order.
enum AboutConfig {
    @MainActor
    static var content: AboutContent {
        AboutContent(
            appName: AppIdentity.displayName,
            versionString: DragonAbout.versionString(),
            copyright: DragonAbout.copyright(years: "2026", holder: "Teddy Chan"),
            // The website path is the repository name, which the kit checks against the
            // support row (CONFORMANCE §R15).
            websiteURL: URL(string: "https://www.dragonapp.com/orca-needs-you-macos/")!,
            supportURL: URL(string: "https://github.com/teddychan/orca-needs-you-macos/issues")!,
            licensesURL: URL(string: "https://www.dragonapp.com/orca-needs-you-macos/licenses/")!,
            license: "MIT",
            // Bundled by way of DragonKitUpdates.
            attributions: [Attribution(name: "Sparkle", license: "MIT")]
        )
    }
}
