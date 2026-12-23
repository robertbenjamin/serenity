import AppKit
import Observation
import SerenityCore

struct Draft: Equatable {
    var name: String
    var text: String
    var mode: ListMode
}

struct Session {
    var list: BlockList
    var end: Date
    var scheduleID: UUID?
}

enum UpdateState {
    case idle, checking, installing, checkFailed, installFailed

    var isBusy: Bool { self == .checking || self == .installing }
}

@Observable
final class AppModel {
    var config: Config {
        didSet {
            guard !isLoading else { return }
            let moved = config.lists.compactMap { list -> (old: URL, new: URL, id: UUID)? in
                guard let before = oldValue.lists.first(where: { $0.id == list.id }) else { return nil }
                let old = Store.list(before, among: oldValue.lists), new = Store.list(list, among: config.lists)
                return old == new ? nil : (old, new, list.id)
            }
            for move in moved { try? FileManager.default.removeItem(at: move.old) }
            for move in moved {
                write(move.new) { try Store.write(Data((texts[move.id] ?? "").utf8), to: move.new) }
            }
            write(Store.config) { try Store.save(config, to: Store.config) }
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
    private(set) var drafts: [UUID: Draft] = [:]
    private(set) var update: Release?
    private(set) var updateState = UpdateState.idle

    private var breaks: [(start: Date, length: TimeInterval)] = []
    private var skippedUntil: Date?
    private var wasBlocking = false
    private var pendingVideos: Set<String> = []
    private var checkedVideos: Set<String> = []
    private var failedChannels: [String: Date] = [:]
    private var edits: [UUID: Task<Void, Never>] = [:]
    private var isRefreshing = false
    private var updateChecked = Date.distantPast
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
            let list = BlockList(id: lock.id, name: lock.name, mode: lock.mode)
            return Session(list: list, end: lockEnd, scheduleID: focusEnd == nil ? activeSchedule?.schedule.id : nil)
        }
        if let end = focusEnd, end > now, let list = list(config.defaultListID) {
            return Session(list: list, end: end)
        }
        if let skippedUntil, skippedUntil > now { return nil }
        guard let (schedule, end) = activeSchedule, let list = list(schedule.listID) else { return nil }
        return Session(list: list, end: end, scheduleID: schedule.id)
    }

    private var activeSchedule: (schedule: Schedule, end: Date)? {
        config.schedules.lazy.filter { self.list($0.listID) != nil }.active(at: now)
    }

    var isLocked: Bool { lock != nil || config.lockedMode && session != nil }

    var canTakeBreaks: Bool { lock.map { ($0.breakAllowance ?? 0) > 0 } ?? config.breaksEnabled }

    var breakAllowance: TimeInterval {
        if lock != nil { return guardStatus?.breakBudget ?? 0 }
        let periodStart = now.addingTimeInterval(-TimeInterval(config.breakPeriodHours) * 3600)
        let used = breaks.filter { $0.start > periodStart }.reduce(0) { $0 + $1.length }
        return max(0, TimeInterval(config.breakAllowanceMinutes) * 60 - used)
    }

    /// When the oldest break leaves the period and its time returns to the budget.
    var nextBreak: Date? {
        if lock != nil { return guardStatus?.nextBreak.map { now.addingTimeInterval($0) } }
        let period = TimeInterval(config.breakPeriodHours) * 3600
        return breaks.first { $0.start.addingTimeInterval(period) > now }?.start.addingTimeInterval(period)
    }

