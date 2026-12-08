import SerenityCore
import SwiftUI

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

enum Layout {
    static let margin = 20.0
    static let bar = 10.0
}

extension View {
    func hint() -> some View {
        font(.footnote).foregroundStyle(.secondary)
    }
}

extension Date {
    var timeText: String { formatted(date: .omitted, time: .shortened) }
}

extension View {
    /// SwiftUI focuses the first field when a settings tab opens, which shows a focus ring nobody asked for.
    func withoutInitialFocus() -> some View {
        onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                for window in NSApp.windows where window.firstResponder is NSText || window.firstResponder is NSDatePicker {
                    window.makeFirstResponder(nil)
                }
            }
        }
    }
}

/// A settings window takes the name of its selected tab as its title. This keeps one fixed title.
struct WindowTitle: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView { Holder(title: title) }

    func updateNSView(_ view: NSView, context: Context) {}

    final class Holder: NSView {
        private let title: String
        private var observation: NSKeyValueObservation?

        init(title: String) {
            self.title = title
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            let title = title
            observation = window?.observe(\.title, options: [.initial, .new]) { window, _ in
                MainActor.assumeIsolated {
                    if window.title != title { window.title = title }
                }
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
            .onChange(of: value) { _, new in value = new.clamped(to: range) }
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
