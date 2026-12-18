import DragonKit
import NeedsYouCore
import SwiftUI

/// General: startup, the bell, notifications, and the Macs this Orca is linked to.
/// No Language section while the app is English only.
struct GeneralPane: SettingsPane {
    let id = "general"
    let title = "app.pane.general"
    let systemImage = "gearshape"
    let settings: SettingsModel
    let model: AppModel

    var paneBody: some View { GeneralPaneView(settings: settings, model: model) }
}

private struct GeneralPaneView: View {
    @Bindable var settings: SettingsModel
    let model: AppModel

    var body: some View {
        DragonForm {
            DragonSection(LocalizedStringKey(L("app.general.startup"))) {
                Toggle(L("app.general.launchAtLogin"), isOn: $settings.launchAtLogin)
                    .dragonAnnotation(LocalizedStringKey(L("app.general.launchAtLoginHint")))
            }
            DragonSection(LocalizedStringKey(L("app.general.menuBar"))) {
                Toggle(L("app.general.orangeBell"), isOn: $settings.orangeBell)
                    .dragonAnnotation(LocalizedStringKey(L("app.general.orangeBellHint")))
            }
            DragonSection(LocalizedStringKey(L("app.general.notifications"))) {
                Toggle(L("app.general.banners"), isOn: $settings.bannersOn)
                    .dragonAnnotation(LocalizedStringKey(L("app.general.bannersHint")))
                Toggle(L("app.general.quietHours"), isOn: $settings.quietHoursOn)
                    .dragonAnnotation(LocalizedStringKey(L("app.general.quietHoursHint")))
                    .disabled(!settings.bannersOn)
            }
            DragonSection(LocalizedStringKey(L("app.general.macs"))) {
                if model.state.macs.isEmpty {
                    Text(L("app.menu.checking"))
                        .foregroundStyle(.secondary)
                }
                ForEach(model.state.macs) { result in
                    LabeledContent(result.mac.name) {
                        Text(Format.macStatus(result.status))
                            .foregroundStyle(result.status == .unreachable ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.secondary))
                    }
                }
                Picker(L("app.general.interval"), selection: $settings.checkIntervalSeconds) {
                    ForEach(AppSettings.intervalChoices, id: \.self) { seconds in
                        Text(Format.intervalLabel(seconds)).tag(seconds)
                    }
                }
                .dragonAnnotation(LocalizedStringKey(L("app.general.macsHint")))
            }
        }
    }
}
