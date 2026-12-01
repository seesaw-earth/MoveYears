// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What goes into an exchange folder (ExchangeFormat.swift): from what the iPhone holds and what the person chose —
// the days, and whether the videos, the pose data, the results and the profile go with them — to the diary and the
// list of files to copy. No file is touched here (ExchangeWriter.swift does that), so every rule can be checked on
// its own (Checks/linux/exchange_checks.swift):
//  • a day is the person's calendar day; a video belongs to the day it was recorded, a session to the day it began,
//    a result to its date, a stamp to the day it was made for;
//  • only the chosen days leave the phone, and of them only what was asked for: without "results" neither the tests'
//    records nor their videos; without "videos" the diary still lists each video, with no file;
//  • nothing unfinished is copied: no checkpoint of a pass that was stopped, no analysis set aside during a
//    re-analysis.
//
// Foundation only.

import Foundation

/// A session of a plan stamped on a day, as the app keeps it (Features/Exercise/ExercisePlans.swift: PlanMark).
struct ExchangePlanStamp: Equatable, Sendable {
    var planID: String
    var session: Int
    /// "yyyy-MM-dd".
    var day: String

    init(planID: String, session: Int, day: String) {
        self.planID = planID
        self.session = session
        self.day = day
    }
}

/// Everything on the device an export can draw on. The screen gathers it (the album, the session records, the stamps
/// in UserDefaults, the library's names); the rules below choose from it.
struct ExchangeSource {
    var memories: [Memory] = []
    var checks: [CheckRecord] = []
    var abilities: [AbilityEntry] = []
    var sessions: [ExerciseSessionRecord] = []
    /// "yyyy-MM-dd|exercise id", as ExerciseNotes keeps them.
    var doneMarks: Set<String> = []
    var planStamps: [ExchangePlanStamp] = []
    var person: Person?
    /// Exercise ID → language → name; plan ID → name.
    var exerciseNames: [String: [String: String]] = [:]
    var planNames: [String: String] = [:]
}

/// What the person chose.
struct ExchangeOptions: Equatable, Sendable {
    /// "yyyy-MM-dd".
    var days: Set<String> = []
    var videos = true
    /// The pose data the iPhone already has for the days' videos.
    var analysis = true
    /// Tests, questionnaires and the ability ladder — and the tests' videos.
    var results = true
    var person = true

    var contents: ExchangeManifest.Contents {
        ExchangeManifest.Contents(videos: videos, analysis: analysis, results: results, person: person)
    }
}

/// A day that has something to export, for the list the person chooses from.
struct ExchangeDaySummary: Identifiable, Equatable, Sendable {
    /// "yyyy-MM-dd".
    var day: String
    /// The day's start.
    var date: Date
    var sessions: Int
    var videos: Int
    var results: Int
    var stamps: Int
    /// The size of the day's video files on the device.
    var videoBytes: Int64
    var id: String { day }
}

/// A file to put into the folder: where it is in the app's data folder, and where it goes.
struct ExchangeCopy: Equatable, Sendable {
    /// The file's name in the app's data folder.
    var source: String
    /// Its path in the exchange folder.
    var path: String
    var role: ExchangeManifest.File.Role
    var memoryID: UUID
}

enum ExchangeBuilder {
    // MARK: the days to choose from

