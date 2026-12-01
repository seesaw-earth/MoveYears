// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Weekly plans: a few sessions to do in a week, in a set order — "session 1, session 2, session 3" — each a list of
// exercises that Follow Along plays one after the other. Foundation only (checked on Linux by
// Checks/linux/exercise_main.swift); the screens are in PlanViews.swift.
//
// - Sample plans come with the app (ExercisePlanCatalog): put together from the library by body area and by seated or
//   standing, the same for everyone. They are not chosen for the person, never from a check's result, and are not a
//   prescription; the screens say so, as the library does. The person can also make their own plan, from their
//   routines or exercise by exercise, or copy a sample and change it.
// - One plan is in use at a time (or none). The week is the calendar week as the region starts it. A session counts
//   for the week only when the person stamps it at the end of Follow Along ("I did this") — the app never ticks a
//   session off by itself, and a session stamped twice in a week counts once.
// - The order is a suggestion the screen follows, not a lock: the next session not yet stamped this week is offered
//   first; any session can still be opened. A new week starts again at session 1.
// - No streaks, no targets carried over, nothing lost by a week off: last week is shown as what it was, nothing more.
//   The marks are a self-record only (as ExerciseNotes), on this device (UserDefaults, apart from the album), never
//   scored, never read by the checks and never in the report for the doctor.
//
// Saved as one JSON document ({"version": 1, …}) under "exercise.plans"; fields are read with defaults, and a document
// that cannot be read is kept, untouched, under "exercise.plans.unreadable" before a new one is started.

import Foundation
import Combine

/// One session of a plan: its exercises in order, each with how many demonstrations to play.
struct PlanSession: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    /// The person's own name for it (their own plans); empty: "Session n".
    var name: String
    var steps: [RoutineStep]

    init(id: UUID = UUID(), name: String = "", steps: [RoutineStep] = []) {
        self.id = id
        self.name = name
        self.steps = steps
    }

    enum CodingKeys: String, CodingKey { case id, name, steps }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  steps: try c.decodeIfPresent([RoutineStep].self, forKey: .steps) ?? [])
    }
}

/// A weekly plan: its sessions, in the order to do them within a week.
struct ExercisePlan: Codable, Hashable, Identifiable, Sendable {
    static let defaultRestSeconds = 20
    static let maxSessions = 7

    /// A sample plan's fixed ID ("sample.…"), or a UUID string for the person's own.
    var id: String
    var name: String
    var sessions: [PlanSession]
    var pace: FollowAlongPace
    /// Rest between a session's exercises, in seconds.
    var restSeconds: Int
    /// One of the app's sample plans (not editable; it can be copied).
    var sample: Bool

    init(id: String = UUID().uuidString, name: String, sessions: [PlanSession] = [], pace: FollowAlongPace = .normal,
         restSeconds: Int = ExercisePlan.defaultRestSeconds, sample: Bool = false) {
        self.id = id
        self.name = name
        self.sessions = Array(sessions.prefix(Self.maxSessions))
        self.pace = pace
        self.restSeconds = min(FollowAlong.maxRestSeconds, max(0, restSeconds))
        self.sample = sample
    }

    enum CodingKeys: String, CodingKey { case id, name, sessions, pace, restSeconds = "rest_s" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString,
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  sessions: try c.decodeIfPresent([PlanSession].self, forKey: .sessions) ?? [],
                  pace: (try? c.decodeIfPresent(FollowAlongPace.self, forKey: .pace)) ?? .normal,
                  restSeconds: try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? ExercisePlan.defaultRestSeconds)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(sessions, forKey: .sessions)
        try c.encode(pace, forKey: .pace)
        try c.encode(restSeconds, forKey: .restSeconds)
    }

    /// What a session plays: the steps the library still has, each with this plan's rest after it.
    /// `duration` gives a demonstration's length in seconds, or nil for an exercise no longer in the library.
    func items(_ session: Int, duration: (String) -> Double?) -> [FollowAlongItem] {
        guard sessions.indices.contains(session) else { return [] }
        return sessions[session].steps.compactMap { s in
            duration(s.exerciseID).map { FollowAlongItem(exerciseID: s.exerciseID, cycleSeconds: $0, cycles: s.cycles,
                                                         restSeconds: restSeconds) }
        }
    }
}

/// Which session of which plan a Follow Along session plays (FollowAlongPlan.planSession).
struct PlanSessionRef: Hashable, Sendable {
    let planID: String
    /// The session's place in the plan, from 0.
    let session: Int
}

