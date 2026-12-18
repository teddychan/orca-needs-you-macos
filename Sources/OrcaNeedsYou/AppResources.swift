import Foundation

/// Locates the app's own SwiftPM resource bundle (its `.lproj` strings). In a packaged, signed
/// `.app` the bundle lives in `Contents/Resources`, which SwiftPM's `Bundle.module` does not
/// look in, so that path is tried first; `.module` covers `swift build` and `swift test`.
enum AppResources {
    static let stringsBundle: Bundle = {
        let bundleName = "OrcaNeedsYou_OrcaNeedsYou.bundle"
        final class Anchor {}
        let candidates = [
            Bundle.main.resourceURL,
            Bundle(for: Anchor.self).resourceURL,
            Bundle(for: Anchor.self).bundleURL,
        ]
        for base in candidates {
            if let url = base?.appendingPathComponent(bundleName), let bundle = Bundle(url: url) {
                return bundle
            }
        }
        return .module
    }()
}
