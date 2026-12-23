import SwiftUI

struct GeneralSettings: View {
    @Bindable var model: AppModel
    @State private var isChoosingFolder = false
    @State private var isUninstalling = false
    @State private var isLocking = false

    var body: some View {
        Form {
            // Disabling the form itself would also stop it from scrolling.
            Group {
                if !model.deniedBrowsers.isEmpty {
                    Label(
                        "Serenity cannot read tabs in \(model.deniedBrowsers.formatted()). Allow it in System Settings, Privacy & Security, Automation.",
                        systemImage: "exclamationmark.triangle"
                    )
                }
                Section("Quick Focus") {
                    Picker("List", selection: $model.config.defaultListID) {
                        ForEach(model.config.lists) { Text($0.name).tag($0.id) }
                    }
                    LabeledContent("Length") {
                        NumberField(label: "Minutes of focus", value: $model.config.focusMinutes, range: 1...720)
                        Text("minutes")
                    }
                    Toggle("Show countdown in menu bar", isOn: $model.config.showCountdown)
                }
                Section("Breaks") {
                    Toggle("Allow breaks", isOn: $model.config.breaksEnabled)
                    Group {
                        LabeledContent("Quick break") {
                            NumberField(label: "Minutes of break", value: $model.config.breakMinutes, range: 1...120)
                            Text("minutes")
                        }
                        LabeledContent("Break budget") {
                            NumberField(label: "Minutes of break", value: $model.config.breakAllowanceMinutes, range: 1...240)
                            Text("minutes every")
                            NumberField(label: "Hours", value: $model.config.breakPeriodHours, range: 1...24)
                            Text(model.config.breakPeriodHours == 1 ? "hour" : "hours")
                        }
                    }
                    .disabled(!model.config.breaksEnabled)
                }
                Section {
                    Toggle("Lock focus sessions", isOn: Binding { model.config.lockedMode } set: { isOn in
                        if isOn { isLocking = true } else { model.config.lockedMode = false }
                    })
                    .confirmationDialog(
                        model.session.map { "“\($0.list.name)” locks right now" } ?? "Lock focus sessions?",
                        isPresented: $isLocking
                    ) {
                        Button(model.session == nil ? "Turn On" : "Lock Now") { model.config.lockedMode = true }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        let wait = model.config.exitWaitMinutes ?? 10
                        Text((model.session.map { "You cannot end it or change settings until \($0.end.timeText)." }
                            ?? "Once a focus session starts, you cannot end it or change settings.")
                            + (model.guardStatus != nil ? "\n\nLeaving early takes your admin password and a \(wait) minute wait." : ""))
                    }
                    if model.guardStatus != nil {
                        LabeledContent("Exit wait") {
                            NumberField(
                                label: "Minutes of wait",
                                value: Binding { model.config.exitWaitMinutes ?? 10 } set: { model.config.exitWaitMinutes = $0 },
                                range: 5...240
                            )
                            Text("minutes")
                        }
                    }
                } header: {
                    Text("Locked Mode")
                } footer: {
                    Text(model.guardStatus != nil
                        ? "The guard enforces locked focus sessions: no changes, breaks only within your budget, and browsers quit if Serenity is stopped. To leave early, unlock with your admin password and wait."
                        : "While a focus session runs, you cannot end it or change settings. The guard is not installed, so quitting Serenity still ends the session.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section("Updates") {
                    UpdateRow(model: model)
                    Toggle("Download updates automatically", isOn: Binding { model.config.downloadsUpdates ?? true } set: { model.config.downloadsUpdates = $0 })
                }
                Section("System") {
                    Toggle("Keep the YouTube helper up to date", isOn: $model.config.updatesYtDlp)
                    LabeledContent("Settings folder") {
                        Text(Store.shared.pathComponents.suffix(2).joined(separator: "/"))
                            .help(Store.shared.path(percentEncoded: false))
                        Button("Choose…") { isChoosingFolder = true }
                            .tint(nil)
                    }
                    .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                        if let folder = try? result.get() { model.useFolder(folder) }
                    }
                    LabeledContent("Uninstall Serenity") {
                        Button("Uninstall…") { isUninstalling = true }
                            .tint(nil)
                    }
                    .confirmationDialog("Uninstall Serenity?", isPresented: $isUninstalling) {
                        Button("Uninstall", role: .destructive) { model.uninstall() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This removes the app and its guard, and asks for your Mac password. Your lists and settings stay.")
                    }
                }
            }
            .disabled(model.isLocked)
        }
        .formStyle(.grouped)
        .withoutInitialFocus()
    }
}
