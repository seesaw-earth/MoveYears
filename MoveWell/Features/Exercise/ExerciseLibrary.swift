// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise library (Exercise tab): 50 movement demonstrations from OpenMotionLibrary v0.5, retargeted from
// Desk Break (MIT licence, Shlomy Reshef; Research/exercise-library). One data file, Library/motions.json, is the
// only copy: this list reads its names and labels, and the viewer page (ExerciseViewer.swift) is given the same
// file. To change or add movements, edit motions.json; the page draws whatever it holds.
//
// The movements are procedural teaching prototypes: not clinically or biomechanically validated, and never a
// prescription. Nothing in the checks or their results chooses, orders or recommends an exercise, and this module
// reads no recordings or results and loads no pose model (InstantHMR, YOLO). What the person marks here (My
// exercises, the days they did one, their routines) stays on this device, apart from the album, and is never scored.

import Foundation
import Combine

/// A text as motions.json writes it: English always, Chinese and Spanish when present (else English).
struct LibraryText: Decodable, Hashable, Sendable {
    let en: String
    let zh: String?
    let es: String?

    var current: String {
        switch L10n.language {
        case .chinese: return zh ?? en
        case .spanish: return es ?? en
        default: return en
        }
    }

    /// Every language, for search: a name can be found in any of them.
    var all: [String] { [en, zh, es].compactMap { $0 } }
}

/// The body area, motions.json's `category`.
enum ExerciseArea: String, CaseIterable, Identifiable, Sendable {
    case neck
    case upperBody = "upper-body"
    case trunk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neck: return tr("Neck")
        case .upperBody: return tr("Upper body")
        case .trunk: return tr("Trunk")
        }
    }
}

/// Seated (on a chair) or standing, motions.json's `mode`.
enum ExercisePosition: String, CaseIterable, Identifiable, Sendable {
    case seated, standing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .seated: return tr("Seated")
        case .standing: return tr("Standing")
        }
    }

    var symbol: String {
        switch self {
        case .seated: return "chair"
        case .standing: return "figure.stand"
        }
    }
}

/// What the camera needs to see while the person does an exercise (the recorded exercise's setup check).
///   upperBody — seated exercises of the neck and the upper body: the head, the shoulders and room for the hands;
///               the person may sit at a table, the phone may lean, the legs and feet may be hidden
///   wholeBody — everything else (standing, or the trunk): the whole body, the phone upright
enum ExerciseFraming: String, Sendable {
    case upperBody, wholeBody

    /// A session's framing: the upper body only when every exercise in it is an upper-body one.
    static func of(_ exercises: [Exercise]) -> ExerciseFraming {
        !exercises.isEmpty && exercises.allSatisfy { $0.framing == .upperBody } ? .upperBody : .wholeBody
    }
}

/// One movement: what the list shows. The keyframes stay in the file for the viewer page.
struct Exercise: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: LibraryText
    let description: LibraryText
    let category: String
    let mode: String
    let equipment: [String]
    let durationSeconds: Double
    let reviewStatus: String

    enum CodingKeys: String, CodingKey {
        case id, name, description, category, mode, equipment
        case durationSeconds = "duration_s"
        case reviewStatus = "review_status"
    }

    var area: ExerciseArea? { ExerciseArea(rawValue: category) }
    var position: ExercisePosition? { ExercisePosition(rawValue: mode) }

    /// Seated and of the neck or the upper body: only the upper body needs to be in the picture.
    var framing: ExerciseFraming {
        position == .seated && (area == .neck || area == .upperBody) ? .upperBody : .wholeBody
    }

    /// Area and position, the row's second line ("Neck · Seated").
    var subtitle: String {
        [area?.title, position?.title].compactMap { $0 }.joined(separator: " · ")
    }

    /// The search box: any language's name, the area or the position.
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let haystack = name.all + [id, area?.title ?? "", position?.title ?? ""]
        return haystack.contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

private struct ExerciseLibraryFile: Decodable {
    let exercises: [Exercise]
}

/// The bundled library, read once when the Exercise tab first opens (off the main thread).
@MainActor
final class ExerciseLibrary: ObservableObject {
    @Published private(set) var exercises: [Exercise] = []
    @Published private(set) var failed = false

    static var dataURL: URL? { Bundle.main.url(forResource: "motions", withExtension: "json") }

    func load() async {
        guard exercises.isEmpty, !failed else { return }
        guard let url = Self.dataURL else { failed = true; return }
        let list = await Task.detached(priority: .userInitiated) { () -> [Exercise]? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(ExerciseLibraryFile.self, from: data).exercises
        }.value
        if let list, !list.isEmpty { exercises = list } else { failed = true }
    }

    func exercise(_ id: String?) -> Exercise? {
        guard let id else { return nil }
        return exercises.first { $0.id == id }
    }

    /// A routine's exercises that are still in the library, in its order, with what Follow Along plays.
    func session(for routine: ExerciseRoutine) -> (exercises: [Exercise], items: [FollowAlongItem]) {
        let items = routine.items { exercise($0)?.durationSeconds }
        return (items.compactMap { exercise($0.exerciseID) }, items)
    }
}

/// What the person marks: My exercises (a star) and the days they did an exercise. This device only
/// (UserDefaults), kept apart from the album, never scored and never in the report for the doctor.
@MainActor
final class ExerciseNotes: ObservableObject {
    static let favouritesKey = "exercise.favourites"
    static let doneKey = "exercise.done"
    /// Days kept for "This week" (older marks are dropped).
    static let keepDays = 60

    @Published private(set) var favourites: [String]
    /// "yyyy-MM-dd|exercise id", one per exercise and day.
    @Published private(set) var done: Set<String>
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favourites = defaults.stringArray(forKey: Self.favouritesKey) ?? []
        done = Set(defaults.stringArray(forKey: Self.doneKey) ?? [])
    }

    func isFavourite(_ id: String) -> Bool { favourites.contains(id) }

    func toggleFavourite(_ id: String) {
        if let i = favourites.firstIndex(of: id) { favourites.remove(at: i) } else { favourites.append(id) }
        defaults.set(favourites, forKey: Self.favouritesKey)
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func isDone(_ id: String, on date: Date = Date()) -> Bool { done.contains(Self.dayKey(date) + "|" + id) }

    func toggleDone(_ id: String, on date: Date = Date()) {
        let key = Self.dayKey(date) + "|" + id
        if done.contains(key) { done.remove(key) } else { done.insert(key) }
        store(on: date)
    }

    /// Follow Along's "Mark as done today": the exercises the person says they did. Adds marks, never removes one.
    func markDone(_ ids: [String], on date: Date = Date()) {
        guard !ids.isEmpty else { return }
        for id in ids { done.insert(Self.dayKey(date) + "|" + id) }
        store(on: date)
    }

    private func store(on date: Date) {
        let oldest = Self.dayKey(Calendar.current.date(byAdding: .day, value: -Self.keepDays, to: date) ?? date)
        done = done.filter { String($0.prefix(10)) >= oldest }
        defaults.set(Array(done).sorted(), forKey: Self.doneKey)
    }

    /// The seven days of this week (the region's first weekday first) and whether any exercise was marked on each.
    func week(containing now: Date = Date(), calendar: Calendar = .current) -> [ExerciseDay] {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let marked = Set(done.map { String($0.prefix(10)) })
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            .map { ExerciseDay(date: $0, done: marked.contains(Self.dayKey($0, calendar: calendar))) }
    }
}

/// A day of "This week".
struct ExerciseDay: Identifiable {
    let date: Date
    let done: Bool
    var id: Date { date }
}