/// The person's own stamp on a plan's session: the plan, the session's place, and the day ("yyyy-MM-dd").
struct PlanMark: Codable, Hashable, Sendable {
    var planID: String
    var session: Int
    var day: String

    enum CodingKeys: String, CodingKey { case planID = "plan", session, day }
}

/// A plan's week as the screens show it.
struct PlanWeek: Equatable, Sendable {
    /// How many sessions the plan has.
    let total: Int
    /// The sessions stamped this week (their places, from 0).
    let done: Set<Int>
    /// The first session not stamped this week, in the plan's order; nil when every one is.
    let next: Int?
    /// Sessions stamped in the week before (shown as it was; nothing is carried over).
    let lastWeek: Int

    var complete: Bool { total > 0 && next == nil }
}

private struct PlanDocument: Codable {
    var version = 1
    var active: String?
    var plans: [ExercisePlan] = []
    var marks: [PlanMark] = []

    enum CodingKeys: String, CodingKey { case version, active, plans, marks }

    init(active: String? = nil, plans: [ExercisePlan] = [], marks: [PlanMark] = []) {
        self.active = active
        self.plans = plans
        self.marks = marks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        active = try c.decodeIfPresent(String.self, forKey: .active)
        plans = try c.decodeIfPresent([ExercisePlan].self, forKey: .plans) ?? []
        marks = try c.decodeIfPresent([PlanMark].self, forKey: .marks) ?? []
    }
}

/// The sample plans that come with the app. Lists of library IDs only (the motion data stays in motions.json); an
/// exercise a library update removes is left out when a session plays.
enum ExercisePlanCatalog {
    private static func session(_ ids: [String]) -> PlanSession {
        // Stable IDs, so a sample session is the same value each time the catalog is read.
        PlanSession(id: stableID(ids.joined(separator: "|")), steps: ids.map { RoutineStep(id: stableID($0), exerciseID: $0) })
    }

    /// A UUID made from a text (FNV-1a, twice), the same on every launch.
    static func stableID(_ text: String) -> UUID {
        func hash(_ seed: UInt64) -> UInt64 {
            var h = seed
            for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return h
        }
        let a = hash(0xcbf29ce484222325), b = hash(0x84222325cbf29ce4)
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8((a >> (8 * UInt64(i))) & 0xff)
            bytes[8 + i] = UInt8((b >> (8 * UInt64(i))) & 0xff)
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// The samples, in the app's language (their names are the app's texts, not the library's).
    static var samples: [ExercisePlan] {
        [
            ExercisePlan(id: "sample.seated-neck-shoulders", name: tr("Seated: neck and shoulders"), sessions: [
                session(["deskbreak_chair_neck_turn", "deskbreak_chair_neck_nod", "deskbreak_chair_neck_tilt",
                         "deskbreak_chair_chin_tuck", "deskbreak_chair_shoulder_shrugs", "deskbreak_chair_shoulder_rolls"]),
                session(["deskbreak_chair_shoulder_rolls", "deskbreak_chair_scapular_squeeze", "deskbreak_chair_w_squeeze",
                         "deskbreak_chair_front_raise", "deskbreak_chair_lateral_raise", "deskbreak_chair_breathing_arms"]),
                session(["deskbreak_chair_neck_turn", "deskbreak_chair_neck_tilt", "deskbreak_chair_shoulder_shrugs",
                         "deskbreak_chair_arm_circles", "deskbreak_chair_overhead_reach", "deskbreak_chair_reach_up_stretch"]),
            ], sample: true),
            ExercisePlan(id: "sample.seated-arms-trunk", name: tr("Seated: arms and trunk"), sessions: [
                session(["deskbreak_chair_biceps_curl", "deskbreak_chair_hands_to_shoulders", "deskbreak_chair_front_raise",
                         "deskbreak_chair_shoulder_press", "deskbreak_chair_rowing", "deskbreak_chair_breathing_arms"]),
                session(["deskbreak_chair_cat_cow", "deskbreak_chair_hip_hinge", "deskbreak_chair_side_bend",
                         "deskbreak_chair_twist", "deskbreak_chair_back_extension", "deskbreak_chair_upper_back_stretch"]),
                session(["deskbreak_chair_reach_across", "deskbreak_chair_punches", "deskbreak_chair_lateral_raise",
                         "deskbreak_chair_torso_circles", "deskbreak_chair_overhead_reach", "deskbreak_chair_breathing_arms"]),
            ], sample: true),
            ExercisePlan(id: "sample.standing-shoulders", name: tr("Standing: shoulders and posture"), sessions: [
                session(["deskbreak_neck_rotation", "deskbreak_neck_side_tilt", "deskbreak_shoulder_shrugs",
                         "deskbreak_shoulder_rolls_back", "deskbreak_scapular_squeeze", "deskbreak_arms_back_chest_stretch"]),
                session(["deskbreak_front_raise", "deskbreak_lateral_raise", "deskbreak_y_raise",
                         "deskbreak_t_raise", "deskbreak_w_squeeze", "deskbreak_overhead_reach"]),
                session(["deskbreak_chin_tuck", "deskbreak_levator_stretch", "deskbreak_external_rotation",
                         "deskbreak_goalpost_rotation", "deskbreak_standing_snow_angel", "deskbreak_arm_circles_small"]),
            ], sample: true),
            ExercisePlan(id: "sample.seated-short-five", name: tr("Seated: five short sessions"), sessions: [
                session(["deskbreak_chair_neck_turn", "deskbreak_chair_shoulder_rolls", "deskbreak_chair_front_raise",
                         "deskbreak_chair_breathing_arms"]),
                session(["deskbreak_chair_neck_tilt", "deskbreak_chair_scapular_squeeze", "deskbreak_chair_side_bend",
                         "deskbreak_chair_reach_up_stretch"]),
                session(["deskbreak_chair_neck_nod", "deskbreak_chair_shoulder_shrugs", "deskbreak_chair_biceps_curl",
                         "deskbreak_chair_twist"]),
                session(["deskbreak_chair_chin_tuck", "deskbreak_chair_w_squeeze", "deskbreak_chair_lateral_raise",
                         "deskbreak_chair_cat_cow"]),
                session(["deskbreak_chair_neck_turn", "deskbreak_chair_arm_circles", "deskbreak_chair_overhead_reach",
                         "deskbreak_chair_breathing_arms"]),
            ], sample: true),
        ]
    }
}

/// The person's plans, the one in use, and their stamps on its sessions — on this device.
@MainActor
final class ExercisePlans: ObservableObject {
    static let key = "exercise.plans"
    static let unreadableKey = "exercise.plans.unreadable"
    /// Days a stamp is kept (as the marks of ExerciseNotes).
    static let keepDays = 60