    /// Every day that holds a session, a video, a result or a stamp, newest first. `fileBytes`: the size of a file
    /// in the app's data folder (nil: not there).
    static func availableDays(_ source: ExchangeSource, calendar: Calendar, fileBytes: (String) -> Int64?) -> [ExchangeDaySummary] {
        var days: [String: ExchangeDaySummary] = [:]
        func at(_ key: String, _ change: (inout ExchangeDaySummary) -> Void) {
            guard let date = ExchangeFormat.date(ofDay: key, calendar: calendar) else { return }     // an unreadable stamp
            var d = days[key] ?? ExchangeDaySummary(day: key, date: date, sessions: 0, videos: 0, results: 0, stamps: 0, videoBytes: 0)
            change(&d)
            days[key] = d
        }
        func key(_ date: Date) -> String { ExchangeFormat.dayKey(date, calendar: calendar) }
        for m in source.memories { at(key(m.date)) { $0.videos += 1; $0.videoBytes += fileBytes(m.filename) ?? 0 } }
        for s in source.sessions { at(key(s.startedAt)) { $0.sessions += 1 } }
        for c in source.checks { at(key(c.date)) { $0.results += 1 } }
        for a in source.abilities { at(key(a.date)) { $0.results += 1 } }
        for mark in stamps(source) { at(mark.day) { $0.stamps += 1 } }
        var planStamped = Set<String>()                                 // a plan's session stamped twice on a day counts once
        for p in source.planStamps where planStamped.insert("\(p.day)|\(p.planID)|\(p.session)").inserted { at(p.day) { $0.stamps += 1 } }
        return days.values.sorted { $0.day > $1.day }
    }

