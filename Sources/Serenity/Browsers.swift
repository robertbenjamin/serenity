import AppKit

enum Browsers {
    static let names = ["com.apple.Safari": "Safari", "com.google.Chrome": "Chrome"]

    private static var access: [String: Bool] = [:]
    private static var asking: Set<String> = []
    private static var readers: [String: NSAppleScript] = [:]

    static var denied: [String] {
        access.filter { !$0.value }.compactMap { names[$0.key] }.sorted()
    }

    private static var running: [String] {
        names.keys.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    static var isHealthy: Bool {
        running.allSatisfy { access[$0] == true }
    }

    static func prepare() {
        for id in running where access[id] != true { requestAccess(to: id) }
    }

    static func tabs() -> [String: [String]] {
        var result: [String: [String]] = [:]
        for id in running {
            guard access[id] == true else {
                requestAccess(to: id)
                continue
            }
            if readers[id] == nil {
                readers[id] = NSAppleScript(source: """
                set found to {}
                with timeout of 2 seconds
                    tell application id "\(id)"
                        repeat with w in windows
                            try
                                set found to found & (URL of tabs of w)
                            end try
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

    static func redirect(_ url: String, in id: String, to destination: String) {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var error: NSDictionary?
        NSAppleScript(source: """
        with timeout of 2 seconds
            tell application id "\(id)"
                repeat with w in windows
                    try
                        repeat with t in tabs of w
                            if URL of t is \(quoted(url)) then set URL of t to \(quoted(destination))
                        end repeat
                    end try
                end repeat
            end tell
        end timeout
        """)?.executeAndReturnError(&error)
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
