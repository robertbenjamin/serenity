import SwiftUI

struct GeneralSettings: View {
    @Bindable var model: AppModel
    @State private var isChoosingFolder = false

    var body: some View {
        Form {
            if !model.deniedBrowsers.isEmpty {
                Label(
                    "Serenity cannot read tabs in \(model.deniedBrowsers.formatted()). Allow it in System Settings, Privacy & Security, Automation.",
                    systemImage: "exclamationmark.triangle"
                )
            }
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 40, height: 40)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Serenity").font(.headline)
                        Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").hint()
                    }
                }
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
                Toggle("Lock focus sessions", isOn: $model.config.lockedMode)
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
                    ? "The guard enforces locked focus sessions: no breaks, no changes, and browsers quit if Serenity is stopped. To leave early, unlock with your admin password and wait."
                    : "While a focus session runs, you cannot end it or change settings. The guard is not installed, so quitting Serenity still ends the session.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("System") {
                Toggle("Keep the YouTube helper up to date", isOn: $model.config.updatesYtDlp)
                LabeledContent("Settings folder") {
                    Text(Store.shared.pathComponents.suffix(2).joined(separator: "/"))
                        .help(Store.shared.path(percentEncoded: false))
                    Button("Choose…") { isChoosingFolder = true }
                }
                .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                    if let folder = try? result.get() { model.useFolder(folder) }
                }
            }
        }
        .formStyle(.grouped)
        .withoutInitialFocus()
    }
}