    /// The person's stamps, read from "yyyy-MM-dd|exercise id" (anything else is left out).
    static func stamps(_ source: ExchangeSource) -> [(day: String, exerciseID: String)] {
        source.doneMarks.compactMap { mark in
            let parts = mark.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, parts[0].count == 10, !parts[1].isEmpty else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
    }

    /// The days among `available` that fall in the last `count` calendar days, today included ("Last 7 days").
    static func recentDays(_ available: [ExchangeDaySummary], count: Int, today: Date, calendar: Calendar) -> Set<String> {
        let end = calendar.startOfDay(for: today)
        guard count > 0, let first = calendar.date(byAdding: .day, value: -(count - 1), to: end) else { return [] }
        var out = Set<String>()
        for d in available where d.date >= first && d.date <= end { out.insert(d.day) }
        return out
    }

    /// What the folder would hold with these choices: how many videos, and how many bytes of files (the videos and
    /// the pose data that were asked for). The diary itself is small and not counted.
    static func estimate(_ source: ExchangeSource, _ options: ExchangeOptions, calendar: Calendar, fileBytes: (String) -> Int64?) -> (videos: Int, files: Int, bytes: Int64) {
        let copies = copies(source, options, calendar: calendar) { fileBytes($0) != nil }
        var bytes = Int64(0)
        for c in copies { bytes += fileBytes(c.source) ?? 0 }
        return (videos(source, options, calendar: calendar).count, copies.count, bytes)
    }

    // MARK: the diary

    /// The videos of the chosen days that leave the phone: all of them, but a test's video only with the results.
    static func videos(_ source: ExchangeSource, _ options: ExchangeOptions, calendar: Calendar) -> [Memory] {
        source.memories
            .filter { options.days.contains(ExchangeFormat.dayKey($0.date, calendar: calendar)) }
            .filter { options.results || $0.checkID == nil }
            .sorted { (a: Memory, b: Memory) -> Bool in
                if a.date != b.date { return a.date < b.date }
                return a.id.uuidString < b.id.uuidString
            }
    }

    /// The pose data of a video that is finished and in place: the tracks, the hand points, the stored summaries.
    /// Never a checkpoint (`….partial`) and never the legacy JSON of version 1.0.
    static func analysisFiles(_ id: UUID) -> [String] {
        [PoseFiles.processed(id), PoseFiles.raw(id), PoseFiles.hmr(id), PoseFiles.hands(id), PoseFiles.motor(id), PoseFiles.review(id)]
    }

    static func videoPath(_ m: Memory) -> String {
        let ext = (m.filename as NSString).pathExtension.lowercased()
        return "\(ExchangeFormat.videosFolder)/\(m.id.uuidString).\(ext.isEmpty ? "mov" : ext)"
    }

    static func analysisPath(_ name: String) -> String { "\(ExchangeFormat.analysisFolder)/\(name)" }

    /// The files to copy, in the order they are written: each video, then its pose data. `exists`: whether a file
    /// is in the app's data folder — a video whose file is gone is listed in the diary without one.
    static func copies(_ source: ExchangeSource, _ options: ExchangeOptions, calendar: Calendar, exists: (String) -> Bool) -> [ExchangeCopy] {
        var out: [ExchangeCopy] = []
        for m in videos(source, options, calendar: calendar) {
            if options.videos, exists(m.filename) {
                out.append(ExchangeCopy(source: m.filename, path: videoPath(m), role: .video, memoryID: m.id))
            }
            if options.analysis, m.poseStorage != nil {
                for name in analysisFiles(m.id) where exists(name) {
                    out.append(ExchangeCopy(source: name, path: analysisPath(name), role: .analysis, memoryID: m.id))
                }
            }
        }
        return out
    }

    static func analysisState(_ m: Memory) -> ExchangeDiary.Analysis.State {
        if m.analysisError != nil { return .failed }
        guard m.poseStorage != nil else { return .none }
        return m.analysisStage == .complete ? .complete : .partial
    }

    /// The diary of the chosen days, oldest first. `copies`: the files that will be in the folder (from `copies`),
    /// so that the diary names exactly those.
    static func diary(_ source: ExchangeSource, _ options: ExchangeOptions, calendar: Calendar, copies: [ExchangeCopy]) -> ExchangeDiary {
        var videoFile: [UUID: String] = [:]
        var poseFiles: [UUID: [String]] = [:]
        for c in copies {
            if c.role == .video { videoFile[c.memoryID] = c.path }
            if c.role == .analysis { poseFiles[c.memoryID, default: []].append(c.path) }
        }
        let memories: [Memory] = videos(source, options, calendar: calendar)
        let marks = stamps(source)
        var usedExercises = Set<String>()
        var usedPlans = Set<String>()
        var days: [ExchangeDiary.Day] = []

        for day in options.days.sorted() {
            let stamped: [String] = marks.filter { $0.day == day }.map { $0.exerciseID }.sorted()
            var planMarks: [ExchangeDiary.PlanMark] = []
            for stamp in source.planStamps where stamp.day == day {
                let mark = ExchangeDiary.PlanMark(planID: stamp.planID, session: stamp.session)
                if !planMarks.contains(mark) { planMarks.append(mark) }
            }
            planMarks.sort { (a: ExchangeDiary.PlanMark, b: ExchangeDiary.PlanMark) -> Bool in
                if a.planID != b.planID { return a.planID < b.planID }
                return a.session < b.session
            }
            var sessions: [ExerciseSessionRecord] = source.sessions.filter { ExchangeFormat.dayKey($0.startedAt, calendar: calendar) == day }
            sessions.sort { (a: ExerciseSessionRecord, b: ExerciseSessionRecord) -> Bool in
                if a.startedAt != b.startedAt { return a.startedAt < b.startedAt }
                return a.id.uuidString < b.id.uuidString
            }
            var videos: [ExchangeDiary.Video] = []
            for m in memories where ExchangeFormat.dayKey(m.date, calendar: calendar) == day {
                videos.append(video(m, file: videoFile[m.id], poseFiles: poseFiles[m.id] ?? []))
            }
            var checks: [CheckRecord] = []
            var abilities: [AbilityEntry] = []
            if options.results {
                checks = source.checks.filter { ExchangeFormat.dayKey($0.date, calendar: calendar) == day }
                checks.sort { (a: CheckRecord, b: CheckRecord) -> Bool in
                    if a.date != b.date { return a.date < b.date }
                    return a.id.uuidString < b.id.uuidString
                }
                abilities = source.abilities.filter { ExchangeFormat.dayKey($0.date, calendar: calendar) == day }
                abilities.sort { (a: AbilityEntry, b: AbilityEntry) -> Bool in
                    if a.date != b.date { return a.date < b.date }
                    return a.id.uuidString < b.id.uuidString
                }
            }
            usedExercises.formUnion(stamped)
            for v in videos {
                if let e = v.exerciseID { usedExercises.insert(e) }
                if let p = v.planID { usedPlans.insert(p) }
            }
            for s in sessions {
                for item in s.items { usedExercises.insert(item.exerciseID) }
                for attempt in s.attempts { usedExercises.insert(attempt.exerciseID) }
                if let p = s.plan?.planID { usedPlans.insert(p) }
            }
            for mark in planMarks { usedPlans.insert(mark.planID) }
            days.append(ExchangeDiary.Day(date: day, stamps: stamped, planMarks: planMarks, sessions: sessions, videos: videos,
                                          checks: checks, abilities: abilities))
        }
        // A plan's name: the library's or the person's own as it is now; else the name a session recorded with it.
        var planNames: [String: String] = [:]
        for id in usedPlans {
            if let name = source.planNames[id] { planNames[id] = name; continue }
            var recorded: String?
            for d in days {
                for s in d.sessions where s.plan?.planID == id { recorded = recorded ?? s.plan?.planName }
            }
            for m in memories where m.exercise?.plan?.planID == id { recorded = recorded ?? m.exercise?.plan?.planName }
            if let recorded { planNames[id] = recorded }
        }
        var exerciseNames: [String: [String: String]] = [:]
        for id in usedExercises {
            if let names = source.exerciseNames[id] { exerciseNames[id] = names }
        }
        return ExchangeDiary(days: days, names: ExchangeDiary.Names(exercises: exerciseNames, plans: planNames))
    }

    /// A video as the diary lists it.
    static func video(_ m: Memory, file: String?, poseFiles: [String]) -> ExchangeDiary.Video {
        var kind = ExchangeDiary.Video.Kind.other
        if m.exercise != nil { kind = .exercise } else if m.checkID != nil { kind = .check }
        let analysis = ExchangeDiary.Analysis(state: analysisState(m), estimator: m.poseEstimator, files: poseFiles)
        return ExchangeDiary.Video(id: m.id, file: file, recordedAt: m.date, durationSeconds: m.duration, kind: kind,
                                   exerciseID: m.exercise?.exerciseID, sessionID: m.exercise?.sessionID,
                                   planID: m.exercise?.plan?.planID, checkID: m.checkID, analysis: analysis, memory: m)
    }

    static func counts(_ diary: ExchangeDiary, copies: [ExchangeCopy]) -> ExchangeManifest.Counts {
        ExchangeManifest.Counts(days: diary.days.count, sessions: diary.days.reduce(0) { $0 + $1.sessions.count },
                                videos: diary.days.reduce(0) { $0 + $1.videos.count },
                                videoFiles: copies.filter { $0.role == .video }.count,
                                results: diary.days.reduce(0) { $0 + $1.checks.count + $1.abilities.count },
                                stamps: diary.days.reduce(0) { $0 + $1.stamps.count + $1.planMarks.count })
    }

    /// For whoever finds the folder. English: it travels between devices and people.
    static func readme(_ manifest: ExchangeManifest) -> String {
        """
        MoveYears · 常动 — exchange folder (\(manifest.format))

        Made on \(ExchangeFormat.string(from: manifest.createdAt)) by \(manifest.app.name) \(manifest.app.version) (\(manifest.app.platform)).
        Days: \(manifest.days.joined(separator: ", ")) (\(manifest.timeZone)).

        This folder holds a part of one person's MoveYears records, copied out of the app because that person asked:
          manifest.json   what is here: every file with its size and SHA-256
          diary.json      the days: what was marked as done, the recorded sessions, the videos, the tests
          person.json     the profile (name, date of birth, height) — only if it was asked for
          videos/         the videos as recorded — only if they were asked for
          analysis/       the movement data MoveYears had already worked out from them — only if it was asked for

        It is personal: videos of a person, and records about their health. Keep it where you would keep those,
        and delete it when it has been read.

        The format is described in EXCHANGE_FORMAT.md of the MoveYears source code. Nothing here is a diagnosis.
        """
    }
}
