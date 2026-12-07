import Foundation

public enum ListMode: String, Codable, Sendable, CaseIterable {
    case block, allow
}

public struct ChannelData: Codable, Sendable, Equatable {
    public var id: String?
    public var handle: String?
    public var videos: Set<String>
    public var playlists: Set<String>
    public var fetched: Date

    public init(id: String? = nil, videos: Set<String> = [], playlists: Set<String> = [], fetched: Date = .now) {
        self.id = id
        self.videos = videos
        self.playlists = playlists
        self.fetched = fetched
    }
}

public struct YouTubeRef: Equatable, Sendable {
    public var video: String?
    public var playlist: String?
    public var channel: String?

    public init?(_ components: URLComponents) {
        guard let host = components.host?.lowercased() else { return nil }
        let segments = components.path.split(separator: "/").map(String.init)
        func query(_ name: String) -> String? {
            components.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        if host == "youtu.be" {
            video = segments.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host.hasSuffix("youtube-nocookie.com") {
            guard let first = segments.first else { return nil }
            switch first {
            case "watch":
                video = query("v")
                playlist = query("list")
            case "playlist":
                playlist = query("list")
            case "shorts", "embed", "live", "v":
                video = segments.dropFirst().first
            case "channel", "c", "user":
                channel = segments.dropFirst().first.map { "\(first)/\($0)" }
            default:
                if first.hasPrefix("@"), first.count > 1 { channel = first }
            }
        }
        if video == nil, playlist == nil, channel == nil { return nil }
    }
}

public struct Target: Sendable {
    public let url: String
    public let host: String
    public let path: String
    public let youtube: YouTubeRef?

    public init?(_ url: String) {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty
        else { return nil }
        self.url = url
        self.host = host
        self.path = (components.percentEncodedPath + (components.percentEncodedQuery.map { "?" + $0 } ?? "")).lowercased()
        self.youtube = YouTubeRef(components)
    }
}

struct Matcher: Sendable {
    var all = false
    var hosts: [String: [String]] = [:]
    var regexes: [NSRegularExpression] = []
    var videos: Set<String> = []
    var playlists: Set<String> = []
    var channels: [String] = []

    mutating func add(_ rule: String) {
        if rule == "*" {
            all = true
            return
        }
        if rule.count > 2, rule.hasPrefix("/"), rule.hasSuffix("/") {
            addRegex(String(rule.dropFirst().dropLast()))
            return
        }
        var rest = Substring(rule)
        if let scheme = rest.range(of: "://") { rest = rest[scheme.upperBound...] }
        if rest.hasPrefix("*.") { rest = rest.dropFirst(2) }
        if rest.lowercased().hasPrefix("www.") { rest = rest.dropFirst(4) }
        while rest.hasSuffix("*") || rest.hasSuffix("/") { rest = rest.dropLast() }
        guard !rest.isEmpty else { return }

        if rest.contains("*") {
            let pattern = NSRegularExpression.escapedPattern(for: String(rest)).replacingOccurrences(of: "\\*", with: ".*")
            addRegex("^https?://([^/]*\\.)?" + pattern)
            return
        }
        if let components = URLComponents(string: "https://" + rest), let ref = YouTubeRef(components) {
            if let video = ref.video {
                videos.insert(video)
                return
            }
            if let playlist = ref.playlist {
                playlists.insert(playlist)
                return
            }
            if let channel = ref.channel { channels.append(channel) }
        }
        let slash = rest.firstIndex(of: "/") ?? rest.endIndex
        hosts[rest[..<slash].lowercased(), default: []].append(rest[slash...].lowercased())
    }

    mutating func expand(_ known: [String: ChannelData]) {
        for key in channels {
            guard let data = known[key.lowercased()] else { continue }
            videos.formUnion(data.videos)
            playlists.formUnion(data.playlists)
            for path in [data.id.map { "/channel/\($0)" }, data.handle.map { "/\($0)" }] {
                if let path { hosts["youtube.com", default: []].append(path.lowercased()) }
            }
        }
    }

    private mutating func addRegex(_ pattern: String) {
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            regexes.append(regex)
        }
    }

    func matches(_ target: Target) -> Bool {
        if all { return true }
        if let youtube = target.youtube {
            if let video = youtube.video, videos.contains(video) { return true }
            if let playlist = youtube.playlist, playlists.contains(playlist) { return true }
        }
        var host = Substring(target.host)
        while true {
            if let prefixes = hosts[String(host)], prefixes.contains(where: { target.path.hasPrefix($0) }) {
                return true
            }
            guard let dot = host.firstIndex(of: ".") else { break }
            host = host[host.index(after: dot)...]
        }
        let range = NSRange(target.url.startIndex..., in: target.url)
        return regexes.contains { $0.firstMatch(in: target.url, range: range) != nil }
    }
}

public struct RuleSet: Sendable {
    public let mode: ListMode
    public private(set) var ruleCount = 0
    public private(set) var allowedChannels: [String] = []
    var entries = Matcher()
    var exceptions = Matcher()

    public init(text: String, mode: ListMode, channels: [String: ChannelData] = [:]) {
        self.mode = mode
        for line in text.split(whereSeparator: \.isNewline) {
            var rule = line.trimmingCharacters(in: .whitespaces)
            guard !rule.isEmpty, !rule.hasPrefix("#") else { continue }
            ruleCount += 1
            if rule.hasPrefix("+") {
                rule.removeFirst()
                exceptions.add(rule.trimmingCharacters(in: .whitespaces))
            } else {
                entries.add(rule)
            }
        }
        allowedChannels = mode == .allow ? entries.channels + exceptions.channels : exceptions.channels
        entries.expand(channels)
        exceptions.expand(channels)
    }

    public var channels: [String] { entries.channels + exceptions.channels }

    public func blocks(_ url: String) -> Bool {
        guard let target = Target(url) else { return false }
        switch mode {
        case .block: return entries.matches(target) && !exceptions.matches(target)
        case .allow: return !entries.matches(target) && !exceptions.matches(target)
        }
    }
}
