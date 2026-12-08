import Foundation
import SerenityCore

// Runs as a root LaunchDaemon. It keeps a locked session where nothing running as the user can
// change it, and quits browsers whenever the blocker stops reporting that it is healthy.
// Started by a normal user it is a dry run for development: paths come from the environment and nothing is quit.

let isRoot = getuid() == 0
let environment = ProcessInfo.processInfo.environment
guard isRoot || environment["SERENITY_GUARD_ROOT"] != nil else {
    print("serenity-guard must run as root.")
    exit(64)
}
let root = isRoot ? GuardInfo.root : environment["SERENITY_GUARD_ROOT"] ?? ""
let lockFile = root + "/lock.json"
let unlockFile = root + "/unlock"

if CommandLine.arguments.dropFirst().first == "unlock" {
    if CommandLine.arguments.contains("--cancel") {
        try? FileManager.default.removeItem(atPath: unlockFile)
        print("Unlock cancelled.")
    } else if FileManager.default.createFile(atPath: unlockFile, contents: nil) {
        print("Unlock requested. The session ends after the exit wait. Cancel with: serenity-guard unlock --cancel")
    } else {
        print("Could not request the unlock. Run this with sudo.")
        exit(77)
    }
    exit(0)
}

let supportedBrowsers: Set = ["Safari", "Google Chrome"]
let unsupportedBrowsers: Set = [
    "firefox", "Arc", "Brave Browser", "Microsoft Edge", "Opera", "Vivaldi", "Orion", "Chromium", "DuckDuckGo",
    "zen", "Tor Browser", "Google Chrome Canary", "Safari Technology Preview", "Dia", "Comet", "ChatGPT Atlas",
]

@MainActor
final class Guard {
    private var lock: GuardLock?
    private var releasedFor = 0.0
    private let clock = ContinuousClock()
    private lazy var lastTick = clock.now
    private lazy var lastHealthy = clock.now
    private lazy var lastSave = clock.now
    private lazy var lastRevive = clock.now

    init() {
        if let data = FileManager.default.contents(atPath: lockFile) {
            lock = try? JSONDecoder().decode(GuardLock.self, from: data)
        }
    }

    func report(healthy: Bool, request: GuardLock?) -> GuardStatus {
        if healthy { lastHealthy = clock.now }
        if lock == nil, releasedFor <= 0, var request, request.remaining > 0 {
            request.remaining = min(request.remaining, 24 * 3600)
            request.exitWait = max(request.exitWait, 60)
            request.exitRemaining = nil
            request.breaks = nil
            request.breakRemaining = nil
            lock = request
            lastHealthy = clock.now
            try? FileManager.default.removeItem(atPath: unlockFile)
            save()
            print("Locked \(request.name) for \(Int(request.remaining)) s")
        }
        return status
    }

    // The guard counts break time itself: the app forgets its own count when it is restarted.
    func takeBreak(seconds: Double) -> GuardStatus {
        lock?.startBreak(seconds: seconds)
        save()
        return status
    }

    func endBreak() -> GuardStatus {
        lock?.endBreak()
        lastHealthy = clock.now
        save()
        return status
    }

    private var status: GuardStatus {
        var status = GuardStatus(lockFile: lockFile)
        status.id = lock?.id
        status.remaining = lock?.remaining ?? 0
        status.exitRemaining = lock?.exitRemaining
        status.releasedFor = releasedFor
        status.breakRemaining = lock?.breakRemaining
        status.breakBudget = lock?.breakBudget ?? 0
        status.nextBreak = lock?.nextBreak
        return status
    }

