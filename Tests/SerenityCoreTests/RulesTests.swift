import Foundation
import Testing
@testable import SerenityCore

@Test func blockListMatchesDomainsSubdomainsAndPaths() {
    let rules = RuleSet(text: """
    # social
    facebook.com
    https://www.reddit.com/r/videos
    golfwang.tumblr.com
    +developers.facebook.com
    """, mode: .block)

    #expect(rules.ruleCount == 4)
    #expect(rules.blocks("https://www.facebook.com/feed"))
    #expect(rules.blocks("https://m.facebook.com"))
    #expect(!rules.blocks("https://developers.facebook.com/docs"))
    #expect(rules.blocks("https://old.reddit.com/r/Videos/top"))
    #expect(!rules.blocks("https://reddit.com/r/swift"))
    #expect(rules.blocks("http://golfwang.tumblr.com"))
    #expect(!rules.blocks("https://other.tumblr.com"))
    #expect(!rules.blocks("https://notfacebook.com"))
    #expect(!rules.blocks("chrome://newtab/"))
    #expect(!rules.blocks("file:///tmp/blocked.html"))
}

@Test func allowListBlocksEverythingElse() {
    let rules = RuleSet(text: "github.com\n+docs.swift.org", mode: .allow)
    #expect(!rules.blocks("https://github.com/apple/swift"))
    #expect(!rules.blocks("https://docs.swift.org/"))
    #expect(rules.blocks("https://news.ycombinator.com"))
    #expect(!rules.blocks("about:blank"))
}

@Test func wildcardsAndRegexes() {
    let rules = RuleSet(text: """
    *.tumblr.com
    example.com/*/private
    /https://www\\.google\\.com/search\\?.*golf.*/
    """, mode: .block)
    #expect(rules.blocks("https://a.tumblr.com"))
    #expect(rules.blocks("https://example.com/users/private/1"))
    #expect(!rules.blocks("https://example.com/users/public"))
    #expect(rules.blocks("https://www.google.com/search?q=GOLF+clubs"))
    #expect(!rules.blocks("https://www.google.com/search?q=swift"))
    #expect(RuleSet(text: "*", mode: .block).blocks("https://anything.dev"))
}

@Test func youTubeVideosPlaylistsAndChannels() {
    let channel = ChannelData(id: "UC123", videos: ["abcdefghijk"], playlists: ["PLxyz"])
    let rules = RuleSet(text: """
    youtube.com
    +https://www.youtube.com/watch?v=P9BfkuDvGSc
    +youtube.com/@Veritasium
    """, mode: .block, channels: ["@veritasium": channel])

    #expect(rules.allowedChannels == ["@Veritasium"])
    #expect(rules.blocks("https://www.youtube.com/"))
    #expect(rules.blocks("https://www.youtube.com/watch?v=zzzzzzzzzzz"))
    #expect(!rules.blocks("https://www.youtube.com/watch?t=3&v=P9BfkuDvGSc"))
    #expect(!rules.blocks("https://youtu.be/P9BfkuDvGSc"))
    #expect(rules.blocks("https://www.youtube.com/watch?v=p9bfkudvgsc"))
    #expect(!rules.blocks("https://www.youtube.com/watch?v=abcdefghijk"))
    #expect(!rules.blocks("https://www.youtube.com/shorts/abcdefghijk"))
    #expect(!rules.blocks("https://www.youtube.com/playlist?list=PLxyz"))
    #expect(!rules.blocks("https://www.youtube.com/channel/UC123/videos"))
    var byID = channel
    byID.handle = "@Veritasium"
    let idRules = RuleSet(text: "youtube.com\n+youtube.com/channel/UC123", mode: .block, channels: ["channel/uc123": byID])
    #expect(!idRules.blocks("https://www.youtube.com/@veritasium/videos"))
    #expect(idRules.blocks("https://www.youtube.com/@someoneelse"))
    #expect(!rules.blocks("https://www.youtube.com/watch?v=zzzzzzzzzzz&list=PLxyz"))
    #expect(!rules.blocks("https://www.youtube.com/@veritasium/videos"))
    #expect(Target("https://music.youtube.com/watch?v=abcdefghijk")?.youtube?.video == "abcdefghijk")
    #expect(Target("https://www.youtube.com/channel/UCabc/videos")?.youtube?.channel == "channel/UCabc")
}

