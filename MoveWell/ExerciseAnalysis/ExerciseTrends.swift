// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// An exercise's measure across videos and days: one point per video, or one per day (the mean of that day's videos),
// and how each of the measure's two values changed from the first point to the last. Foundation only; checked on
// Linux (Checks/linux/exercise_measures_main.swift). The chart is in Features/ExerciseReview.
//
// - Only videos of the same exercise are put on one line, and only their values of the same measure.
// - A video counts only where its measure showed a clear movement: "no clear movement" is not drawn as a low point.
// - A day with several videos is their mean; the videos stay one tap away.
// - "Changed" is the plain difference between the first and the last point. Nothing here says whether a change is
//   real, good or enough: these are unvalidated video estimates, and how a person follows a figure varies from day
//   to day. No target, no norm, no score.

import Foundation

/// One analysed video of a recorded exercise.
struct ExerciseTrendSample: Hashable, Sendable {
    var id: UUID
    var date: Date
    var summary: ExerciseMeasureSummary
}

/// One point of a trend: a video, or a day.
struct ExerciseTrendPoint: Identifiable, Hashable, Sendable {
    var id: String
    /// The video's date, or the day's noon.
    var date: Date
    /// The measure's two values (to the left / up / forward and to the right / down / back; or the left and the right
    /// arm). Nil: none of the point's videos had that value.
    var first: Double?
    var second: Double?
    /// The videos behind the point, oldest first.
    var videos: [UUID]
}

/// An exercise that has analysed videos, for choosing which trend to show.
struct ExerciseTrendChoice: Identifiable, Hashable, Sendable {
    var exerciseID: String
    /// Videos with at least one clear measure, the days they were filmed on, and the latest of them.
    var videos: Int
    var days: Int
    var latest: Date
    var id: String { exerciseID }
}

struct ExerciseTrend: Sendable {
    let exerciseID: String
    let kind: ExerciseMeasureKind
    let byDay: Bool
    let points: [ExerciseTrendPoint]
    /// Videos of this exercise left out because this measure showed no clear movement in them.
    let unclear: Int

    /// The exercises with at least one video that shows a clear movement, the most recently filmed first.
    static func choices(_ samples: [ExerciseTrendSample], calendar: Calendar = .current) -> [ExerciseTrendChoice] {
        var byExercise: [String: [ExerciseTrendSample]] = [:]
        for s in samples where s.summary.measures.contains(where: \.clear) { byExercise[s.summary.exerciseID, default: []].append(s) }
        return byExercise.map { id, list in
            ExerciseTrendChoice(exerciseID: id, videos: list.count,
                                days: Set(list.map { calendar.startOfDay(for: $0.date) }).count,
                                latest: list.map(\.date).max() ?? .distantPast)
        }
        .sorted { $0.latest != $1.latest ? $0.latest > $1.latest : $0.exerciseID < $1.exerciseID }
    }

    /// The measures an exercise's videos carry, the exercise's main one first.
    static func kinds(_ samples: [ExerciseTrendSample], exerciseID: String) -> [ExerciseMeasureKind] {
        var seen: [ExerciseMeasureKind] = []
        for kind in ExerciseMeasureCatalog.measures(for: exerciseID) where samples.contains(where: { s in
            s.summary.exerciseID == exerciseID && s.summary.measures.contains { $0.kind == kind && $0.clear }
        }) {
            seen.append(kind)
        }
        return seen
    }

    init(_ samples: [ExerciseTrendSample], exerciseID: String, kind: ExerciseMeasureKind, byDay: Bool, calendar: Calendar = .current) {
        self.exerciseID = exerciseID
        self.kind = kind
        self.byDay = byDay
        let mine = samples.filter { $0.summary.exerciseID == exerciseID }.sorted { $0.date != $1.date ? $0.date < $1.date : $0.id.uuidString < $1.id.uuidString }
        var used: [(ExerciseTrendSample, ExerciseMeasureResult)] = []
        var skipped = 0
        for s in mine {
            if let m = s.summary.measures.first(where: { $0.kind == kind }), m.clear, m.first != nil || m.second != nil {
                used.append((s, m))
            } else {
                skipped += 1
            }
        }
        unclear = skipped
        func mean(_ values: [Double?]) -> Double? {
            let v = values.compactMap { $0 }.filter { $0.isFinite }
            return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
        }
        if byDay {
            var days: [Date: [(ExerciseTrendSample, ExerciseMeasureResult)]] = [:]
            for item in used { days[calendar.startOfDay(for: item.0.date), default: []].append(item) }
            points = days.keys.sorted().map { day in
                let list = days[day] ?? []
                return ExerciseTrendPoint(id: "d\(Int(day.timeIntervalSinceReferenceDate))", date: day.addingTimeInterval(12 * 3600),
                                          first: mean(list.map { $0.1.first }), second: mean(list.map { $0.1.second }),
                                          videos: list.map { $0.0.id })
            }
        } else {
            points = used.map { s, m in
                ExerciseTrendPoint(id: s.id.uuidString, date: s.date, first: m.first, second: m.second, videos: [s.id])
            }
        }
    }

    /// The difference between the last and the first point that have the value (nil with fewer than two).
    var change: (first: Double?, second: Double?) {
        func delta(_ value: (ExerciseTrendPoint) -> Double?) -> Double? {
            let v = points.compactMap(value)
            guard v.count >= 2, let a = v.first, let b = v.last else { return nil }
            return b - a
        }
        return (delta { $0.first }, delta { $0.second })
    }

    /// The largest value on the chart (for its scale), at least the measure's floor.
    var top: Double {
        let all = points.flatMap { [$0.first, $0.second] }.compactMap { $0 }
        return max(all.max() ?? 0, kind.floor)
    }

    /// The point nearest a date (the chart's selection).
    func nearest(to date: Date) -> ExerciseTrendPoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}
