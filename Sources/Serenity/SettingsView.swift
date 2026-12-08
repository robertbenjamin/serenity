import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { locked { GeneralSettings(model: model) } }
            Tab("Lists", systemImage: "list.bullet") { locked { ListSettings(model: model) } }
            Tab("Schedule", systemImage: "calendar") { locked { ScheduleSettings(model: model) } }
        }
        .background(WindowTitle(title: "Serenity"))
        .tint(.serenity)
        .frame(width: 520, height: 500)
    }

    private func locked(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            LockBar(model: model)
            content()
        }
    }
}

struct LockBar: View {
    let model: AppModel

    var body: some View {
        if model.isLocked, let session = model.session {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                if let exit = model.guardStatus?.exitRemaining {
                    Text("Unlocks at \(model.now.addingTimeInterval(exit).timeText)")
                    Spacer()
                    Button("Cancel Unlock…") { model.requestUnlock(cancel: true) }
                } else {
                    Text("Locked until \(session.end.timeText)")
                    Spacer()
                    if model.lock != nil {
                        Button("Unlock…") { model.requestUnlock() }
                    }
                }
            }
            .buttonStyle(.borderless)
            .tint(nil)
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, Layout.bar)
            Divider()
        }
    }
}
