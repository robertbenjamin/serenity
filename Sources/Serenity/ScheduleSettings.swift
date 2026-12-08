import SerenityCore
import SwiftUI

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
        model.list(schedule.listID)?.name ?? "This schedule"
    }

    private func status(_ schedule: Schedule) -> ScheduleRow.Status? {
        guard let end = schedule.end(containing: model.now), let session = model.session,
              session.end == end, session.list.id == schedule.listID else { return nil }
        if let breakEnd = model.breakEnd {
            return .init(text: "On a break until \(breakEnd.timeText)", color: .orange)
        }
        return .init(text: "Active until \(end.timeText)", color: .green)
    }

    private var pendingTitle: String {
        guard let pending else { return "" }
        guard let new = pending.new, new.end(containing: Date()) != nil else { return "“\(name(pending.old))” stops blocking right now" }
        return "“\(name(new))” starts blocking right now"
    }

    private var pendingMessage: String {
        guard let end = pending?.new?.end(containing: Date()) else {
            let end = pending?.old.end(containing: Date())?.timeText
            return end.map { "It would run until \($0)." } ?? ""
        }
        let until = "It runs until \(end.timeText)."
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
            .withoutInitialFocus()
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