@Test func hugeListsStayFast() {
    var lines = (0..<100_000).map { "+https://www.youtube.com/watch?v=vid\($0)" }
    lines += (0..<100_000).map { "site\($0).example.com" }
    let text = lines.joined(separator: "\n")
    let clock = ContinuousClock()

    var rules = RuleSet(text: "", mode: .block)
    let compile = clock.measure { rules = RuleSet(text: text, mode: .block) }
    let match = clock.measure {
        for index in 0..<1_000 {
            _ = rules.blocks("https://www.site\(index).example.com/page")
        }
    }
    #expect(rules.ruleCount == 200_000)
    #expect(rules.blocks("https://site99999.example.com"))
    #expect(compile < .seconds(5))
    #expect(match < .milliseconds(500))
}

@Test func schedules() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    func date(_ day: Int, _ hour: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
    }
    var work = Schedule(listID: UUID())
    #expect(try work.end(containing: date(7, 10), calendar: calendar) == date(7, 17))
    #expect(try work.end(containing: date(7, 17), calendar: calendar) == nil)
    #expect(try work.end(containing: date(6, 10), calendar: calendar) == nil)
    work.isEnabled = false
    #expect(try work.end(containing: date(7, 10), calendar: calendar) == nil)

    var night = Schedule(listID: UUID())
    night.days = [1]
    night.start = 22 * 60
    night.end = 6 * 60
    #expect(try night.end(containing: date(6, 23), calendar: calendar) == date(7, 6))
    #expect(try night.end(containing: date(7, 5), calendar: calendar) == date(7, 6))
    #expect(try night.end(containing: date(7, 23), calendar: calendar) == nil)
}

@Test func timesSnapToFiveMinutes() {
    #expect(Schedule.snapped(from: 540, to: 541) == 545)
    #expect(Schedule.snapped(from: 540, to: 539) == 535)
    #expect(Schedule.snapped(from: 540, to: 599) == 535)
    #expect(Schedule.snapped(from: 595, to: 596) == 600)
    #expect(Schedule.snapped(from: 540, to: 557) == 555)
    #expect(Schedule.snapped(from: 540, to: 600) == 600)
}

@Test func firstOverlappingScheduleWins() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
    var off = Schedule(listID: UUID())
    off.isEnabled = false
    let upper = Schedule(listID: UUID())
    var lower = Schedule(listID: UUID())
    lower.end = 20 * 60
    #expect([off, upper, lower].active(at: monday, calendar: calendar)?.schedule.id == upper.id)
    #expect([off, lower, upper].active(at: monday, calendar: calendar)?.end == monday.addingTimeInterval(10 * 3600))
    #expect([off].active(at: monday, calendar: calendar) == nil)
}

@Test func lockedBreaksStayWithinTheBudget() {
    var lock = GuardLock(remaining: 7200, exitWait: 600, name: "Day", mode: .block, rules: "", channels: [:], breakAllowance: 600, breakPeriod: 3600)
    lock.startBreak(seconds: 900)
    #expect(lock.breakRemaining == 600)
    lock.advance(by: 200)
    lock.endBreak()
    #expect(lock.breakRemaining == nil)
    #expect(lock.breakBudget == 400)
    lock.startBreak(seconds: 300)
    lock.advance(by: 300)
    #expect(lock.breakRemaining == nil)
    #expect(lock.breakBudget == 100)
    #expect(lock.nextBreak == 3100)
    lock.advance(by: 3200)
    #expect(lock.breakBudget == 300)
    lock.advance(by: 400)
    #expect(lock.breakBudget == 600)

    var none = GuardLock(remaining: 7200, exitWait: 600, name: "Day", mode: .block, rules: "", channels: [:])
    none.startBreak(seconds: 300)
    #expect(none.breakRemaining == nil)
}