    /// The person's own plans (the samples are in ExercisePlanCatalog).
    @Published private(set) var own: [ExercisePlan]
    /// The plan in use (a sample's ID or one of the person's own); nil: none.
    @Published private(set) var activeID: String?
    @Published private(set) var marks: [PlanMark]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key) else { own = []; activeID = nil; marks = []; return }
        if let doc = try? JSONDecoder().decode(PlanDocument.self, from: data) {
            own = doc.plans
            activeID = doc.active
            marks = doc.marks
        } else {
            // Never lose what cannot be read: keep it aside (once) and start afresh.
            if defaults.data(forKey: Self.unreadableKey) == nil { defaults.set(data, forKey: Self.unreadableKey) }
            own = []; activeID = nil; marks = []
        }
    }

    // MARK: reading

    /// Every plan: the samples first, then the person's own.
    var all: [ExercisePlan] { ExercisePlanCatalog.samples + own }

    func plan(_ id: String?) -> ExercisePlan? {
        guard let id else { return nil }
        return own.first { $0.id == id } ?? ExercisePlanCatalog.samples.first { $0.id == id }
    }

    /// The plan in use, if it still exists.
    var active: ExercisePlan? { plan(activeID) }

    /// "Session 2", or the person's own name for it.
    static func sessionTitle(_ plan: ExercisePlan, _ index: Int) -> String {
        let own = plan.sessions.indices.contains(index) ? plan.sessions[index].name.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return own.isEmpty ? tr("Session %lld", index + 1) : own
    }

    /// A plan's week: which sessions are stamped this week, which comes next, and how many were stamped last week.
    func week(of plan: ExercisePlan, now: Date = Date(), calendar: Calendar = .current) -> PlanWeek {
        Self.week(of: plan, marks: marks, now: now, calendar: calendar)
    }

    static func week(of plan: ExercisePlan, marks: [PlanMark], now: Date, calendar: Calendar) -> PlanWeek {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let before = calendar.date(byAdding: .day, value: -7, to: start) ?? start
        func days(from a: Date, to b: Date) -> Set<String> {
            var out = Set<String>()
            var d = a
            while d < b {
                out.insert(ExerciseNotes.dayKey(d, calendar: calendar))
                guard let next = calendar.date(byAdding: .day, value: 1, to: d) else { break }
                d = next
            }
            return out
        }
        let thisWeek = days(from: start, to: end), lastWeek = days(from: before, to: start)
        let valid = plan.sessions.indices
        let mine = marks.filter { $0.planID == plan.id && valid.contains($0.session) }
        let done = Set(mine.filter { thisWeek.contains($0.day) }.map(\.session))
        let last = Set(mine.filter { lastWeek.contains($0.day) }.map(\.session)).count
        return PlanWeek(total: plan.sessions.count, done: done, next: valid.first { !done.contains($0) }, lastWeek: last)
    }

    // MARK: the person's choices

    /// Use this plan (nil: none). The stamps of other plans are kept; they simply do not show.
    func use(_ id: String?) {
        guard id == nil || plan(id) != nil else { return }
        activeID = id
        save()
    }

    /// The person's own stamp on a session, at the end of Follow Along. Once per session and day.
    func markDone(_ ref: PlanSessionRef, on date: Date = Date(), calendar: Calendar = .current) {
        guard let p = plan(ref.planID), p.sessions.indices.contains(ref.session) else { return }
        let mark = PlanMark(planID: ref.planID, session: ref.session, day: ExerciseNotes.dayKey(date, calendar: calendar))
        if !marks.contains(mark) { marks.append(mark) }
        let oldest = ExerciseNotes.dayKey(calendar.date(byAdding: .day, value: -Self.keepDays, to: date) ?? date, calendar: calendar)
        marks = marks.filter { $0.day >= oldest }
        save()
    }

    /// Take a stamp back (the plan's page): this week's stamp on that session.
    func unmark(_ ref: PlanSessionRef, now: Date = Date(), calendar: Calendar = .current) {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let first = ExerciseNotes.dayKey(start, calendar: calendar)
        marks.removeAll { $0.planID == ref.planID && $0.session == ref.session && $0.day >= first }
        save()
    }

    // MARK: the person's own plans

    /// A new plan of the person's own (empty, or with sessions), at the top of their list.
    @discardableResult
    func create(name: String, sessions: [PlanSession] = []) -> ExercisePlan {
        let p = ExercisePlan(name: Self.clean(name, fallback: suggestedName()), sessions: sessions)
        own.insert(p, at: 0)
        save()
        return p
    }

    /// The person's own copy of a plan (a sample, or one of theirs), to change as they like.
    @discardableResult
    func copy(_ id: String) -> ExercisePlan? {
        guard let o = plan(id) else { return nil }
        let p = ExercisePlan(name: tr("%@ (copy)", o.name),
                             sessions: o.sessions.map { s in
                                 PlanSession(name: s.name, steps: s.steps.map { RoutineStep(exerciseID: $0.exerciseID, cycles: $0.cycles) })
                             },
                             pace: o.pace, restSeconds: o.restSeconds)
        own.insert(p, at: 0)
        save()
        return p
    }

    /// Changes to one of the person's own plans (a sample is never changed). Stamps on sessions that no longer exist
    /// are dropped.
    func update(_ plan: ExercisePlan) {
        guard let i = own.firstIndex(where: { $0.id == plan.id }) else { return }
        var p = plan
        p.sample = false
        p.name = Self.clean(p.name, fallback: own[i].name)
        p.sessions = Array(p.sessions.prefix(ExercisePlan.maxSessions))
        guard p != own[i] else { return }
        // A stamp names a session by its place: when the sessions change places or go, this plan's stamps go too
        // (they would name another session). Changing a session's exercises keeps them.
        if p.sessions.map(\.id) != own[i].sessions.map(\.id) { marks.removeAll { $0.planID == p.id } }
        own[i] = p
        save()
    }

    func delete(_ id: String) {
        guard own.contains(where: { $0.id == id }) else { return }
        own.removeAll { $0.id == id }
        marks.removeAll { $0.planID == id }
        if activeID == id { activeID = nil }
        save()
    }

    /// "My plan", "My plan 2" … (the first free one).
    func suggestedName() -> String {
        let taken = Set(own.map(\.name))
        let first = tr("My plan")
        if !taken.contains(first) { return first }
        var n = 2
        while taken.contains(tr("My plan %lld", n)) { n += 1 }
        return tr("My plan %lld", n)
    }

    private static func clean(_ name: String, fallback: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? fallback : String(t.prefix(80))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(PlanDocument(active: activeID, plans: own, marks: marks)) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
