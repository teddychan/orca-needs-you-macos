import DragonKit
import Foundation
import NeedsYouCore

/// The app's persisted settings, one Codable value in the `<bundle id>.settings` suite so
/// Backup & Restore can snapshot it whole. Quiet hours are fixed at 23:30 to 11:00 in v1.
struct AppSettings: Codable, Equatable, Sendable {
    var launchAtLogin = true
    var orangeBell = true
    var bannersOn = true
    var quietHoursOn = true
    var checkIntervalSeconds = 60

    static let intervalChoices = [30, 60, 120, 300]
}

/// Observable bridge between Settings and persistence. Side effects go to the owner through
/// typed callbacks.
@MainActor
@Observable
final class SettingsModel {
    private let store: DragonSettingsStore<AppSettings>
    private(set) var settings: AppSettings {
        didSet { store.save(settings) }
    }

    var onBellAppearanceChange: (() -> Void)?
    var onIntervalChange: (() -> Void)?

    init() {
        let store = DragonSettingsStore(suiteName: AppIdentity.settingsSuite, defaultValue: AppSettings())
        self.store = store
        self.settings = store.load()
        // Keep the login item in step with the setting, off the launch path. A local Debug
        // build only registers itself when the toggle is used, never on its own.
        if !AppIdentity.isDebug {
            let enabled = settings.launchAtLogin
            DispatchQueue.main.async { LoginItem.setEnabled(enabled) }
        }
    }

    var launchAtLogin: Bool {
        get { settings.launchAtLogin }
        set {
            settings.launchAtLogin = newValue
            LoginItem.setEnabled(newValue)
        }
    }

    var orangeBell: Bool {
        get { settings.orangeBell }
        set {
            settings.orangeBell = newValue
            onBellAppearanceChange?()
        }
    }

    var bannersOn: Bool {
        get { settings.bannersOn }
        set { settings.bannersOn = newValue }
    }

    var quietHoursOn: Bool {
        get { settings.quietHoursOn }
        set { settings.quietHoursOn = newValue }
    }

    var checkIntervalSeconds: Int {
        get { settings.checkIntervalSeconds }
        set {
            settings.checkIntervalSeconds = AppSettings.intervalChoices.contains(newValue) ? newValue : 60
            onIntervalChange?()
        }
    }

    var notifierSettings: NotifierSettings {
        NotifierSettings(bannersOn: settings.bannersOn, quietHoursOn: settings.quietHoursOn)
    }
}
