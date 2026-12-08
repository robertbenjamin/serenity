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
        .frame(width: 520, height: 500)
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
                Toggle("Locked mode", isOn: $model.config.lockedMode)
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
                Text("Lock")
            } footer: {
                Text(model.guardStatus != nil
                    ? "The guard enforces locked sessions: no breaks, no changes, and browsers quit if Serenity is stopped. To leave early, unlock with your admin password and wait."
                    : "While a session runs, you cannot stop it or change settings. The guard is not installed, so quitting Serenity still ends the block.")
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
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                for window in NSApp.windows where window.firstResponder is NSTextView { window.makeFirstResponder(nil) }
            }
        }
    }
}

struct NumberField: View {
    var label: String
    @Binding var value: Int
    var range: ClosedRange<Int>

    var body: some View {
        TextField(label, value: $value, format: .number)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .frame(width: 44)
            .onChange(of: value) { _, new in value = min(max(new, range.lowerBound), range.upperBound) }
    }
}

struct ListSettings: View {
    @Bindable var model: AppModel
    @State private var selection: UUID?
    @State private var isImporting = false
    @State private var isConfirming = false
    @State private var isRemoving = false
    @AppStorage("listSidebarWidth") private var sidebarWidth = 176.0
    @State private var dragStart: Double?

    private var selected: Binding<BlockList>? {
        $model.config.lists.first { $0.id == (selection ?? model.config.lists.first?.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            List(model.config.lists, selection: Binding { selection ?? model.config.lists.first?.id } set: { selection = $0 }) { list in
                Label(list.name, systemImage: list.mode == .block ? "nosign" : "checkmark.circle")
                    .badge(model.drafts[list.id] == nil ? nil : Text("Edited"))
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Add List", systemImage: "plus") { selection = model.addList() }
                    Button("Remove List", systemImage: "minus") { isRemoving = true }
                        .disabled(model.config.lists.count < 2)
                        .confirmationDialog("Remove “\(selected?.wrappedValue.name ?? "")”?", isPresented: $isRemoving) {
                            Button("Remove", role: .destructive) {
                                if let id = selected?.wrappedValue.id {
                                    selection = nil
                                    model.removeList(id)
                                }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            let next = model.config.lists.first { $0.id != selected?.wrappedValue.id }?.name ?? ""
                            Text("Its file moves to the Trash. Schedules and quick focus that use it switch to “\(next)”.")
                        }
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(10)
            }
            .frame(width: min(max(sidebarWidth, 140), 200))
            Divider()
                .overlay {
                    Color.clear
                        .frame(width: 9)
                        .contentShape(.rect)
                        .pointerStyle(.columnResize)
                        .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                            let start = dragStart ?? sidebarWidth
                            dragStart = start
                            sidebarWidth = min(max(start + drag.translation.width, 140), 200)
                        }.onEnded { _ in dragStart = nil })
                }
            if let selected {
                editor(for: selected)
            }
        }
    }

    private func editor(for list: Binding<BlockList>) -> some View {
        let id = list.wrappedValue.id
        let draft = Binding { model.draft(id) } set: { model.setDraft($0, for: id) }
        let isEdited = model.drafts[id] != nil
        return VStack(alignment: .leading, spacing: 10) {
            TextField("List name", text: draft.name)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            ModePicker(mode: draft.mode)

            RuleEditor(text: draft.text)
                .id(id)
                .clipShape(.rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }

            VStack(alignment: .leading, spacing: 2) {
                Text(draft.wrappedValue.mode == .block
                    ? "One site per line. Start a line with + to allow something anyway, such as a YouTube channel."
                    : "One site or YouTube channel per line. Everything else is blocked.")
                Text(isEdited ? "Edited. Nothing changes until you save." : model.summary(of: id))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            HStack {
                Button("Import…") { isImporting = true }
                Spacer()
                Button("Revert") { model.setDraft(nil, for: id) }
                    .disabled(!isEdited)
                Button("Save") {
                    if model.isBlocking(with: id) { isConfirming = true } else { model.save(id) }
                }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
                .disabled(!isEdited)
            }
        }
        .confirmationDialog("“\(list.wrappedValue.name)” is blocking right now", isPresented: $isConfirming) {
            Button("Save and Apply Now") { model.save(id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new rules apply to your open tabs at once.")
        }
        .padding()
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) { model.append(text, toDraftOf: id) }
            }
        }
    }
}

