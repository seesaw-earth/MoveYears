// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A test can have several videos: the two 4 m walks of the SPPB, a test done again because something went wrong,
// several older videos chosen in Photos. A session is one test in one sitting: its records in the order they were
// done (trial 1, 2, …), and the one the session's result rests on, by the rules the summaries already use
// (CheckSummary): the faster 4 m walk (SPPB: better of two), otherwise the last one with a standard value (or marked
// not possible), otherwise the last. Records carry their sitting's ID (TestConditions.sessionID); older ones have none
// and are grouped by day, as before — a retrospective grouping, since a day may hold separate sittings. A trial that
// was interrupted is listed but never the one that counts (CheckSummary.eligible). Foundation only
// (Checks/linux/reliability_gates.swift); the small views are in TestSessionViews.swift.

import Foundation

struct TestSession: Identifiable {
    let kind: CheckKind
    /// The start of the day (of its first trial).
    let day: Date
    /// Oldest first.
    let records: [CheckRecord]
    /// The record the session's result rests on.
    let counted: CheckRecord
    /// The sitting's ID; nil for older records grouped by day (retrospective).
    var sessionID: UUID? = nil

    var id: String { sessionID.map { "\(kind.rawValue).\($0.uuidString)" } ?? "\(kind.rawValue).\(Int(day.timeIntervalSince1970))" }
    var latest: CheckRecord { records[records.count - 1] }
    var videoIDs: [UUID] { records.compactMap(\.memoryID) }
    var isToday: Bool { Calendar.current.isDateInToday(day) }
}

enum TestSessions {
    /// A test's sessions, newest first: one per sitting (session ID), and one per day for older records without one.
    static func of(_ kind: CheckKind, records: [CheckRecord], summary: CheckSummary?, calendar: Calendar = .current) -> [TestSession] {
        var bySession: [UUID: [CheckRecord]] = [:]
        var byDay: [Date: [CheckRecord]] = [:]
        for r in records where r.kind == kind {
            if let s = r.conditions?.sessionID { bySession[s, default: []].append(r) }
            else { byDay[calendar.startOfDay(for: r.date), default: []].append(r) }
        }
        let sessions = bySession.map { id, list -> TestSession in
            let sorted = list.sorted { $0.date < $1.date }
            return TestSession(kind: kind, day: calendar.startOfDay(for: sorted[0].date), records: sorted,
                               counted: counted(sorted, summary), sessionID: id)
        }
        let days = byDay.map { day, list -> TestSession in
            let sorted = list.sorted { $0.date < $1.date }
            return TestSession(kind: kind, day: day, records: sorted, counted: counted(sorted, summary))
        }
        return (sessions + days).sorted { ($0.latest.date, $0.day) > ($1.latest.date, $1.day) }
    }

    /// The record a session's result rests on (non-empty list, oldest first): never an interrupted trial when another
    /// counts.
    static func counted(_ records: [CheckRecord], _ s: CheckSummary?) -> CheckRecord {
        let last = records[records.count - 1]
        guard let s else { return last }
        if last.kind == .walk4m {
            let timed = records.filter { s.scored($0) != nil }
            if let best = timed.max(by: { (s.scored($0) ?? 0) < (s.scored($1) ?? 0) }) { return best }
        }
        return records.last { s.counts($0) } ?? last
    }

    /// Which one counts, said once on the test page when a day has more than one.
    static func rule(_ kind: CheckKind) -> String {
        kind == .walk4m ? tr("The faster walk counts (SPPB: better of two).")
                        : tr("When a test is done more than once on a day, the last one counts.")
    }

    /// Times (TUG, five chair stands) are better when lower; every other scored value when higher.
    static func higherIsBetter(_ kind: CheckKind) -> Bool { ![.tug, .chair5, .tugDual].contains(kind) }

    /// The counted standard values of the latest sessions, oldest first, for the tile's small trend: drawn so that up
    /// is always better (a faster TUG goes up), as a family reads a line.
    static func trend(_ sessions: [TestSession], summary: CheckSummary?, last n: Int = 6) -> [Double] {
        guard let summary, let kind = sessions.first?.kind else { return [] }
        let sign = higherIsBetter(kind) ? 1.0 : -1.0
        return sessions.prefix(n).reversed().compactMap { summary.scored($0.counted).map { $0 * sign } }
    }
}

