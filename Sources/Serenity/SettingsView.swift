import SerenityCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings(model: model) }
            Tab("Lists", systemImage: "list.bullet") { ListSettings(model: model) }
            Tab("Schedule", systemImage: "calendar") { ScheduleSettings(model: model) }
        }
        .frame(width: 520, height: 400)
        .disabled(model.isLocked)
    }
}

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
            Section("Focus") {
                Picker("Quick focus uses", selection: $model.config.defaultListID) {
                    ForEach(model.config.lists) { Text($0.name).tag($0.id) }
                }
                Stepper("Quick focus lasts \(model.config.focusMinutes) minutes", value: $model.config.focusMinutes, in: 1...720)
                Toggle("Show countdown in menu bar", isOn: $model.config.showCountdown)
                Toggle("Locked mode", isOn: $model.config.lockedMode)
                if model.guardStatus != nil {
                    Stepper(
                        "Exit wait is \(model.config.exitWaitMinutes ?? 10) minutes",
                        value: Binding { model.config.exitWaitMinutes ?? 10 } set: { model.config.exitWaitMinutes = $0 },
                        in: 5...240, step: 5
                    )
                }
                Text(model.guardStatus != nil
                    ? "The guard enforces locked sessions: no breaks, no changes, and browsers quit if Serenity is stopped. To leave early, run sudo serenity-guard unlock and wait."
                    : "While a session runs, you cannot stop it or change settings. The guard is not installed, so quitting Serenity still ends the block.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Breaks") {
                Toggle("Allow breaks", isOn: $model.config.breaksEnabled)
                Group {
                    Stepper("Quick break lasts \(model.config.breakMinutes) minutes", value: $model.config.breakMinutes, in: 1...120)
                    LabeledContent("Break budget") {
                        HStack(spacing: 6) {
                            TextField("Minutes of break", value: $model.config.breakAllowanceMinutes, format: .number)
                                .frame(width: 44)
                            Text("minutes every")
                            TextField("Hours", value: $model.config.breakPeriodHours, format: .number)
                                .frame(width: 36)
                            Text(model.config.breakPeriodHours == 1 ? "hour" : "hours")
                        }
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder)
                    }
                    .onChange(of: model.config.breakAllowanceMinutes) { _, value in
                        model.config.breakAllowanceMinutes = min(max(value, 1), 240)
                    }
                    .onChange(of: model.config.breakPeriodHours) { _, value in
                        model.config.breakPeriodHours = min(max(value, 1), 24)
                    }
                }
                .disabled(!model.config.breaksEnabled)
            }
            Section("System") {
                Toggle("Keep the YouTube helper up to date", isOn: $model.config.updatesYtDlp)
                LabeledContent("Settings folder") {
                    Text(Store.shared.path(percentEncoded: false))
                        .lineLimit(1)
                        .truncationMode(.head)
                    Button("Choose…") { isChoosingFolder = true }
                }
                .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                    if let folder = try? result.get() { model.useFolder(folder) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ListSettings: View {
    @Bindable var model: AppModel
    @State private var selection: UUID?
    @State private var isImporting = false

    private var selected: Binding<BlockList>? {
        $model.config.lists.first { $0.id == (selection ?? model.config.lists.first?.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List($model.config.lists, selection: $selection) { $list in
                    TextField("Name", text: $list.name)
                }
                Divider()
                HStack {
                    Button("Add List", systemImage: "plus") { selection = model.addList() }
                    Button("Remove List", systemImage: "minus") {
                        if let id = selected?.wrappedValue.id {
                            selection = nil
                            model.removeList(id)
                        }
                    }
                    .disabled(model.config.lists.count < 2)
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 130)
            Divider()
            if let selected {
                editor(for: selected)
            }
        }
    }

    private func editor(for list: Binding<BlockList>) -> some View {
        let id = list.wrappedValue.id
        return VStack(alignment: .leading, spacing: 8) {
            Picker("Mode", selection: list.mode) {
                Text("Block these sites").tag(ListMode.block)
                Text("Allow only these sites").tag(ListMode.allow)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: list.wrappedValue.mode) { Task { await model.compileAll() } }

            RuleEditor(text: Binding { model.texts[id] ?? "" } set: { model.setText($0, for: id) })
                .id(id)
                .border(.separator)

            Text("One rule per line: a site, a page, or a YouTube channel link. Start a line with + for an exception.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                Text(model.summary(of: id))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Import…") { isImporting = true }
            }
        }
        .padding()
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) { model.append(text, to: id) }
            }
        }
    }
}

struct RuleEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.setAccessibilityLabel("Rules")
        view.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RuleEditor

        init(_ parent: RuleEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}

struct TimePicker: View {
    let label: String
    @Binding var minutes: Int

    var body: some View {
        Menu {
            ForEach(0..<24, id: \.self) { hour in
                Menu(time(hour * 60).formatted(.dateTime.hour())) {
                    ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { minute in
                        Button(time(hour * 60 + minute).formatted(date: .omitted, time: .shortened)) {
                            minutes = hour * 60 + minute
                        }
                    }
                }
            }
        } label: {
            Text(time(minutes).formatted(date: .omitted, time: .shortened))
                .monospacedDigit()
                .frame(width: 74, alignment: .leading)
        }
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(time(minutes).formatted(date: .omitted, time: .shortened))
    }

    private func time(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }
}

struct ScheduleSettings: View {
    @Bindable var model: AppModel

    private var weekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                ForEach($model.config.schedules) { $schedule in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Toggle("Enabled", isOn: $schedule.isEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            ForEach(weekdays, id: \.self) { day in
                                Toggle(isOn: Binding {
                                    schedule.days.contains(day)
                                } set: { isOn in
                                    if isOn { schedule.days.insert(day) } else { schedule.days.remove(day) }
                                }) {
                                    Text(Calendar.current.veryShortWeekdaySymbols[day - 1]).frame(width: 14)
                                }
                                .toggleStyle(.button)
                                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                            }
                            Spacer()
                            Button("Remove Schedule", systemImage: "minus.circle") {
                                model.config.schedules.removeAll { $0.id == schedule.id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                        HStack {
                            TimePicker(label: "From", minutes: $schedule.start)
                            Text("to")
                            TimePicker(label: "To", minutes: $schedule.end)
                            Spacer()
                            Picker("List", selection: $schedule.listID) {
                                ForEach(model.config.lists) { Text($0.name).tag($0.id) }
                            }
                            .fixedSize()
                        }
                    }
                    .labelsHidden()
                    .padding(.vertical, 8)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                }
            }
            .overlay {
                if model.config.schedules.isEmpty {
                    ContentUnavailableView("No Schedules", systemImage: "calendar", description: Text("A schedule starts a focus session with the list you pick."))
                }
            }
            Divider()
            Button("Add Schedule", systemImage: "plus") {
                var schedule = Schedule(listID: model.config.defaultListID)
                schedule.isEnabled = false
                model.config.schedules.append(schedule)
            }
            .padding(8)
        }
    }
}
