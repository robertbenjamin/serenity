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
                Button("Custom Break…") { openCustom() }
                    .disabled(minutes < 1)
            }
            Divider()
            Button("End Focus (\(model.remaining(until: session.end)) Left)") { model.unfocus() }
                .disabled(model.isLocked)
            if let exit = model.guardStatus?.exitRemaining {
                Button("Cancel Unlock (\(model.remaining(until: model.now.addingTimeInterval(exit))) Left)") {
                    model.requestUnlock(cancel: true)
                }
            } else if model.lock != nil {
                Button("Unlock with Password") { model.requestUnlock() }
            }
        } else {
            Button("Focus for \(model.config.focusMinutes) \(model.config.focusMinutes == 1 ? "Minute" : "Minutes")") {
                model.focus(minutes: model.config.focusMinutes)
            }
            Button("Custom Focus…") { openCustom() }
        }
        Divider()
        if let update = model.update {
            Button(
                model.updateState == .installing ? "Updating…"
                    : !model.canUpdate ? "Update to \(update.version) After Locked Focus"
                    : model.updateState == .installFailed ? "Update Failed, Try Again…"
                    : "Update to \(update.version)…"
            ) { model.installUpdate() }
                .disabled(model.updateState.isBusy || !model.canUpdate)
        }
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

    private func openCustom() {
        // Shown while the menu is still open, the panel loses key status to the app in front when the menu closes.
        RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { CustomPanel.show(model: model) } }
    }

    private func bringToFront() {
        // A menu bar app cannot take focus, so it becomes a regular app while one of its windows is open.
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.canBecomeMain && window.isVisible { window.makeKeyAndOrderFront(nil) }
        }
    }
}

/// A panel that takes the keyboard without making Serenity the active app, so it needs no Dock icon and
/// no activation. Not a modal alert: a modal stops the main actor, and the guard then quits browsers.
enum CustomPanel {
    private static var panel: NSPanel?

    static func show(model: AppModel) {
        if let panel, panel.isVisible { return panel.makeKeyAndOrderFront(nil) }
        // A fresh panel each time, laid out before it is shown: a reused or unsized panel came up blank.
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = model.session != nil ? "Custom Break" : "Custom Focus"
        let host = NSHostingController(rootView: CustomLength(model: model) { panel.close() })
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }
}

struct CustomLength: View {
    let model: AppModel
    @State private var text = ""
    @FocusState private var isFocused: Bool
    let close: () -> Void

    // The menu offers a custom break during a session and a custom focus outside one.
    private var isBreak: Bool { model.session != nil }
    private var breakLeft: Int { Int(model.breakAllowance / 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isBreak ? "Break length in minutes (\(breakLeft) left)" : "Focus length in minutes")
            TextField("Minutes", text: $text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onChange(of: text) { _, new in
                    let digits = String(new.filter { $0.isASCII && $0.isNumber }.prefix(3))
                    if digits != new { text = digits }
                }
                .onSubmit(start)
            HStack {
                Spacer()
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
                // Return starts through onSubmit: a default button as well could start twice.
                Button(isBreak ? "Start Break" : "Start Focus", action: start)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 268)
        .tint(.serenity)
        .onAppear {
            text = String(isBreak ? min(model.config.breakMinutes, breakLeft) : model.config.focusMinutes)
            // Focus set during onAppear is dropped: the panel is not key yet.
            DispatchQueue.main.async { isFocused = true }
        }
    }

    private func start() {
        let wasBreak = isBreak
        close()
        guard let minutes = Int(text), minutes > 0 else { return }
        if wasBreak { model.takeBreak(minutes: min(minutes, 720)) } else { model.focus(minutes: min(minutes, 720)) }
    }
}
