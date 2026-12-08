import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings(model: model) }
            Tab("Lists", systemImage: "list.bullet") { ListSettings(model: model) }
            Tab("Schedule", systemImage: "calendar") { ScheduleSettings(model: model) }
        }
        .background(WindowTitle(title: "Serenity"))
        .tint(.serenity)
        .frame(width: 520, height: 500)
        .disabled(model.isLocked)
    }
}
