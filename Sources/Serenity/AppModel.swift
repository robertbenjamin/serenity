import Foundation
import Observation
import SerenityCore

struct Session {
    var list: BlockList
    var end: Date
}

@Observable
final class AppModel {
    var config: Config {
        didSet {
            if !isLoading { write(Store.config) { try Store.save(config, to: Store.config) } }
        }
    }
    private(set) var focusEnd = UserDefaults.standard.object(forKey: "focusEnd") as? Date {
        didSet { UserDefaults.standard.set(focusEnd, forKey: "focusEnd") }
    }
    private(set) var texts: [UUID: String] = [:]
    private(set) var rules: [UUID: RuleSet] = [:]
    private(set) var channels: [String: ChannelData]
    private(set) var now = Date.now
    private(set) var breakEnd: Date?
    private(set) var status = ""
    private(set) var deniedBrowsers: [String] = []
    private(set) var guardStatus: GuardStatus?
    private(set) var lock: GuardLock?
    var customIsBreak = false

    private var breaks: [(start: Date, length: TimeInterval)] = []
    private var skippedUntil: Date?
    private var wasBlocking = false
    private var pendingVideos: Set<String> = []
    private var checkedVideos: Set<String> = []
    private var failedChannels: [String: Date] = [:]
    private var edits: [UUID: Task<Void, Never>] = [:]
    private var isRefreshing = false
    private var lockRules: RuleSet?
    private var lockEnd = Date.distantPast
    private var isLoading = false
    private var stamps: [URL: Date] = [:]
    private let guardClient = GuardClient()