    func uninstall() {
        guard !isLocked, let script = Bundle.main.path(forResource: "uninstall", ofType: "sh") else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", """
        do shell script "/bin/sh " & quoted form of "\(script)" \
        with prompt "Serenity wants to uninstall itself and its guard." with administrator privileges
        """]
        process.terminationHandler = { process in
            if process.terminationStatus == 0 { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
        report { try process.run() }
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
        guard lock == nil else {
            guardClient.takeBreak(seconds: TimeInterval(minutes) * 60) { [weak self] in self?.apply($0) }
            return
        }
        guard let session, config.breaksEnabled else { return }
        let length = min(TimeInterval(minutes) * 60, breakAllowance, session.end.timeIntervalSinceNow)
        guard length > 0 else { return }
        breaks.append((.now, length))
        breakEnd = Date.now.addingTimeInterval(length)
    }

    func endBreak() {
        guard lock == nil else {
            guardClient.endBreak { [weak self] in self?.apply($0) }
            return
        }
        guard breakEnd != nil, let last = breaks.indices.last else { return }
        breaks[last].length = min(breaks[last].length, Date.now.timeIntervalSince(breaks[last].start))
        breakEnd = nil
    }

    private func tick() {
        now = .now
        sync()
        if let end = focusEnd, end <= now { focusEnd = nil }
        if let end = breakEnd, end <= now { breakEnd = nil }
        let active = breakEnd != nil ? nil : lock != nil ? lockRules : session.flatMap { rules[$0.list.id] }
        Browsers.refresh()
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
        var blocked: [String: Set<String>] = [:]
        for (browser, urls) in Browsers.tabs() {
            var moves: [String: String] = [:]
            for url in Set(urls) {
                if let original = Store.blockedURL(fromBlockPage: url) {
                    // Video tabs keep the block page and its Reopen link, so they do not all start playing at once.
                    if active?.blocks(original) != true, Target(original)?.youtube?.video == nil { moves[url] = original }
                } else if let active, active.blocks(url), !isCheckingChannel(of: url, rules: active) {
                    moves[url] = Store.blockPageURL(for: url)
                    blocked[browser, default: []].insert(url)
                }
            }
            if !moves.isEmpty { Browsers.redirect(moves, in: browser) }
        }
        Browsers.sent(blocked)
    }

    // MARK: Guard

    private func reportToGuard() {
        var request: GuardLock?
        if config.lockedMode, lock == nil, breakEnd == nil, let guardStatus, guardStatus.releasedFor <= 0, let session {
            let used = Set(rules[session.list.id]?.channels.map { $0.lowercased() } ?? [])
            request = GuardLock(
                remaining: session.end.timeIntervalSince(now),
                exitWait: TimeInterval(config.exitWaitMinutes ?? 10) * 60,
                name: session.list.name,
                mode: session.list.mode,
                rules: texts[session.list.id] ?? "",
                channels: channels.filter { used.contains($0.key) },
                breakAllowance: config.breaksEnabled ? TimeInterval(config.breakAllowanceMinutes) * 60 : 0,
                breakPeriod: TimeInterval(config.breakPeriodHours) * 3600
            )
        }
        guardClient.report(unreadable: Array(Browsers.unreadable), lock: request) { [weak self] in self?.apply($0) }
    }

    private func apply(_ status: GuardStatus?) {
        guardStatus = status
        if let status, status.releasedFor > 0 {
            skippedUntil = Date.now.addingTimeInterval(status.releasedFor)
            if focusEnd != nil { focusEnd = nil }
        }
        let end = Date.now.addingTimeInterval(status?.remaining ?? 0)
        if abs(end.timeIntervalSince(lockEnd)) > 2 { lockEnd = end }
        if status?.id != nil, status?.id == lock?.id {
            let breakEnd = status?.breakRemaining.map { Date.now.addingTimeInterval($0) }
            if (breakEnd == nil) != (self.breakEnd == nil) || abs(breakEnd?.timeIntervalSince(self.breakEnd ?? .now) ?? 0) > 2 {
                self.breakEnd = breakEnd
            }
        }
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

    func requestUnlock(cancel: Bool = false) {
        let wait = Int((lock?.exitWait ?? 0) / 60)
        let prompt = cancel
            ? "Serenity wants to cancel the unlock and keep the focus session locked."
            : "Serenity wants to unlock this focus session. It ends after a wait of \(wait) minutes."
        let script = """
        do shell script quoted form of "\(GuardInfo.root)/serenity-guard" & " unlock\(cancel ? " --cancel" : "")" \
        with prompt "\(prompt)" with administrator privileges
        """
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        report { try process.run() }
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
            for (id, text) in texts {
                if let file = file(id) { report { try Store.write(Data(text.utf8), to: file) } }
            }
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
        for list in config.lists {
            if let file = file(list.id), stamp(file) != stamps[file] {
                loadText(list.id)
                changed = true
            }
        }
        if changed {
            Task {
                await compileAll()
                await refreshChannels()
            }
        }
    }

    private func loadText(_ id: UUID) {
        guard let file = file(id) else { return }
        let modified = stamp(file)
        let text = try? String(contentsOf: file, encoding: .utf8)
        // An iCloud file that is still downloading fails to read, so only a successful read counts as loaded.
        if text != nil || modified == nil { stamps[file] = modified }
        texts[id] = text ?? texts[id] ?? ""
    }

    private func file(_ id: UUID) -> URL? {
        list(id).map { Store.list($0, among: config.lists) }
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
            guard !Task.isCancelled, let list = list(id), let file = file(id) else { return }
            write(file) { try Store.write(Data(text.utf8), to: file) }
            await compile(list)
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await refreshChannels()
        }
    }

    func draft(_ id: UUID) -> Draft {
        drafts[id] ?? saved(id)
    }

    func setDraft(_ draft: Draft?, for id: UUID) {
        drafts[id] = draft == saved(id) ? nil : draft
    }

    func append(_ lines: String, toDraftOf id: UUID) {
        var draft = draft(id)
        draft.text += (draft.text.isEmpty || draft.text.hasSuffix("\n") ? "" : "\n") + lines
        setDraft(draft, for: id)
    }

    private func saved(_ id: UUID) -> Draft {
        Draft(name: list(id)?.name ?? "", text: texts[id] ?? "", mode: list(id)?.mode ?? .block)
    }

    func isBlocking(with id: UUID) -> Bool {
        lock == nil && breakEnd == nil && session?.list.id == id
    }

    func save(_ id: UUID) {
        guard let draft = drafts.removeValue(forKey: id), let index = config.lists.firstIndex(where: { $0.id == id }) else { return }
        var list = config.lists[index]
        list.name = draft.name
        list.mode = draft.mode
        if list != config.lists[index] { config.lists[index] = list }
        setText(draft.text, for: id)
        Task { await compileAll() }
    }

    func addList(named name: String = "New List", mode: ListMode = .block, text: String = "") -> UUID {
        let list = BlockList(name: name, mode: mode)
        config.lists.append(list)
        setText(text, for: list.id)
        return list.id
    }

    func removeList(_ id: UUID) {
        guard config.lists.count > 1, let fallback = config.lists.first(where: { $0.id != id }) else { return }
        if let file = file(id) { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
        config.lists.removeAll { $0.id == id }
        if config.defaultListID == id { config.defaultListID = fallback.id }
        for index in config.schedules.indices where config.schedules[index].listID == id {
            config.schedules[index].listID = fallback.id
        }
        edits[id]?.cancel()
        drafts[id] = nil
        texts[id] = nil
        rules[id] = nil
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
        if config.downloadsUpdates ?? true, updateChecked < Date.now.addingTimeInterval(-86400) { await downloadUpdate() }
        let checked = UserDefaults.standard.object(forKey: "ytDlpChecked") as? Date ?? .distantPast
        guard config.updatesYtDlp, checked < Date.now.addingTimeInterval(-7 * 86400) else { return }
        if (try? await YtDlp.update()) != nil { UserDefaults.standard.set(Date.now, forKey: "ytDlpChecked") }
    }

    /// The installer refuses to run during a locked session. One that starts soon counts too: macOS may ask again
    /// for access to the browsers after an update, and the guard closes a browser without it.
    var canUpdate: Bool {
        !isLocked && !(config.lockedMode && config.schedules.active(at: now.addingTimeInterval(600)) != nil)
    }

    var hasCheckedForUpdate: Bool { updateChecked > .distantPast }

    func installUpdate() {
        guard update != nil, canUpdate, !updateState.isBusy else { return }
        updateState = .installing
        Task {
            do {
                // macOS may have cleared the download from the caches, and a newer version may be out.
                update = try await Updater.download()
                if let update { try await Updater.install(update) }
                updateState = .idle
            } catch {
                updateState = .installFailed
            }
        }
    }

    func checkForUpdate() {
        Task { await downloadUpdate() }
    }

    private func downloadUpdate() async {
        guard !updateState.isBusy else { return }
        updateState = .checking
        do {
            update = try await Updater.download()
            updateChecked = .now
            updateState = .idle
        } catch {
            updateState = .checkFailed
        }
    }

    private func report(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            status = error.localizedDescription
        }
    }
}
