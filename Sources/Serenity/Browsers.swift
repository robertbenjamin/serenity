import AppKit
import SerenityCore

private extension Browser {
    var frontTab: String { scripting == .safari ? "current tab" : "active tab" }
}

enum Browsers {
    private static let known = Dictionary(uniqueKeysWithValues: Browser.supported.map { ($0.process, $0) })
    private static var access: [String: Bool] = [:]
    private static var asking: Set<String> = []
    private static var readers: [String: NSAppleScript] = [:]

    /// The running browsers by bundle identifier. They are found by process name, as the guard finds them,
    /// so a variant with its own identifier (a beta, Opera GX) is read too and not only left open.
    private static var running: [String: Browser] {
        var result: [String: Browser] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, let process = app.executableURL?.lastPathComponent else { continue }
            result[id] = known[process]
        }
        return result
    }

    static var denied: [String] {
        running.filter { access[$0.key] == false }.map(\.value.name).sorted()
    }

    /// Process names of the running browsers whose tabs cannot be read right now.
    static var unreadable: Set<String> {
        Set(running.filter { access[$0.key] != true }.map(\.value.process))
    }

    static func process(of id: String) -> String? {
        running[id]?.process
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
        let tab = "\(running[id]?.frontTab ?? "active tab") of w"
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

    private static func requestAccess(to id: String) {
        guard asking.insert(id).inserted else { return }
        Task {
            let status = await Task.detached {
                AEDeterminePermissionToAutomateTarget(NSAppleEventDescriptor(bundleIdentifier: id).aeDesc, typeWildCard, typeWildCard, true)
            }.value
            asking.remove(id)
            if status == noErr {
                access[id] = true
            } else if status == OSStatus(errAEEventNotPermitted) {
                access[id] = false
            }
        }
    }
}