struct ModePicker: NSViewRepresentable {
    @Binding var mode: ListMode

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: ["Block These Sites", "Allow Only These Sites"],
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        // SwiftUI's segmented picker cannot fill the width on macOS.
        control.segmentDistribution = .fillEqually
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setAccessibilityLabel("Mode")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.selectedSegment = mode == .block ? 0 : 1
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.fittingSize.width, height: nsView.fittingSize.height)
    }

    final class Coordinator: NSObject {
        var parent: ModePicker

        init(_ parent: ModePicker) {
            self.parent = parent
        }

        @objc func changed(_ control: NSSegmentedControl) {
            parent.mode = control.selectedSegment == 0 ? .block : .allow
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
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.defaultParagraphStyle = style
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.textStorage?.delegate = context.coordinator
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

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: RuleEditor

        func textStorage(
            _ storage: NSTextStorage,
            didProcessEditing edited: NSTextStorageEditActions,
            range: NSRange,
            changeInLength: Int
        ) {
            guard edited.contains(.editedCharacters) else { return }
            let text = storage.string as NSString
            text.enumerateSubstrings(in: text.paragraphRange(for: range), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
                var start = line.location
                while start < NSMaxRange(line), text.character(at: start) == 32 { start += 1 }
                let first = start < NSMaxRange(line) ? text.character(at: start) : 0
                let color: NSColor = first == 35 ? .secondaryLabelColor : first == 43 ? .systemGreen : .labelColor
                storage.addAttribute(.foregroundColor, value: color, range: line)
            }
        }

        init(_ parent: RuleEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}

struct TimeField: NSViewRepresentable {
    let label: String
    @Binding var minutes: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .hourMinute
        picker.delegate = context.coordinator
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.setAccessibilityLabel(label)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.parent = self
        if Self.minutes(of: picker.dateValue) != minutes {
            picker.dateValue = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSDatePicker, context: Context) -> CGSize? {
        // The control's own fitting size clips the AM/PM text.
        CGSize(width: nsView.fittingSize.width + 16, height: nsView.fittingSize.height)
    }

    static func minutes(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    final class Coordinator: NSObject, NSDatePickerCellDelegate {
        var parent: TimeField

        init(_ parent: TimeField) {
            self.parent = parent
        }

        @objc func changed(_ picker: NSDatePicker) {
            parent.minutes = TimeField.minutes(of: picker.dateValue)
        }

        func datePickerCell(
            _ cell: NSDatePickerCell,
            validateProposedDateValue proposed: AutoreleasingUnsafeMutablePointer<NSDate>,
            timeInterval: UnsafeMutablePointer<TimeInterval>?
        ) {
            let old = TimeField.minutes(of: cell.dateValue)
            let new = TimeField.minutes(of: proposed.pointee as Date)
            let target = Schedule.snapped(from: old, to: new)
            proposed.pointee = (proposed.pointee as Date).addingTimeInterval(TimeInterval(target - new) * 60) as NSDate
        }
    }
}

struct ScheduleSettings: View {
    @Bindable var model: AppModel

    @State private var pending: Change?

    struct Change {
        var old: Schedule
        var new: Schedule?
    }

    private func propose(_ new: Schedule?, for old: Schedule) {
        if (old.end(containing: Date()) != nil) == (new?.end(containing: Date()) != nil) {
            apply(Change(old: old, new: new))
        } else {
            pending = Change(old: old, new: new)
        }
    }

    private func apply(_ change: Change) {
        guard let index = model.config.schedules.firstIndex(where: { $0.id == change.old.id }) else { return }
        if let new = change.new { model.config.schedules[index] = new } else { model.config.schedules.remove(at: index) }
    }

    private func name(_ schedule: Schedule) -> String {
        model.config.lists.first { $0.id == schedule.listID }?.name ?? "This schedule"
    }

    private func status(_ schedule: Schedule) -> ScheduleRow.Status? {
        guard let end = schedule.end(containing: model.now), let session = model.session,
              session.end == end, session.list.id == schedule.listID else { return nil }
        if let breakEnd = model.breakEnd {
            return .init(text: "On a break until \(breakEnd.formatted(date: .omitted, time: .shortened))", color: .orange)
        }
        return .init(text: "Active until \(end.formatted(date: .omitted, time: .shortened))", color: .green)
    }

    private var pendingTitle: String {
        guard let pending else { return "" }
        guard let new = pending.new, new.end(containing: Date()) != nil else { return "“\(name(pending.old))” stops blocking right now" }
        return "“\(name(new))” starts blocking right now"
    }

    private var pendingMessage: String {
        guard let end = pending?.new?.end(containing: Date()) else {
            let end = pending?.old.end(containing: Date())?.formatted(date: .omitted, time: .shortened)
            return end.map { "It would run until \($0)." } ?? ""
        }
        let until = "It runs until \(end.formatted(date: .omitted, time: .shortened))."
        return model.config.lockedMode ? until + " Locked mode is on, so you cannot turn it off before then." : until
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.config.schedules) { saved in
                        ScheduleRow(schedule: Binding { saved } set: { propose($0, for: saved) }, lists: model.config.lists, status: status(saved)) {
                            propose(nil, for: saved)
                        }
                    }
                }
                .padding(16)
            }
            .confirmationDialog(pendingTitle, isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } }) {
                Button(pending?.new?.end(containing: Date()) == nil ? "Stop Blocking Now" : "Start Blocking Now") {
                    if let pending { apply(pending) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(pendingMessage)
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    for window in NSApp.windows where window.firstResponder is NSDatePicker { window.makeFirstResponder(nil) }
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

struct ScheduleRow: View {
    @Binding var schedule: Schedule
    var lists: [BlockList]
    var status: Status?
    var remove: () -> Void

    struct Status {
        var text: String
        var color: Color
    }

    private let weekdays = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
            Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    HStack {
                        Picker("List", selection: $schedule.listID) {
                            ForEach(lists) { Text($0.name).tag($0.id) }
                        }
                        .buttonSizing(.flexible)
                        .frame(width: 170)
                        Spacer(minLength: 0)
                        TimeField(label: "From", minutes: $schedule.start)
                        Text("to")
                        TimeField(label: "To", minutes: $schedule.end)
                    }
                    Toggle("Enabled", isOn: $schedule.isEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                GridRow {
                    HStack(spacing: 6) {
                        ForEach(weekdays, id: \.self) { day in
                            Toggle(isOn: Binding {
                                schedule.days.contains(day)
                            } set: { isOn in
                                if isOn { schedule.days.insert(day) } else { schedule.days.remove(day) }
                            }) {
                                Text(Calendar.current.veryShortWeekdaySymbols[day - 1]).frame(maxWidth: .infinity)
                            }
                            .toggleStyle(.button)
                            .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                        }
                    }
                    Button("Remove Schedule", systemImage: "trash", action: remove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            if let status {
                HStack(spacing: 6) {
                    Circle().fill(status.color).frame(width: 7, height: 7)
                    Text(status.text).font(.callout).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            }
            .labelsHidden()
            .padding(8)
        }
    }
}
