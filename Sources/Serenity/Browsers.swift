import AppKit
import SerenityCore

private extension Browser {
    var frontTab: String { scripting == .safari ? "current tab" : "active tab" }
}

/// Reads and moves the tabs of the running browsers. A browser is known here by its bundle identifier.
/// Only `unreadable` gives process names, for the guard, and only `denied` gives names to show.
enum Browsers {
    private static let known = Dictionary(uniqueKeysWithValues: Browser.supported.map { ($0.process, $0) })
    private static var running: [String: Browser] = [:]
    private static var seen: [String: Browser] = [:]
    private static var access: [String: Bool] = [:]
    private static var asking: Set<pid_t> = []
    private static var readers: [String: NSAppleScript] = [:]
    private static var stuck = StuckBrowsers()

    /// Looks up the running browsers, once per tick. They are found by process name, as the guard finds them,
    /// so a variant with its own bundle identifier and the same process name is read too and not only left open.
    static func refresh() {
        running = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, let process = app.executableURL?.lastPathComponent,
                  let browser = known[process] else { continue }
            running[id] = browser
        }
        seen.merge(running) { $1 }
    }

    /// Names of the browsers that Serenity may not read. A browser stays listed after the guard closed it.
    static var denied: [String] {
        Set(seen.filter { access[$0.key] == false }.map(\.value.name)).sorted()
    }

    /// Process names of the running browsers whose tabs cannot be read or moved right now.
    static var unreadable: Set<String> {
        Set(running.filter { access[$0.key] != true || stuck.ids.contains($0.key) }.map(\.value.process))
    }

    static func prepare() {
        for id in running.keys where access[id] != true { requestAccess(to: id) }
    }

    static func tabs() -> [String: [String]] {
        var result: [String: [String]] = [:]
        for (id, browser) in running {
            guard access[id] == true else {
                requestAccess(to: id)
                continue
            }
            if readers[id] == nil {
                var read = "set end of found to (URL of \(browser.frontTab) of w)"
                if browser.scripting == .safari { read = "try\n\(read)\nend try" }
                readers[id] = NSAppleScript(source: """
                set found to {}
                with timeout of 2 seconds
                    tell application id "\(id)"
                        repeat with w in windows
                            \(read)
                        end repeat
                    end tell
                end timeout
                return found
                """)
            }
            var error: NSDictionary?
            guard let list = readers[id]?.executeAndReturnError(&error) else {
                access[id] = nil
                continue
            }
            if list.numberOfItems > 0 {
                result[id] = (1...list.numberOfItems).compactMap { list.atIndex($0)?.stringValue }
            }
        }
        return result
    }

    // Only the tab in front of each window is read and moved: changing a tab's URL makes the browser come to the front.
    static func redirect(_ moves: [String: String], in id: String) {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        guard let browser = running[id] else { return }
        let tab = "\(browser.frontTab) of w"
        let cases = moves.map { "if u is \(quoted($0.key)) then set URL of \(tab) to \(quoted($0.value))" }
        let front = NSWorkspace.shared.frontmostApplication
        var error: NSDictionary?
        NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "\(id)"
                repeat with w in windows
                    try
                        set u to URL of \(tab)
                        \(cases.joined(separator: "\n                "))
                    end try
                end repeat
            end tell
        end timeout
        """)?.executeAndReturnError(&error)
        if let front, front.bundleIdentifier != id { front.activate() }
    }

    /// - Parameter blocked: the addresses that were sent to the block page on this tick, by browser.
    static func sent(_ blocked: [String: Set<String>]) {
        stuck.update(sent: blocked)
    }

    private static func requestAccess(to id: String) {
        // Asked by process: by bundle identifier macOS can hang without an answer, even when access was given.
        // A question that hangs anyway ends with its process: the next launch asks again.
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard let pid = (apps.first { $0.activationPolicy == .regular } ?? apps.first)?.processIdentifier,
              asking.insert(pid).inserted else { return }
        Task {
            let status = await Task.detached {
                AEDeterminePermissionToAutomateTarget(NSAppleEventDescriptor(processIdentifier: pid).aeDesc, typeWildCard, typeWildCard, true)
            }.value
            asking.remove(pid)
            if status == noErr {
                access[id] = true
            } else if status == OSStatus(errAEEventNotPermitted) {
                access[id] = false
            }
        }
    }
}
