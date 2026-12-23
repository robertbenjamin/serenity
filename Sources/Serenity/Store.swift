import Foundation
import SerenityCore

nonisolated struct BlockList: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var mode = ListMode.block
}

nonisolated struct Config: Codable, Sendable {
    var lists: [BlockList]
    var schedules: [Schedule] = []
    var defaultListID: UUID
    var focusMinutes = 25
    var breakMinutes = 5
    var breaksEnabled = true
    var breakAllowanceMinutes = 10
    var breakPeriodHours = 1
    var lockedMode = false
    var showCountdown = true
    var updatesYtDlp = true
    // Optional, like every setting added later: an older config.json without it must still load.
    var downloadsUpdates: Bool?
    var exitWaitMinutes: Int?

    init() {
        let list = BlockList(name: "Distractions")
        lists = [list]
        defaultListID = list.id
    }
}

nonisolated enum Store {
    static let root = URL.applicationSupportDirectory.appending(path: "Serenity")
    static let folderKey = "syncFolder"
    static var shared: URL { UserDefaults.standard.string(forKey: folderKey).map { URL(filePath: $0) } ?? root }
    static var config: URL { shared.appending(path: "config.json") }
    static let channels = root.appending(path: "channels.json")
    static let blockPage = root.appending(path: "blocked.html")

    static func list(_ list: BlockList, among lists: [BlockList]) -> URL {
        func name(_ list: BlockList) -> String {
            list.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
                .trimmingCharacters(in: .whitespaces)
        }
        var file = name(list)
        let first = lists.first { name($0).lowercased() == file.lowercased() }
        if file.isEmpty || file.hasPrefix(".") || first?.id != list.id { file += " \(list.id.uuidString.prefix(4))" }
        return shared.appending(path: "lists/\(file).txt")
    }

    static func readConfig() -> Config? {
        (try? Data(contentsOf: config)).flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
    }

    static func loadConfig() -> Config {
        if let value = readConfig() { return value }
        try? FileManager.default.moveItem(at: config, to: shared.appending(path: "config.unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
        return Config()
    }

    static func loadChannels() -> [String: ChannelData] {
        guard let data = try? Data(contentsOf: channels) else { return [:] }
        return (try? JSONDecoder().decode([String: ChannelData].self, from: data)) ?? [:]
    }

    static func save(_ value: some Encodable, to url: URL) throws {
        try write(JSONEncoder().encode(value), to: url)
    }

    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func blockPageURL(for blocked: String) -> String {
        var components = URLComponents(url: blockPage, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "u", value: blocked)]
        return components?.string ?? blockPage.absoluteString
    }

    static func blockedURL(fromBlockPage url: String) -> String? {
        guard url.hasPrefix(blockPage.absoluteString) else { return nil }
        return URLComponents(string: url)?.queryItems?.first { $0.name == "u" }?.value
    }

    static let blockPageHTML = """
    <!doctype html>
    <html lang="en">
    <meta charset="utf-8">
    <meta name="color-scheme" content="light dark">
    <title>Blocked by Serenity</title>
    <style>
      body { font: 17px -apple-system, sans-serif; display: grid; place-content: center; height: 100vh; margin: 0; text-align: center; }
      h1 { font-size: 28px; font-weight: 600; margin: 0 0 8px; }
      p { margin: 0 0 12px; opacity: 0.6; }
    </style>
    <h1>Back to work</h1>
    <p id="site">This site is blocked during your focus session.</p>
    <p><a id="reopen" hidden>Reopen</a></p>
    <script>
      try {
        const url = new URL(new URLSearchParams(location.search).get("u"));
        if (url.protocol === "https:" || url.protocol === "http:") {
          document.getElementById("site").textContent = url.hostname + " is blocked during your focus session.";
          const link = document.getElementById("reopen");
          link.href = url.href;
          link.hidden = false;
        }
      } catch {}
    </script>
    </html>
    """
}
