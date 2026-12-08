import Foundation

public enum GuardInfo {
    public static let service = "com.robertbenjamin.Serenity.guard"
    public static let root = "/Library/Application Support/Serenity"
    public static let ytDlp = root + "/yt-dlp/yt-dlp_macos"
}

public struct GuardBreak: Codable, Sendable {
    public var ago: Double
    public var length: Double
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
    public var breakAllowance: Double?
    public var breakPeriod: Double?
    public var breaks: [GuardBreak]?
    public var breakRemaining: Double?

    public init(
        remaining: Double, exitWait: Double, name: String, mode: ListMode, rules: String, channels: [String: ChannelData],
        breakAllowance: Double = 0, breakPeriod: Double = 0
    ) {
        self.remaining = remaining
        self.exitWait = exitWait
        self.name = name
        self.mode = mode
        self.rules = rules
        self.channels = channels
        self.breakAllowance = breakAllowance
        self.breakPeriod = breakPeriod
    }

    /// Break time still free in the current period.
    public var breakBudget: Double {
        max(0, (breakAllowance ?? 0) - (breaks ?? []).reduce(0) { $0 + $1.length })
    }

    /// Seconds until the oldest break leaves the period and its time returns to the budget.
    public var nextBreak: Double? {
        breaks?.first.map { (breakPeriod ?? 0) - $0.ago }
    }

    public mutating func startBreak(seconds: Double) {
        guard breakRemaining == nil else { return }
        let length = min(seconds, breakBudget, remaining)
        guard length > 0 else { return }
        breaks = (breaks ?? []) + [GuardBreak(ago: 0, length: length)]
        breakRemaining = length
    }

    public mutating func endBreak() {
        guard let left = breakRemaining, let last = breaks?.indices.last else { return }
        breaks?[last].length -= max(0, left)
        breakRemaining = nil
    }

    public mutating func advance(by elapsed: Double) {
        remaining -= elapsed
        if let left = breakRemaining { breakRemaining = left > elapsed ? left - elapsed : nil }
        breaks = breaks?.map { GuardBreak(ago: $0.ago + elapsed, length: $0.length) }.filter { $0.ago < (breakPeriod ?? 0) }
    }
}

public struct GuardStatus: Codable, Sendable {
    public var lockFile: String
    public var id: UUID?
    public var remaining = 0.0
    public var exitRemaining: Double?
    public var releasedFor = 0.0
    public var breakRemaining: Double?
    public var breakBudget = 0.0
    public var nextBreak: Double?

    public init(lockFile: String) {
        self.lockFile = lockFile
    }
}

@objc public protocol GuardXPC {
    /// - Parameter unreadable: process names of running browsers whose tabs the blocker cannot read or move right now.
    func report(unreadable: [String], lock: Data?, reply: @escaping @Sendable (Data) -> Void)
    func takeBreak(seconds: Double, reply: @escaping @Sendable (Data) -> Void)
    func endBreak(reply: @escaping @Sendable (Data) -> Void)
}
