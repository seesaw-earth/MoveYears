// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// My routines: playlists the person builds from the exercise library — which exercises, in which order, how many
// demonstrations of each, the pace and the rest between them. A routine stores exercise IDs only (the motion data
// stays in motions.json), stays on this device (UserDefaults, apart from the album) and is never scored, never read
// by the checks and never in the report for the doctor. A routine is the person's own list, not a prescription or a
// dose; nothing here suggests what to put in it.
//
// Saved as one JSON document ({"version": 1, "routines": [...]}) under "exercise.routines". Fields are read with
// defaults, so routines survive app updates; if the document cannot be read it is kept, untouched, under
// "exercise.routines.unreadable" before a new one is started. An exercise that a library update removes stays in the
// routine, marked as no longer in the library, and is left out when the routine plays.

import Foundation
import Combine

/// One exercise of a routine.
struct RoutineStep: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var exerciseID: String
    /// Demonstrations to play: the animation's loops, not the person's repetitions.
    var cycles: Int

    init(id: UUID = UUID(), exerciseID: String, cycles: Int = ExerciseRoutine.defaultCycles) {
        self.id = id
        self.exerciseID = exerciseID
        self.cycles = min(FollowAlong.maxCycles, max(1, cycles))
    }

    enum CodingKeys: String, CodingKey { case id, exerciseID = "exercise", cycles }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  exerciseID: try c.decode(String.self, forKey: .exerciseID),
                  cycles: try c.decodeIfPresent(Int.self, forKey: .cycles) ?? ExerciseRoutine.defaultCycles)
    }
}

/// A playlist the person made.
struct ExerciseRoutine: Codable, Hashable, Identifiable, Sendable {
    static let defaultCycles = 3
    static let defaultRestSeconds = 30

    var id = UUID()
    var name: String
    var steps: [RoutineStep]
    var pace: FollowAlongPace
    /// Rest between exercises, in seconds (0: none).
    var restSeconds: Int
    var created: Date
    var modified: Date

    init(id: UUID = UUID(), name: String, steps: [RoutineStep] = [], pace: FollowAlongPace = .normal,
         restSeconds: Int = ExerciseRoutine.defaultRestSeconds, created: Date = Date(), modified: Date = Date()) {
        self.id = id
        self.name = name
        self.steps = steps
        self.pace = pace
        self.restSeconds = min(FollowAlong.maxRestSeconds, max(0, restSeconds))
        self.created = created
        self.modified = modified
    }

    enum CodingKeys: String, CodingKey { case id, name, steps, pace, restSeconds = "rest_s", created, modified }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  steps: try c.decodeIfPresent([RoutineStep].self, forKey: .steps) ?? [],
                  pace: (try? c.decodeIfPresent(FollowAlongPace.self, forKey: .pace)) ?? .normal,
                  restSeconds: try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? ExerciseRoutine.defaultRestSeconds,
                  created: try c.decodeIfPresent(Date.self, forKey: .created) ?? Date(),
                  modified: try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date())
    }

    /// The list's selection tag (exercises are tagged by their motions.json id).
    var tag: String { Self.tagPrefix + id.uuidString }
    static let tagPrefix = "routine:"

    static func id(fromTag tag: String?) -> UUID? {
        guard let tag, tag.hasPrefix(tagPrefix) else { return nil }
        return UUID(uuidString: String(tag.dropFirst(tagPrefix.count)))
    }

    /// What plays: the steps the library still has, each with this routine's rest after it.
    /// `duration` gives a demonstration's length in seconds, or nil for an exercise no longer in the library.
    func items(duration: (String) -> Double?) -> [FollowAlongItem] {
        steps.compactMap { s in
            duration(s.exerciseID).map { FollowAlongItem(exerciseID: s.exerciseID, cycleSeconds: $0, cycles: s.cycles,
                                                         restSeconds: restSeconds) }
        }
    }
}

private struct RoutineDocument: Codable {
    var version = 1
    var routines: [ExerciseRoutine]
}

/// The person's routines, on this device.
@MainActor
final class ExerciseRoutines: ObservableObject {
    static let key = "exercise.routines"
    static let unreadableKey = "exercise.routines.unreadable"

    @Published private(set) var routines: [ExerciseRoutine]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key) else { routines = []; return }
        if let doc = try? JSONDecoder().decode(RoutineDocument.self, from: data) {
            routines = doc.routines
        } else {
            // Never lose what cannot be read: keep it aside (once) and start a new list.
            if defaults.data(forKey: Self.unreadableKey) == nil { defaults.set(data, forKey: Self.unreadableKey) }
            routines = []
        }
    }

    func routine(_ id: UUID?) -> ExerciseRoutine? {
        guard let id else { return nil }
        return routines.first { $0.id == id }
    }

    /// A new routine at the top of the list.
    @discardableResult
    func create(name: String, exerciseIDs: [String] = []) -> ExerciseRoutine {
        let r = ExerciseRoutine(name: Self.clean(name, fallback: suggestedName()),
                                steps: exerciseIDs.map { RoutineStep(exerciseID: $0) })
        routines.insert(r, at: 0)
        save()
        return r
    }

    func update(_ routine: ExerciseRoutine) {
        guard let i = routines.firstIndex(where: { $0.id == routine.id }) else { return }
        var r = routine
        r.name = Self.clean(r.name, fallback: routines[i].name)
        guard r != routines[i] else { return }
        r.modified = Date()
        routines[i] = r
        save()
    }

    func delete(_ id: UUID) {
        routines.removeAll { $0.id == id }
        save()
        // The Exercise screen's pinned or last routine no longer points at it (ExerciseLandingAction.swift).
        ExerciseLandingMarks.forget(id, defaults)
    }

    /// A copy just below the original, with new IDs.
    @discardableResult
    func duplicate(_ id: UUID) -> ExerciseRoutine? {
        guard let i = routines.firstIndex(where: { $0.id == id }) else { return nil }
        let o = routines[i]
        let copy = ExerciseRoutine(name: tr("%@ (copy)", o.name), steps: o.steps.map { RoutineStep(exerciseID: $0.exerciseID, cycles: $0.cycles) },
                                   pace: o.pace, restSeconds: o.restSeconds)
        routines.insert(copy, at: i + 1)
        save()
        return copy
    }

    /// "My routine", "My routine 2" … (the first free one).
    func suggestedName() -> String {
        let taken = Set(routines.map(\.name))
        let first = tr("My routine")
        if !taken.contains(first) { return first }
        var n = 2
        while taken.contains(tr("My routine %lld", n)) { n += 1 }
        return tr("My routine %lld", n)
    }

    private static func clean(_ name: String, fallback: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? fallback : String(t.prefix(80))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(RoutineDocument(routines: routines)) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
