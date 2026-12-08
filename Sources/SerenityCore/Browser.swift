import Foundation

/// A browser whose tabs Serenity can read and move with Apple Events.
public struct Browser: Sendable {
    public enum Scripting: Sendable {
        /// Safari's dictionary. Some of its windows have no tab, so a window that gives no address is skipped.
        case safari
        /// Chromium's dictionary. Every window has a tab in front, so a window that gives no address is a failure.
        case chromium
    }

    public let name: String
    /// The name of the executable. The guard and the blocker both find a running browser by it,
    /// so a browser is never left open without being read.
    public let process: String
    public let scripting: Scripting

    init(name: String, process: String, scripting: Scripting = .chromium) {
        self.name = name
        self.process = process
        self.scripting = scripting
    }

    // Each entry was checked against the scripting dictionary inside the browser's app bundle.
    public static let supported = [
        Browser(name: "Safari", process: "Safari", scripting: .safari),
        Browser(name: "Safari Technology Preview", process: "Safari Technology Preview", scripting: .safari),
        Browser(name: "Chrome", process: "Google Chrome"),
        Browser(name: "Chrome Canary", process: "Google Chrome Canary"),
        Browser(name: "Chromium", process: "Chromium"),
        Browser(name: "Edge", process: "Microsoft Edge"),
        Browser(name: "Brave", process: "Brave Browser"),
        Browser(name: "Vivaldi", process: "Vivaldi"),
        Browser(name: "Opera", process: "Opera"),
        Browser(name: "Comet", process: "Comet"),
        Browser(name: "Arc", process: "Arc"),
        Browser(name: "Dia", process: "Dia"),
    ]
}

/// Notices a browser that does not move its blocked pages:
/// a page that was sent to the block page is in front again one tick later.
public struct StuckBrowsers: Sendable {
    private var sent: [String: Set<String>] = [:]
    public private(set) var ids: Set<String> = []

    public init() {}

    /// - Parameter sent: the addresses that were sent to the block page on this tick, by browser.
    public mutating func update(sent now: [String: Set<String>]) {
        ids = Set(now.filter { !$0.value.isDisjoint(with: sent[$0.key] ?? []) }.keys)
        sent = now
    }
}
