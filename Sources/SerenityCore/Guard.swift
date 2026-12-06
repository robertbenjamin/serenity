import Foundation

public enum GuardInfo {
    public static let service = "com.robertbenjamin.Serenity.guard"
    public static let root = "/Library/Application Support/Serenity"
    public static let ytDlp = root + "/yt-dlp/yt-dlp_macos"
}

public struct GuardLock: Codable, Sendable {
    public var id = UUID()
    public var remaining: Double
    public var exitWait: Double
    public var exitRemaining: Double?
    public var name: String
    public var mode: ListMode
    public var rules: String
    public var channels: [String: ChannelData]

    public init(remaining: Double, exitWait: Double, name: String, mode: ListMode, rules: String, channels: [String: ChannelData]) {
        self.remaining = remaining
        self.exitWait = exitWait
        self.name = name
        self.mode = mode
        self.rules = rules
        self.channels = channels
    }
}

public struct GuardStatus: Codable, Sendable {
    public var lockFile: String
    public var id: UUID?
    public var remaining = 0.0
    public var exitRemaining: Double?
    public var releasedFor = 0.0

    public init(lockFile: String) {
        self.lockFile = lockFile
    }
}

@objc public protocol GuardXPC {
    func report(healthy: Bool, lock: Data?, reply: @escaping @Sendable (Data) -> Void)
}
