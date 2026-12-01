// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The album's arrangement (Records › Videos): by date alone (as before), by training plan, or by exercise. By
// training plan there are three levels — the plan, then each of its exercises, then that exercise's days or months;
// by exercise, two — the exercise, then its days or months. A recorded exercise's video knows its exercise and, when
// it was followed as a session of a weekly plan, that plan (ExerciseLink.plan); a test's video knows its test. Videos
// that belong to no plan or exercise are not dropped: they come after, as "not from a plan" (by exercise too), the
// tests' videos and the others.
// Foundation only; checked in Checks/linux/check_review_main.swift.

import Foundation

/// What the album needs to know of a recording to arrange it.
struct RecordingItem: Equatable, Sendable {
    var id: UUID
    var date: Date
    /// A recorded exercise: its exercise, and the plan it was followed in (nil: none).
    var exerciseID: String? = nil
    var planID: String? = nil
    /// A test's video.
    var isCheck = false
}

enum RecordingArrangement: String, CaseIterable, Identifiable, Sendable {
    case date, plan, exercise
    var id: String { rawValue }
}

/// The recordings of one day or one month, newest first.
struct RecordingBucket: Identifiable, Equatable, Sendable {
    var date: Date
    var ids: [UUID]
    var id: Date { date }
}

struct RecordingGroup: Identifiable, Equatable, Sendable {
    enum Key: Hashable, Sendable {
        /// Everything, by date.
        case all
        case plan(String)
        case exercise(String)
        /// Recorded exercises followed outside a plan.
        case noPlan
        /// The tests' videos, and every other video.
        case checks, other
    }
    var key: Key
    var count: Int
    /// The group's newest recording.
    var latest: Date
    /// All of the group's recordings, in days or months.
    var buckets: [RecordingBucket]
    /// By training plan: the group's exercises, each with its own days or months, by their newest recording. Empty
    /// for a group that is not divided further (its buckets are what is shown).
    var children: [RecordingGroup] = []

    var id: String {
        switch key {
        case .all: return "all"
        case .plan(let p): return "plan:" + p
        case .exercise(let e): return "exercise:" + e
        case .noPlan: return "no-plan"
        case .checks: return "checks"
        case .other: return "other"
        }
    }
}

enum RecordingGroups {
    /// The album arranged: the groups in order (plans or exercises by their newest recording, newest first; then what
    /// belongs to none), each with its recordings in buckets of a day or a month, newest first. By training plan, a
    /// plan's group — and the group of recorded exercises outside a plan — is divided once more, by exercise.
    static func arrange(_ items: [RecordingItem], by arrangement: RecordingArrangement, byDay: Bool, calendar: Calendar = .current) -> [RecordingGroup] {
        func key(_ item: RecordingItem) -> RecordingGroup.Key {
            switch arrangement {
            case .date: return .all
            case .plan:
                if let p = item.planID { return .plan(p) }
                return item.exerciseID != nil ? .noPlan : (item.isCheck ? .checks : .other)
            case .exercise:
                if let e = item.exerciseID { return .exercise(e) }
                return item.isCheck ? .checks : .other
            }
        }
        func rank(_ k: RecordingGroup.Key) -> Int {
            switch k {
            case .all, .plan, .exercise: return 0
            case .noPlan: return 1
            case .checks: return 2
            case .other: return 3
            }
        }
        func ordered(_ groups: [RecordingGroup]) -> [RecordingGroup] {
            groups.sorted { a, b in
                if rank(a.key) != rank(b.key) { return rank(a.key) < rank(b.key) }
                return a.latest != b.latest ? a.latest > b.latest : a.id < b.id
            }
        }
        let unit: Calendar.Component = byDay ? .day : .month
        func group(_ key: RecordingGroup.Key, _ members: [RecordingItem], byExercise: Bool) -> RecordingGroup {
            let sorted = members.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString < $1.id.uuidString }
            var buckets: [RecordingBucket] = []
            for item in sorted {
                let start = calendar.dateInterval(of: unit, for: item.date)?.start ?? item.date
                if buckets.last?.date == start { buckets[buckets.count - 1].ids.append(item.id) } else { buckets.append(RecordingBucket(date: start, ids: [item.id])) }
            }
            var out = RecordingGroup(key: key, count: sorted.count, latest: sorted.first?.date ?? .distantPast, buckets: buckets)
            // One level further only when every recording has an exercise to go under: nothing is left out of sight.
            if byExercise, !sorted.contains(where: { $0.exerciseID == nil }) {
                var parts: [String: [RecordingItem]] = [:]
                for item in sorted { parts[item.exerciseID ?? "", default: []].append(item) }
                out.children = ordered(parts.map { group(.exercise($0.key), $0.value, byExercise: false) })
            }
            return out
        }
        var byKey: [RecordingGroup.Key: [RecordingItem]] = [:]
        for item in items { byKey[key(item), default: []].append(item) }
        return ordered(byKey.map { key, members in
            var nests = false
            if arrangement == .plan {
                switch key {
                case .plan, .noPlan: nests = true
                case .all, .exercise, .checks, .other: nests = false
                }
            }
            return group(key, members, byExercise: nests)
        })
    }

    /// Whether an exercise under a plan shows its days: a plan's only exercise is open, the others closed, until the
    /// person opens or closes one (`toggled` holds those changed from their default).
    static func isOpen(only: Bool, toggled: Bool) -> Bool { only != toggled }
}
