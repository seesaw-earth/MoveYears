// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise records as a stamp card (Foundation only; checked on Linux by Checks/linux/exercise_main.swift).
//
// After a session the person stamps the day themselves — "I did this", the existing marks (ExerciseNotes) — like the
// stamp cards of morning radio exercises. The summary shows what played as a few big tiles and the day's stamp; the
// stamp card shows the month, a stamp on each day with marks, and what was marked that day. The layout borrows from
// game consoles' results screens: one big moment, big numbers on coloured tiles, big rows to tick.
//
// What it is not: no streaks, no goals, no score, nothing lost by a day off (MOVEWELL_SPEC.md: the marks are a self-record only). The
// tiles show only what the app knows — how long the demonstrations played, how many played to their end, the days
// stamped this week — never a count of the person's movements.

import Foundation

/// What a Follow Along session played, for the summary's tiles and the TV's results board.
struct ExerciseResults: Equatable, Sendable {
    /// Seconds the demonstrations played (pauses and rests excluded).
    var playedSeconds: Double
    /// Exercises whose demonstrations all played.
    var finished: Int
    var total: Int
    var endedEarly: Bool

    init(playedSeconds: Double, finished: Int, total: Int, endedEarly: Bool) {
        self.playedSeconds = playedSeconds
        self.finished = finished
        self.total = total
        self.endedEarly = endedEarly
    }

    init(_ engine: FollowAlongEngine) {
        self.init(playedSeconds: engine.playingSeconds, finished: engine.outcomes.filter(\.finished).count,
                  total: engine.outcomes.count, endedEarly: engine.endedEarly)
    }

    /// The played time as one big number and its unit: seconds under a minute, else whole minutes (rounded).
    var playedTime: (number: String, unit: String) {
        let s = max(0, Int(playedSeconds.rounded()))
        if s < 60 { return ("\(s)", tr("sec")) }
        return ("\(Int((Double(s) / 60).rounded()))", tr("min"))
    }

    /// The headline: finished, or ended early (never a judgement of the person).
    var title: String { endedEarly ? tr("Ended early") : tr("All done") }
}

/// A day on the stamp card.
struct ExerciseStampDay: Identifiable, Equatable, Sendable {
    let date: Date
    /// Day of the month.
    let day: Int
    /// "yyyy-MM-dd" (ExerciseNotes.dayKey).
    let key: String
    /// The exercises marked done that day (motions.json IDs, sorted).
    let exercises: [String]
    let isToday: Bool
    let isFuture: Bool
    /// Older than the marks kept (ExerciseNotes.keepDays): shown, but nothing is known of it.
    let beforeKept: Bool

    var id: String { key }
    var stamped: Bool { !exercises.isEmpty }
}

/// One month of the stamp card, laid out in weeks as the region starts them.
struct ExerciseStampMonth: Equatable, Sendable {
    /// Midnight of the month's first day.
    let start: Date
    /// Empty cells before the first day (the region's first weekday first).
    let leading: Int
    let days: [ExerciseStampDay]
    /// Very short weekday names, in the region's order.
    let weekdays: [String]
    /// An earlier month still holds kept marks; a later month is not in the future.
    let hasEarlier: Bool
    let hasLater: Bool

    var stampedDays: Int { days.filter(\.stamped).count }

    /// The month holding `date`, from the marks ("yyyy-MM-dd|exercise id").
    static func make(done: Set<String>, containing date: Date, today: Date, calendar: Calendar,
                     keepDays: Int = 60) -> ExerciseStampMonth {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let todayStart = calendar.startOfDay(for: today)
        let oldest = calendar.date(byAdding: .day, value: -keepDays, to: todayStart) ?? todayStart
        var byDay: [String: [String]] = [:]
        for mark in done {
            let parts = mark.split(separator: "|", maxSplits: 1)
            guard parts.count == 2 else { continue }
            byDay[String(parts[0]), default: []].append(String(parts[1]))
        }
        let days: [ExerciseStampDay] = (0..<count).compactMap { i in
            guard let d = calendar.date(byAdding: .day, value: i, to: start) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            // The marks' own day key (ExerciseNotes.dayKey).
            let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            return ExerciseStampDay(date: d, day: i + 1, key: key, exercises: (byDay[key] ?? []).sorted(),
                                    isToday: calendar.isDate(d, inSameDayAs: todayStart), isFuture: d > todayStart,
                                    beforeKept: d < oldest)
        }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let weekdays = symbols.count == 7 ? Array(symbols[first...] + symbols[..<first]) : symbols
        let thisMonth = calendar.dateInterval(of: .month, for: todayStart)?.start ?? todayStart
        return ExerciseStampMonth(start: start, leading: leading, days: days, weekdays: weekdays,
                                  hasEarlier: start > oldest, hasLater: start < thisMonth)
    }

    /// A stamp's slight tilt, as a hand leaves it: the same for a day every time it is drawn (−9° … +7°).
    static func tilt(_ key: String) -> Double {
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Double(sum % 17) - 9
    }
}

extension ExerciseNotes {
    /// The stamp card's month holding `date`.
    func month(containing date: Date, today: Date = Date(), calendar: Calendar = .current) -> ExerciseStampMonth {
        ExerciseStampMonth.make(done: done, containing: date, today: today, calendar: calendar, keepDays: Self.keepDays)
    }

    /// Days of this week with a stamp.
    func stampedDaysThisWeek(now: Date = Date(), calendar: Calendar = .current) -> Int {
        week(containing: now, calendar: calendar).filter(\.done).count
    }
}
