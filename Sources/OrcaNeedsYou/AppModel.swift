import AppKit
import NeedsYouCore

/// Runs the checks and holds what the bell, the menu and Settings show. All logic lives in
/// NeedsYouCore; this only schedules checks and hands their results on.
@MainActor
@Observable
final class AppModel {
    private(set) var state: NeedsYouState = .initial
    private(set) var isChecking = false

    @ObservationIgnored private let store: NeedsYouStore
    @ObservationIgnored private var notifier = Notifier()
    @ObservationIgnored private let poster: NotificationPoster
    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var recheckRequested = false

    /// Called after every check, so the owner can redraw the bell.
    @ObservationIgnored var onStateChange: ((NeedsYouState) -> Void)?

    init(source: any OrcaSource, settings: SettingsModel, poster: NotificationPoster) {
        self.store = NeedsYouStore(source: source, clock: { Date() })
        self.settings = settings
        self.poster = poster
    }

    /// Starts the check loop: one check now, then one per interval. Between checks the app
    /// only sleeps. A Mac that wakes from sleep checks at once.
    func start() {
        restartLoop()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartLoop() }
        }
    }

    /// The interval changed, or Check now was pressed: check at once and restart the timer.
    func restartLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkOnce()
                let seconds = self?.settings.checkIntervalSeconds ?? 60
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func checkNow() { restartLoop() }

    private func checkOnce() async {
        // A check already running finishes first; the asked-for one follows straight after.
        guard !isChecking else {
            recheckRequested = true
            return
        }
        isChecking = true
        let newState = await store.refresh()
        state = newState
        onStateChange?(newState)
        let banners = notifier.banners(for: newState, settings: settings.notifierSettings, now: Date())
        for banner in banners { poster.post(banner) }
        isChecking = false
        if recheckRequested {
            recheckRequested = false
            restartLoop()
        }
    }
}
