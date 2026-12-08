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
        let change = Change(old: old, new: new)
        let winner = model.config.schedules.active(at: Date())?.schedule
        if new != nil, applied(change).active(at: Date())?.schedule.id == winner?.id {
            model.config.schedules = applied(change)
        } else {
            pending = change
        }
    }

    private func applied(_ change: Change) -> [Schedule] {
        var schedules = model.config.schedules
        guard let index = schedules.firstIndex(where: { $0.id == change.old.id }) else { return schedules }
        if let new = change.new { schedules[index] = new } else { schedules.remove(at: index) }
        return schedules
    }

    private var pendingWinner: (schedule: Schedule, end: Date)? {
        pending.flatMap { applied($0).active(at: Date()) }
    }

    private func name(_ schedule: Schedule) -> String {
        model.list(schedule.listID)?.name ?? "This schedule"
    }

    private func status(_ schedule: Schedule) -> ScheduleRow.Status? {
        guard let session = model.session, let winner = session.scheduleID else { return nil }
        guard winner == schedule.id else {
            guard let own = schedule.end(containing: Date()),
                  let top = model.config.schedules.first(where: { $0.id == winner }) else { return nil }
            return .init(text: "\(name(top)) takes priority until \(min(own, session.end).timeText)", color: .secondary)
        }
        let end = session.end
        if let breakEnd = model.breakEnd {
            return .init(text: "On a break until \(breakEnd.timeText)", color: .orange)
        }
        return .init(text: "Active until \(end.timeText)", color: .serenity)
    }

    private var pendingTitle: String {
        guard let pending else { return "" }
        if pending.new == nil { return "Remove the “\(name(pending.old))” schedule?" }
        guard let winner = pendingWinner else { return "“\(name(pending.old))” stops blocking right now" }
        return "“\(name(winner.schedule))” starts blocking right now"
    }

    private var pendingMessage: String {
        if pending?.new == nil {
            guard let pending, model.config.schedules.active(at: Date())?.schedule.id == pending.old.id else { return "" }
            return pendingWinner.map { "“\(name($0.schedule))” takes over right now." } ?? "It stops blocking right now."
        }
        guard let end = pendingWinner?.end else {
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
                // Without schedules the scroll view would shrink to its padding and squeeze the "No Schedules" overlay.
                .frame(maxWidth: .infinity)
                .padding(Layout.margin)
                .disabled(model.isLocked)
            }
            .confirmationDialog(pendingTitle, isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } }) {
                Button(pending?.new == nil ? "Remove" : pendingWinner == nil ? "Stop Blocking Now" : "Start Blocking Now",
                       role: pending?.new == nil ? .destructive : nil) {
                    if let pending { model.config.schedules = applied(pending) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(pendingMessage)
            }
            .withoutInitialFocus()
            .overlay {
                if model.config.schedules.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(spacing: 2) {
                            Text("No Schedules").font(.headline)
                            Text("A schedule starts a focus session on its own, on the days and at the times you pick.")
                                .hint()
                                .multilineTextAlignment(.center)
                        }
                        Button("Add Schedule", action: add)
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isLocked)
                    }
                    .frame(maxWidth: 280)
                }
            }
            if !model.config.schedules.isEmpty {
                Divider()
                Button("Add Schedule", systemImage: "plus", action: add)
                    .buttonStyle(.borderless)
                    .tint(nil)
                    .padding(Layout.bar)
                    .disabled(model.isLocked)
            }
        }
    }

    private func add() {
        var schedule = Schedule(listID: model.config.defaultListID)
        schedule.isEnabled = false
        model.config.schedules.append(schedule)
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
                            .frame(maxWidth: .infinity)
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
                                DayButton(day: day, isOn: schedule.days.contains(day)) {
                                    schedule.days.formSymmetricDifference([day])
                                }
                            }
                        }
                        Button("Remove Schedule", systemImage: "trash", action: remove)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .tint(nil)
                    }
                }
                if let status {
                    HStack(spacing: 6) {
                        Circle().fill(status.color).frame(width: 7, height: 7)
                        Text(status.text).hint()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .labelsHidden()
            .padding(8)
        }
    }
}

struct DayButton: View {
    let day: Int
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        let label = Text(Calendar.current.veryShortWeekdaySymbols[day - 1]).frame(maxWidth: .infinity)
        Group {
            if isOn {
                Button(action: toggle) { label }.buttonStyle(.borderedProminent)
            } else {
                Button(action: toggle) { label }.buttonStyle(.bordered).tint(nil)
            }
        }
        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