@Test func guardClosesBrowsersTheBlockerCannotRead() {
    let processes = Browser.supported.map(\.process)
    #expect(Set(processes).count == processes.count)
    let unsupported = BrowserWatch.unsupported
    #expect(unsupported.isDisjoint(with: processes))

    let start = SuspendingClock.now
    var watch = BrowserWatch(at: start)
    #expect(watch.toClose(at: start + .seconds(1)) == unsupported)

    watch.report(unreadable: ["Arc"], at: start)
    watch.report(unreadable: ["Arc"], at: start + .seconds(20))
    #expect(watch.toClose(at: start + .seconds(20)) == unsupported)
    watch.report(unreadable: ["Arc"], at: start + .seconds(21))
    #expect(watch.toClose(at: start + .seconds(21)) == unsupported.union(["Arc"]))

    watch.report(unreadable: [], at: start + .seconds(22))
    watch.report(unreadable: ["Arc"], at: start + .seconds(23))
    #expect(watch.toClose(at: start + .seconds(40)) == unsupported)

    #expect(!watch.isSilent(at: start + .seconds(43)))
    #expect(watch.isSilent(at: start + .seconds(44)))
    #expect(watch.toClose(at: start + .seconds(44)) == unsupported.union(processes))

    var asked = BrowserWatch(at: start)
    asked.report(unreadable: ["Arc", "loginwindow"], at: start)
    asked.report(unreadable: ["Arc", "loginwindow"], at: start + .seconds(60))
    #expect(asked.toClose(at: start + .seconds(60)) == unsupported.union(["Arc"]))
    asked.restart(at: start + .seconds(60))
    #expect(asked.toClose(at: start + .seconds(80)) == unsupported)
    asked.report(unreadable: ["Arc"], at: start + .seconds(81))
    #expect(asked.toClose(at: start + .seconds(81)) == unsupported.union(["Arc"]))
}

@Test func browserThatKeepsABlockedPageInFrontIsStuck() {
    var stuck = StuckBrowsers()
    stuck.update(sent: ["chrome": ["https://a.example/"]])
    #expect(stuck.ids.isEmpty)
    stuck.update(sent: ["chrome": ["https://a.example/"], "arc": ["https://b.example/"]])
    #expect(stuck.ids == ["chrome"])
    stuck.update(sent: ["chrome": ["https://c.example/"], "arc": ["https://b.example/"]])
    #expect(stuck.ids == ["arc"])
    stuck.update(sent: [:])
    #expect(stuck.ids.isEmpty)
}

@Test func onlyANewerWellFormedReleaseIsAnUpdate() throws {
    func release(_ tag: String, digest: String = "sha256:" + String(repeating: "a", count: 64), url: String = "https://example.com/Serenity.pkg") throws -> Release? {
        let json = #"{"tag_name":"\#(tag)","assets":[{"name":"Serenity.pkg","digest":"\#(digest)","browser_download_url":"\#(url)"}]}"#
        return try Release(response: Data(json.utf8), newerThan: "0.3.9")
    }
    #expect(try release("v0.3.10")?.version == "0.3.10")
    #expect(try release("v0.3.10")?.sha256 == String(repeating: "a", count: 64))
    #expect(try release("v0.3.9") == nil)
    #expect(try release("v0.3.8") == nil)
    #expect(try release("v1.0; rm -rf x") == nil)
    #expect(try release("v1.0", digest: "sha256:abc; true") == nil)
    #expect(try release("v1.0", url: "http://example.com/Serenity.pkg") == nil)
}
