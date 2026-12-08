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

    /// Process names of browsers that Serenity cannot read. They stay closed for a whole locked session.
    public static let unsupported: Set = ["firefox", "zen", "Tor Browser", "Orion", "DuckDuckGo", "ChatGPT Atlas"]

    /// How long the guard waits before it closes browsers. The blocker restarts within seconds,
    /// and a busy browser or a permission question that waits for an answer is a short failure.
    public static let patience = Duration.seconds(20)

    /// The processes the guard closes during a locked session.
    /// - Parameters:
    ///   - silence: the time since the blocker last reported.
    ///   - unreadable: for how long the blocker has reported each of these processes as unreadable.
    public static func toClose(silence: Duration, unreadable: [String: Duration]) -> Set<String> {
        var doomed = unsupported
        if silence > patience { doomed.formUnion(supported.map(\.process)) }
        return doomed.union(unreadable.filter { $0.value > patience }.keys)
    }
}
