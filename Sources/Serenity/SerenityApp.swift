import SwiftUI

@main
struct SerenityApp: App {
    @State private var model = AppModel()

    init() {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated {
                if !NSApp.windows.contains(where: { $0 !== closing && $0.canBecomeMain && $0.isVisible }) {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuLabel(model: model)
        }
        Settings {
            SettingsView(model: model)
        }
        Window("Custom Duration", id: "custom") {
            CustomDurationView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

struct MenuLabel: View {
    let model: AppModel

    var body: some View {
        if let session = model.session {
            let symbol = model.breakEnd == nil ? "leaf.fill" : "cup.and.saucer.fill"
            if model.config.showCountdown {
                Label(model.remaining(until: model.breakEnd ?? session.end), systemImage: symbol)
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
            } else {
                Image(systemName: symbol)
            }
        } else {
            Image(systemName: "leaf")
                .accessibilityLabel("Serenity")
        }
    }
}

struct MenuContent: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let session = model.session {
            Text("\(session.list.name), \(session.list.mode == .block ? "block list" : "allow list")")
            if let exit = model.guardStatus?.exitRemaining {
                Text("Unlocks in \(model.remaining(until: Date.now.addingTimeInterval(exit)))")
                Button("Cancel Unlock…") { model.requestUnlock(cancel: true) }
            } else if model.lock != nil {
                Text("Locked by the guard")
                Button("Unlock with Password…") { model.requestUnlock() }
            }
            if let breakEnd = model.breakEnd {
                Button("End Break (\(model.remaining(until: breakEnd)) left)") { model.endBreak() }
            } else if model.canTakeBreaks {
                let minutes = min(model.config.breakMinutes, Int(model.breakAllowance / 60))
                if minutes > 0 {
                    Button("Break for \(minutes) \(minutes == 1 ? "Minute" : "Minutes")") { model.takeBreak(minutes: minutes) }
                } else {
                    let next = model.nextBreak.flatMap { $0 < session.end ? $0 : nil }
                    Button(next.map { "Next Break at \($0.timeText)" } ?? "No Breaks Left") {}
                        .disabled(true)
                }
                Button("Custom Break…") { openCustom(isBreak: true) }
                    .disabled(minutes < 1)
            }
            Divider()
            Button("End Focus (\(model.remaining(until: session.end)) left)") { model.unfocus() }
                .disabled(model.isLocked)
        } else {
            Button("Focus for \(model.config.focusMinutes) Minutes") {
                model.focus(minutes: model.config.focusMinutes)
            }
            Button("Custom Focus…") { openCustom(isBreak: false) }
        }
        Divider()
        Button("Settings…") {
            openSettings()
            bringToFront()
        }
        .keyboardShortcut(",")
        if model.guardStatus == nil {
            Button("Quit Serenity") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
                .disabled(model.session != nil)
        }
    }

    private func openCustom(isBreak: Bool) {
        model.customIsBreak = isBreak
        openWindow(id: "custom")
        bringToFront()
    }

    private func bringToFront() {
        // A menu bar app cannot take focus, so it becomes a regular app while one of its windows is open.
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.canBecomeMain { window.makeKeyAndOrderFront(nil) }
        }
    }
}

struct CustomDurationView: View {
    let model: AppModel
    @State private var minutes = 30
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.customIsBreak ? "Take a Break" : "Start a Focus Session")
                .font(.headline)
            HStack {
                NumberField(label: "Minutes", value: $minutes, range: 1...720)
                Text("minutes")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(model.customIsBreak ? "Start Break" : "Start Focus") {
                    if model.customIsBreak {
                        model.takeBreak(minutes: minutes)
                    } else {
                        model.focus(minutes: minutes)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(minutes < 1)
            }
        }
        .padding(Layout.margin)
        .frame(width: 280)
        .tint(.serenity)
    }
}