    func tick() {
        let now = clock.now
        let elapsed = Double((now - lastTick).components.seconds) + Double((now - lastTick).components.attoseconds) / 1e18
        lastTick = now
        releasedFor = max(0, releasedFor - elapsed)
        guard var current = lock else {
            try? FileManager.default.removeItem(atPath: unlockFile)
            return
        }
        current.advance(by: elapsed)
        let wasExiting = current.exitRemaining != nil
        if FileManager.default.fileExists(atPath: unlockFile) {
            current.exitRemaining = (current.exitRemaining ?? current.exitWait) - elapsed
        } else {
            current.exitRemaining = nil
        }
        let exited = (current.exitRemaining ?? 1) <= 0
        if current.remaining <= 0 || exited {
            if exited { releasedFor = current.remaining }
            print(exited ? "Unlocked by request" : "Lock ended")
            lock = nil
            try? FileManager.default.removeItem(atPath: lockFile)
            try? FileManager.default.removeItem(atPath: unlockFile)
            return
        }
        lock = current
        if now - lastSave > .seconds(10) || wasExiting != (current.exitRemaining != nil) { save() }
        if current.breakRemaining == nil { enforce() }
    }

    private func save() {
        lastSave = clock.now
        guard lock != nil, let data = try? JSONEncoder().encode(lock) else { return }
        do {
            try data.write(to: URL(filePath: lockFile), options: .atomic)
        } catch {
            print("Could not save the lock: \(error.localizedDescription)")
        }
    }

    private func enforce() {
        var doomed = unsupportedBrowsers
        if clock.now - lastHealthy > .seconds(20) {
            doomed.formUnion(supportedBrowsers)
            revive()
        }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buffer = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(count, 0))) where proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // Chrome runs from a "code_sign_clone" copy, so the path is not always inside its .app folder.
            guard path.contains("/Contents/MacOS/"), doomed.contains(URL(filePath: path).lastPathComponent) else { continue }
            print("\(isRoot ? "Quitting" : "Would quit") \(path)")
            if isRoot { kill(pid, SIGTERM) }
        }
    }

    private func revive() {
        guard isRoot, clock.now - lastRevive > .seconds(15) else { return }
        lastRevive = clock.now
        var console = stat()
        guard stat("/dev/console", &console) == 0, console.st_uid != 0 else { return }
        let agent = "com.robertbenjamin.Serenity"
        for arguments in [
            ["enable", "gui/\(console.st_uid)/\(agent)"],
            ["bootstrap", "gui/\(console.st_uid)", "/Library/LaunchAgents/\(agent).plist"],
            ["kickstart", "gui/\(console.st_uid)/\(agent)"],
        ] {
            let launchctl = Process()
            launchctl.executableURL = URL(filePath: "/bin/launchctl")
            launchctl.arguments = arguments
            launchctl.standardError = FileHandle.nullDevice
            try? launchctl.run()
            launchctl.waitUntilExit()
        }
    }
}

final class Service: NSObject, NSXPCListenerDelegate, GuardXPC, Sendable {
    let guardian: Guard

    init(guardian: Guard) {
        self.guardian = guardian
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: GuardXPC.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func report(healthy: Bool, lock: Data?, reply: @escaping @Sendable (Data) -> Void) {
        Task { @MainActor in
            let request = lock.flatMap { try? JSONDecoder().decode(GuardLock.self, from: $0) }
            reply((try? JSONEncoder().encode(guardian.report(healthy: healthy, request: request))) ?? Data())
        }
    }

    func takeBreak(seconds: Double, reply: @escaping @Sendable (Data) -> Void) {
        Task { @MainActor in reply((try? JSONEncoder().encode(guardian.takeBreak(seconds: seconds))) ?? Data()) }
    }

    func endBreak(reply: @escaping @Sendable (Data) -> Void) {
        Task { @MainActor in reply((try? JSONEncoder().encode(guardian.endBreak())) ?? Data()) }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
guard let hash = try? String(contentsOfFile: root + "/app.cdhash", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
      hash.count == 40, hash.allSatisfy(\.isHexDigit)
else {
    print("Missing \(root)/app.cdhash")
    exit(78)
}
let guardian = Guard()
let service = Service(guardian: guardian)
let listener = NSXPCListener(machServiceName: isRoot ? GuardInfo.service : GuardInfo.service + ".dev")
// Only the exact app build that was installed may talk to the guard.
listener.setConnectionCodeSigningRequirement("cdhash H\"\(hash)\"")
listener.delegate = service
listener.resume()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    Task { @MainActor in guardian.tick() }
}
print("Guard started")
RunLoop.main.run()
