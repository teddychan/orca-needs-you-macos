import AppKit
import DragonKit
import DragonKitUpdates
import NeedsYouCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appName = AppIdentity.displayName
    private let settings = SettingsModel()
    private let poster = NotificationPoster()
    private let runner = ProcessCommandRunner()
    private lazy var model = AppModel(
        source: OrcaCLISource(
            runner: runner,
            localMacName: Host.current().localizedName ?? L("app.macs.thisMac"),
            otherMacsName: L("app.macs.otherMacs")
        ),
        settings: settings,
        poster: poster
    )
    private lazy var opener = OrcaOpener(
        opener: ItemOpener(runner: runner),
        locator: OrcaToolLocator(),
        onMessage: { [weak self] message in self?.showOpenMessage(message) }
    )
    /// The Open in Orca message the open menu was built with, dropped when that menu closes.
    private var messageInOpenMenu: String?
    private let updater = DragonUpdater()
    private var statusItem: NSStatusItem?

    // Host-owned selection, so About in the menu lands on the About pane.
    private let selection = SettingsSelection()

    private lazy var settingsController: DragonSettingsWindowController = {
        if selection.paneID == nil { selection.paneID = "general" }
        return DragonSettingsWindowController(
            title: "\(appName) Settings",
            rootView: SettingsRoot(
                appName: appName,
                panesBuilder: { [weak self] in self?.settingsPanes ?? [] },
                selection: selection
            )
        )
    }()

    // Sidebar order (canon, CONFORMANCE §R9): General → Backup & Restore → What's New →
    // Updates → About → Uninstall. The app needs no TCC permission, so there is no
    // Permissions pane (trait "no-permissions").
    private var settingsPanes: [AnySettingsPane] {
        [
            AnySettingsPane(GeneralPane(settings: settings, model: model)),
            AnySettingsPane(BackupSettingsPane(config: backupConfig)),
            AnySettingsPane(WhatsNewSettingsPane(content: WhatsNewConfig.content)),
            AnySettingsPane(UpdatesSettingsPane(updater: updater)),
            AnySettingsPane(AboutSettingsPane(content: AboutConfig.content)),
            AnySettingsPane(UninstallSettingsPane(config: uninstallConfig, onCancel: { [selection] in
                selection.paneID = "general"
            })),
        ]
    }

    private var backupConfig: BackupConfig {
        BackupConfig(
            appName: appName,
            suiteName: AppIdentity.settingsSuite,
            appVersion: AppIdentity.appVersion,
            contents: [L("app.backup.contents")],
            relaunch: { [weak self] in self?.relaunch() }
        )
    }

    private var uninstallConfig: UninstallConfig {
        UninstallConfig(
            appName: appName,
            bundleID: AppIdentity.bundleID,
            checklistItems: [
                L("app.uninstall.item.app"),
                L("app.uninstall.item.settings"),
                L("app.uninstall.item.notifications"),
            ],
            extraCleanupPaths: [
                AppIdentity.cachesDirectory,
                AppIdentity.httpStoragesDirectory,
            ],
            homebrewCask: AppIdentity.homebrewCaskToken()
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LocalizationManager.shared.appStringsBundle = AppResources.stringsBundle

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Per-bundle-id autosave name, so Debug and Release keep their own menu bar slot.
        item.autosaveName = "OrcaNeedsYouStatusItem-\(AppIdentity.bundleID)"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateBell(model.state)

        settings.onBellAppearanceChange = { [weak self] in
            guard let self else { return }
            updateBell(model.state)
        }
        settings.onIntervalChange = { [weak self] in self?.model.restartLoop() }
        model.onStateChange = { [weak self] state in self?.updateBell(state) }
        poster.onOpen = { [weak self] item in self?.opener.open(item) }

        poster.start()
        model.start()
        // The Debug build never starts the production updater.
        if !AppIdentity.isDebug { updater.start() }
    }

    /// Open in Orca did not end with the chat in front here: say why in the menu, and open the
    /// menu so it is seen at once rather than at the next click.
    private func showOpenMessage(_ message: String) {
        model.openMessage = message
        DispatchQueue.main.async { [weak self] in
            self?.statusItem?.button?.performClick(nil)
        }
    }

    private func updateBell(_ state: NeedsYouState) {
        guard let button = statusItem?.button else { return }
        button.image = BellImage.image(for: state.bell, orange: settings.orangeBell)
        let description = Format.bellDescription(state.bell)
        button.setAccessibilityLabel(description)
        button.toolTip = description
    }

    /// The canonical DragonKit block: About, Check for Updates…, Settings…, Quit, as in the
    /// agreed menu. A Debug build keeps the item but it only opens the Updates pane: it never
    /// starts or calls the production updater, so it has no route to the production appcast.
    private var lifecycleItems: [NSMenuItem] {
        DragonAppMenu.items(DragonAppMenu.Config(
            appName: appName,
            onAbout: { [weak self] in self?.openAbout() },
            onSettings: { [weak self] in self?.openSettings() },
            onCheckForUpdates: { [weak self] in self?.checkForUpdates() }
        ))
    }

    private func openSettings() {
        settingsController.show()
    }

    private func openAbout() {
        selection.paneID = "about"
        settingsController.show()
    }

    private func checkForUpdates() {
        guard !AppIdentity.isDebug else {
            selection.paneID = "updates"
            settingsController.show()
            return
        }
        updater.checkForUpdates()
    }

    private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Rebuilt on every open: the panel with the latest snapshot, then the DragonKit block.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        messageInOpenMenu = model.openMessage

        let panel = MenuPanelView(
            model: model,
            now: Date(),
            onCheckNow: { [weak self] in self?.model.checkNow() },
            onOpen: { [weak self, weak menu] item in
                menu?.cancelTracking()
                self?.opener.open(item)
            }
        )
        let hosting = NSHostingView(rootView: panel)
        hosting.frame.size = hosting.fittingSize
        let panelItem = NSMenuItem()
        panelItem.view = hosting
        menu.addItem(panelItem)

        menu.addItem(.separator())
        for item in lifecycleItems { menu.addItem(item) }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard let shown = messageInOpenMenu else { return }
        messageInOpenMenu = nil
        if model.openMessage == shown { model.openMessage = nil }
    }
}

/// Host-owned settings selection.
@MainActor
@Observable
final class SettingsSelection {
    var paneID: String?
}

private struct SettingsRoot: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let appName: String
    let panesBuilder: () -> [AnySettingsPane]
    let selection: SettingsSelection

    var body: some View {
        SettingsPaneList(appName: appName, panes: panesBuilder(), selection: selection)
            .dragonLocalized()
    }
}

private struct SettingsPaneList: View {
    let appName: String
    let panes: [AnySettingsPane]
    @Bindable var selection: SettingsSelection

    var body: some View {
        SettingsShell(appName: appName, panes: panes, selection: $selection.paneID)
    }
}
