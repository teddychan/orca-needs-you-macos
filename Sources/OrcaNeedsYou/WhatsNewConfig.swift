import DragonKit
import Foundation

enum WhatsNewConfig {
    @MainActor
    static var content: WhatsNewContent {
        // No `version:`: the heading reads CFBundleShortVersionString, so it always matches
        // the build.
        WhatsNewContent(
            date: "2026-12-18",
            summary: L("app.whatsNew.summary"),
            sections: [
                ChangeSection(kind: .added, entries: [
                    L("app.whatsNew.added1"),
                    L("app.whatsNew.added2"),
                    L("app.whatsNew.added3"),
                    L("app.whatsNew.added4"),
                ]),
            ]
        )
    }
}