    init() {
        config = Store.loadConfig()
        channels = Store.loadChannels()
        stamps[Store.config] = stamp(Store.config)
        for list in config.lists { loadText(list.id) }
        report { try Store.write(Data(Store.blockPageHTML.utf8), to: Store.blockPage) }
        Task {
            await compileAll()
            Task {
                while true {
                    await maintain()
                    try? await Task.sleep(for: .seconds(3600))
                }
            }
            while true {
                tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: Session

    var session: Session? {
        if let lock {
            return Session(list: BlockList(id: lock.id, name: lock.name, mode: lock.mode), end: lockEnd)
        }
        if let end = focusEnd, end > now, let list = list(config.defaultListID) {
            return Session(list: list, end: end)
        }
        if let skippedUntil, skippedUntil > now { return nil }
        for schedule in config.schedules {
            if let end = schedule.end(containing: now), let list = list(schedule.listID) {
                return Session(list: list, end: end)
            }
        }
        return nil
    }

    var isLocked: Bool { lock != nil || config.lockedMode && session != nil }

    var breakAllowance: TimeInterval {
        let periodStart = now.addingTimeInterval(-TimeInterval(config.breakPeriodHours) * 3600)
        let used = breaks.filter { $0.start > periodStart }.reduce(0) { $0 + $1.length }
        return max(0, TimeInterval(config.breakAllowanceMinutes) * 60 - used)
    }

    func remaining(until date: Date) -> String {
        let seconds = max(0, date.timeIntervalSince(now).rounded(.up))
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    func list(_ id: UUID) -> BlockList? {
        config.lists.first { $0.id == id }
    }

    func focus(minutes: Int) {
        config.focusMinutes = minutes
        focusEnd = Date.now.addingTimeInterval(TimeInterval(minutes) * 60)
        skippedUntil = nil
        now = .now
    }

    func unfocus() {
        guard !isLocked, let session else { return }
        if focusEnd != nil {
            focusEnd = nil
        } else {
            skippedUntil = session.end
        }
        endBreak()
    }

    func takeBreak(minutes: Int) {
        guard let session, config.breaksEnabled, lock == nil else { return }
        let length = min(TimeInterval(minutes) * 60, breakAllowance, session.end.timeIntervalSinceNow)
        guard length > 0 else { return }
        breaks.append((.now, length))
        breakEnd = Date.now.addingTimeInterval(length)
    }

    func endBreak() {
        guard breakEnd != nil, let last = breaks.indices.last else { return }
        breaks[last].length = min(breaks[last].length, Date.now.timeIntervalSince(breaks[last].start))
        breakEnd = nil
    }

    private func tick() {
        now = .now
        sync()
        if let end = focusEnd, end <= now { focusEnd = nil }
        if let end = breakEnd, end <= now { breakEnd = nil }
        let active = lock != nil ? lockRules : breakEnd == nil ? session.flatMap { rules[$0.list.id] } : nil
        if active != nil || wasBlocking {
            enforce(active)
        } else {
            Browsers.prepare()
        }
        wasBlocking = active != nil
        if deniedBrowsers != Browsers.denied { deniedBrowsers = Browsers.denied }
        reportToGuard()
    }

    private func enforce(_ active: RuleSet?) {
        for (browser, urls) in Browsers.tabs() {
            for url in Set(urls) {
                if let original = Store.blockedURL(fromBlockPage: url) {
                    // Video tabs keep the block page and its Reopen link, so they do not all start playing at once.
                    if active?.blocks(original) != true, Target(original)?.youtube?.video == nil {
                        Browsers.redirect(url, in: browser, to: original)
                    }
                } else if let active, active.blocks(url), !isCheckingChannel(of: url, rules: active) {
                    Browsers.redirect(url, in: browser, to: Store.blockPageURL(for: url))
                }
            }
        }
    }

    // MARK: Guard

    private func reportToGuard() {
        var request: GuardLock?
        if config.lockedMode, lock == nil, breakEnd == nil, let guardStatus, guardStatus.releasedFor <= 0, let session {
            let used = Set(rules[session.list.id]?.channels.map { $0.lowercased() } ?? [])
            request = GuardLock(
                remaining: session.end.timeIntervalSince(now),
                exitWait: TimeInterval(config.exitWaitMinutes ?? 30) * 60,
                name: session.list.name,
                mode: session.list.mode,
                rules: texts[session.list.id] ?? "",
                channels: channels.filter { used.contains($0.key) }
            )
        }
        guardClient.report(healthy: Browsers.isHealthy, lock: request) { [weak self] in self?.apply($0) }
    }

    private func apply(_ status: GuardStatus?) {
        guardStatus = status
        if let status, status.releasedFor > 0 {
            skippedUntil = Date.now.addingTimeInterval(status.releasedFor)
            if focusEnd != nil { focusEnd = nil }
        }
        let end = Date.now.addingTimeInterval(status?.remaining ?? 0)
        if abs(end.timeIntervalSince(lockEnd)) > 2 { lockEnd = end }
        guard status?.id != lock?.id else { return }
        lock = status.flatMap { status in
            FileManager.default.contents(atPath: status.lockFile)
                .flatMap { try? JSONDecoder().decode(GuardLock.self, from: $0) }
                .flatMap { $0.id == status.id ? $0 : nil }
        }
        breakEnd = nil
        lockRules = nil
        Task { await compileLock() }
    }

    private func compileLock() async {
        guard let lock else { return }
        lockRules = await Task.detached { RuleSet(text: lock.rules, mode: lock.mode, channels: lock.channels) }.value
    }

    // MARK: Sync

    func useFolder(_ folder: URL) {
        UserDefaults.standard.set(folder.path, forKey: Store.folderKey)
        if Store.readConfig() == nil {
            write(Store.config) { try Store.save(config, to: Store.config) }
            for (id, text) in texts { report { try Store.write(Data(text.utf8), to: Store.list(id)) } }
        }
        stamps = [:]
        sync()
    }

    private func sync() {
        guard !isLocked else { return }
        var changed = false
        if stamp(Store.config) != stamps[Store.config] {
            stamps[Store.config] = stamp(Store.config)
            if let fresh = Store.readConfig() {
                isLoading = true
                config = fresh
                isLoading = false
                changed = true
            }
        }
        for list in config.lists where stamp(Store.list(list.id)) != stamps[Store.list(list.id)] {
            loadText(list.id)
            changed = true
        }
        if changed {
            Task {
                await compileAll()
                await refreshChannels()
            }
        }
    }

    private func loadText(_ id: UUID) {
        stamps[Store.list(id)] = stamp(Store.list(id))
        texts[id] = (try? String(contentsOf: Store.list(id), encoding: .utf8)) ?? texts[id] ?? ""
    }

    private func stamp(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func write(_ url: URL, _ work: () throws -> Void) {
        report(work)
        stamps[url] = stamp(url)
    }

    // MARK: Lists

    func setText(_ text: String, for id: UUID) {
        guard texts[id] != text else { return }
        texts[id] = text
        edits[id]?.cancel()
        edits[id] = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let list = list(id) else { return }
            write(Store.list(id)) { try Store.write(Data(text.utf8), to: Store.list(id)) }
            await compile(list)
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await refreshChannels()
        }
    }

    func append(_ lines: String, to id: UUID) {
        let current = texts[id] ?? ""
        setText(current + (current.isEmpty || current.hasSuffix("\n") ? "" : "\n") + lines, for: id)
    }

    func addList(named name: String = "New List", mode: ListMode = .block, text: String = "") -> UUID {
        let list = BlockList(name: name, mode: mode)
        config.lists.append(list)
        setText(text, for: list.id)
        return list.id
    }

    func removeList(_ id: UUID) {
        guard config.lists.count > 1, let fallback = config.lists.first(where: { $0.id != id }) else { return }
        config.lists.removeAll { $0.id == id }
        if config.defaultListID == id { config.defaultListID = fallback.id }
        for index in config.schedules.indices where config.schedules[index].listID == id {
            config.schedules[index].listID = fallback.id
        }
        edits[id]?.cancel()
        texts[id] = nil
        rules[id] = nil
        try? FileManager.default.trashItem(at: Store.list(id), resultingItemURL: nil)
    }

    func compileAll() async {
        for list in config.lists { await compile(list) }
    }

    func summary(of id: UUID) -> String {
        guard let rules = rules[id] else { return "" }
        var parts = ["\(rules.ruleCount.formatted()) rules"]
        let videos = rules.channels.reduce(0) { $0 + (channels[$1.lowercased()]?.videos.count ?? 0) }
        if !rules.channels.isEmpty {
            parts.append("\(rules.channels.count) channels with \(videos.formatted()) videos")
        }
        if !status.isEmpty { parts.append(status) }
        return parts.joined(separator: " · ")
    }

    static let focusConfig = URL.applicationSupportDirectory.appending(path: "Focus/default.cfg")

    func importFromFocus() -> UUID? {
        guard let data = try? Data(contentsOf: Self.focusConfig),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = (root["profiles"] as? [[String: Any]])?.first
        else {
            status = "Could not read the Focus settings"
            return nil
        }
        let allows = profile["enableWhitelistWebsites"] as? String == "True"
        let sites = profile[allows ? "whitelistedWebsites" : "blockedWebsites"] as? [String] ?? []
        return addList(named: "Focus Import", mode: allows ? .allow : .block, text: sites.joined(separator: "\n"))
    }

    private func compile(_ list: BlockList) async {
        let text = texts[list.id] ?? ""
        let channels = channels
        rules[list.id] = await Task.detached { RuleSet(text: text, mode: list.mode, channels: channels) }.value
    }

    // MARK: YouTube

    private func isCheckingChannel(of url: String, rules: RuleSet) -> Bool {
        guard !rules.allowedChannels.isEmpty, let video = Target(url)?.youtube?.video else { return false }
        if pendingVideos.contains(video) { return true }
        guard checkedVideos.insert(video).inserted else { return false }
        pendingVideos.insert(video)
        // shortcut: an unknown video stays visible for the few seconds this lookup takes; block first and restore the tab if that leak matters.
        Task {
            let known = lock?.channels ?? channels
            if let id = try? await YtDlp.channelID(ofVideo: video),
               let key = rules.allowedChannels.map({ $0.lowercased() }).first(where: { known[$0]?.id == id }) {
                if lock != nil {
                    lock?.channels[key]?.videos.insert(video)
                    await compileLock()
                } else {
                    channels[key]?.videos.insert(video)
                    report { try Store.save(channels, to: Store.channels) }
                    await compileAll()
                }
            }
            pendingVideos.remove(video)
        }
        return true
    }

    private func refreshChannels() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        status = ""
        let keys = Set(rules.values.flatMap(\.channels).map { $0.lowercased() })
        let original = Dictionary(rules.values.flatMap(\.channels).map { ($0.lowercased(), $0) }) { first, _ in first }
        var changed = channels.keys.contains { !keys.contains($0) }
        channels = channels.filter { keys.contains($0.key) }

        for key in keys {
            if let data = channels[key], data.fetched > Date.now.addingTimeInterval(-86400) { continue }
            if let failed = failedChannels[key], failed > Date.now.addingTimeInterval(-3600) { continue }
            status = "Fetching \(original[key] ?? key)…"
            do {
                var data = try await YtDlp.channel(original[key] ?? key)
                data.videos.formUnion(channels[key]?.videos ?? [])
                channels[key] = data
                changed = true
                status = ""
            } catch {
                failedChannels[key] = .now
                status = "Could not fetch \(original[key] ?? key)"
            }
        }
        if changed {
            report { try Store.save(channels, to: Store.channels) }
            await compileAll()
        }
    }

    private func maintain() async {
        await refreshChannels()
        let checked = UserDefaults.standard.object(forKey: "ytDlpChecked") as? Date ?? .distantPast
        guard config.updatesYtDlp, checked < Date.now.addingTimeInterval(-7 * 86400) else { return }
        if (try? await YtDlp.update()) != nil { UserDefaults.standard.set(Date.now, forKey: "ytDlpChecked") }
    }

    private func report(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            status = error.localizedDescription
        }
    }
}
