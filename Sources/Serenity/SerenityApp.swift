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

    var body: some View {
        if let session = model.session {
            Text(session.list.name)
            if let breakEnd = model.breakEnd {
                Button("End Break (\(model.remaining(until: breakEnd)) Left)") { model.endBreak() }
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
            Button("End Focus (\(model.remaining(until: session.end)) Left)") { model.unfocus() }
                .disabled(model.isLocked)
            if let exit = model.guardStatus?.exitRemaining {
                Button("Cancel Unlock (\(model.remaining(until: model.now.addingTimeInterval(exit))) Left)…") {
                    model.requestUnlock(cancel: true)
                }
            } else if model.lock != nil {
                Button("Unlock with Password…") { model.requestUnlock() }
            }
        } else {
            Button("Focus for \(model.config.focusMinutes) \(model.config.focusMinutes == 1 ? "Minute" : "Minutes")") {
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
        // The menu has to close before a modal alert can run.
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = isBreak ? "Custom Break" : "Custom Focus"
            alert.informativeText = isBreak ? "Break length in minutes" : "Focus length in minutes"
            alert.addButton(withTitle: isBreak ? "Start Break" : "Start Focus")
            alert.addButton(withTitle: "Cancel")
            let field = NSTextField(string: String(isBreak ? model.config.breakMinutes : model.config.focusMinutes))
            field.frame = NSRect(x: 0, y: 0, width: 228, height: 22)
            field.setAccessibilityLabel("Minutes")
            let digits = DigitsOnly()
            field.delegate = digits
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()
            if !NSApp.windows.contains(where: { $0.canBecomeMain && $0.isVisible }) { NSApp.setActivationPolicy(.accessory) }
            guard response == .alertFirstButtonReturn, let minutes = Int(field.stringValue), minutes > 0 else { return }
            if isBreak { model.takeBreak(minutes: min(minutes, 720)) } else { model.focus(minutes: min(minutes, 720)) }
        }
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

final class DigitsOnly: NSObject, NSTextFieldDelegate {
    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        field.stringValue = String(field.stringValue.filter { $0.isASCII && $0.isNumber }.prefix(3))
    }
}
