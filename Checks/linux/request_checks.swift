// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Analysis when asked (Services/AnalysisRequests.swift): which steps wait to be asked for, what a day's request is,
// and which days the card lists. The queue itself, gated by these rules, is checked in store_main.swift.
import Foundation

enum AnalysisRequestChecks {
    static func check(_ ok: Bool, _ what: String) {
        precondition(ok, what)
        print("  ✓", what)
    }

    static func run() {
        // The gate.
        check(!AnalysisRequests.mayRun(readsVideo: true, automatic: false, asked: false), "a pass over the video waits to be asked for")
        check(AnalysisRequests.mayRun(readsVideo: true, automatic: false, asked: true), "… and runs once the person asked for that video")
        check(AnalysisRequests.mayRun(readsVideo: true, automatic: true, asked: false), "… or when analysis is automatic")
        check(AnalysisRequests.mayRun(readsVideo: false, automatic: false, asked: false), "what only rewrites stored data never waits")

        // Days, in a calendar that is not the machine's: the day is the person's, not UTC's.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func at(_ d: Int, _ h: Int, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: min))! }
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
        let videos = [
            AnalysisCandidate(id: id(1), date: at(28, 9), state: .toAnalyse),
            AnalysisCandidate(id: id(2), date: at(28, 8), state: .failed),
            AnalysisCandidate(id: id(3), date: at(28, 23, 59), state: .toAnalyse),
            AnalysisCandidate(id: id(4), date: at(28, 12), state: .analysed),
            AnalysisCandidate(id: id(5), date: at(28, 13), state: .unavailable),
            AnalysisCandidate(id: id(6), date: at(29, 0, 1), state: .toAnalyse),         // two minutes later: the next day
            AnalysisCandidate(id: id(7), date: at(27, 10), state: .failed),              // a day with only a failed video
            AnalysisCandidate(id: id(8), date: at(26, 10), state: .inProgress),
            AnalysisCandidate(id: id(9), date: at(25, 10), state: .analysed),
        ]
        let d28 = AnalysisRequests.day(containing: at(28, 15), of: videos, calendar: cal)
        check(d28.date == at(28, 0) && d28.total == 5, "a day is the person's calendar day, whenever in it one asks")
        check(d28.request == [id(2), id(1), id(3)], "the day's request: what lacks a pass and what failed before, oldest first")
        check(d28.toAnalyse == 2 && d28.failed == 1 && d28.analysed == 1 && d28.inProgress == 0, "… counted apart; what cannot run here is not counted")
        check(!d28.request.contains(id(4)) && !d28.request.contains(id(5)) && !d28.request.contains(id(6)),
              "an analysed video, one that cannot be analysed here and the next day's are not asked for")
        let listed = AnalysisRequests.days(of: videos, calendar: cal)
        check(listed.map(\.date) == [at(29, 0), at(28, 0), at(26, 0)], "the card lists the days with something to analyse or in progress, newest first")
        check(!listed.contains { $0.date == at(27, 0) }, "a day whose only unfinished video failed is not listed for ever")
        check(AnalysisRequests.day(containing: at(27, 1), of: videos, calendar: cal).request == [id(7)], "… though asking for that day tries it again")
        check(listed.first { $0.date == at(26, 0) }?.request.isEmpty == true, "a day already asked for has nothing more to ask")
        // The same instants in another time zone fall on other days: the calendar passed in decides.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        check(AnalysisRequests.day(containing: at(29, 0, 1), of: videos, calendar: utc).request.contains(id(3)),
              "the calendar decides the day (23:59 and 00:01 in Shanghai are one day in UTC)")
        check(AnalysisRequests.days(of: [], calendar: cal).isEmpty && AnalysisRequests.day(containing: at(1, 1), of: [], calendar: cal).request.isEmpty,
              "no videos: no days, nothing to ask")

        // What was asked for is kept across launches.
        let suite = "request-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        check(AnalysisRequests.loadAsked(defaults).isEmpty, "nothing asked for at first")
        AnalysisRequests.saveAsked([id(1), id(3)], defaults)
        check(AnalysisRequests.loadAsked(defaults) == [id(1), id(3)], "what was asked for is read back")
        defaults.set(["not-a-uuid", id(2).uuidString], forKey: AnalysisRequests.askedKey)
        check(AnalysisRequests.loadAsked(defaults) == [id(2)], "an unreadable entry is ignored, the rest kept")
        defaults.removePersistentDomain(forName: suite)
    }
}
