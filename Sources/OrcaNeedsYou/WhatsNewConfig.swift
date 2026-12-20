import DragonKit
import Foundation

enum WhatsNewConfig {
    @MainActor
    static var content: WhatsNewContent {
        // No `version:`: the heading reads CFBundleShortVersionString, so it always matches
        // the build.
        WhatsNewContent(
            date: "2026-12-20",
            summary: L("app.whatsNew.summary"),
            sections: [
                ChangeSection(kind: .fixed, entries: [
                    L("app.whatsNew.fixed1"),
                    L("app.whatsNew.fixed2"),
                ]),
            ]
        )
    }
}
