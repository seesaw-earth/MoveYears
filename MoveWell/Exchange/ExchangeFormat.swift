// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exchange folder: several days of the training diary and their videos, written by the iPhone app for another
// MoveYears — the Mac version in preparation — to read. This file is the format: its names, its JSON and its dates.
// EXCHANGE_FORMAT.md is the same contract in words; Scripts/read-exchange.py reads and verifies a folder without any of
// this code, and Checks/linux runs it on a folder this code wrote.
//
//   MoveYears 2026-11-22 to 2026-11-29/
//     manifest.json      what the folder is and every other file in it, with its size and SHA-256 (written last:
//                        a folder without it is not complete)
//     diary.json         the chosen days: the person's stamps, the plan's sessions stamped, the recorded sessions,
//                        the videos, the tests and questionnaires
//     person.json        the profile (optional)
//     videos/<id>.mov    the videos as recorded (optional)
//     analysis/<id>.…    the pose data the iPhone already has for them (optional)
//     README.txt         what this is, for whoever finds the folder
//
// Foundation only, and nothing of the app but its stored models (Models/): the Mac version compiles this file as it
// is. Version 1 readers ignore keys they do not know and refuse another major version.

import Foundation

enum ExchangeFormat {
    /// The folder's format and major version. A reader refuses any other major.
    static let identifier = "moveyears.exchange/1"
    static let diaryIdentifier = "moveyears.exchange.diary/1"
    static let manifestName = "manifest.json"
    static let diaryName = "diary.json"
    static let personName = "person.json"
    static let readmeName = "README.txt"
    static let videosFolder = "videos"
    static let analysisFolder = "analysis"

    /// Whether a reader of version 1 can read a folder that says `format`.
    static func canRead(_ format: String) -> Bool { format == identifier }

    // MARK: days

    /// A day as the folder names it: "yyyy-MM-dd" in the calendar and time zone the export was made in (the
    /// manifest says which). The app's own stamps use the same form.
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The start of the day a key names (nil: not a day).
    static func date(ofDay key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        // Written back, it has to be the same text: "2026-2-3", "2026-13-40" and "+2026-11-28" are not days.
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              dayKey(date, calendar: calendar) == key else { return nil }
        return date
    }

    /// The folder's name: "MoveYears 2026-11-29", or "MoveYears 2026-11-22 to 2026-11-29" for several days. Plain
    /// ASCII, so it survives any way of sending it.
    static func folderName(days: [String]) -> String {
        let sorted = days.sorted()
        guard let first = sorted.first, let last = sorted.last else { return "MoveYears" }
        return first == last ? "MoveYears \(first)" : "MoveYears \(first) to \(last)"
    }

    // MARK: JSON

    /// Dates are ISO 8601 in UTC with milliseconds ("2026-11-28T14:03:22.125Z"); numbers that JSON cannot hold are
    /// the strings "inf", "-inf" and "nan", as in the app's own files; keys are sorted, so the same content gives the
    /// same bytes.
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        e.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ExchangeFormat.string(from: date))
        }
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = ExchangeFormat.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not an ISO 8601 date in UTC: \(text)"))
        }
        return d
    }

    /// A date as the folder writes it: "2026-11-28T14:03:22.125Z", UTC, rounded to the millisecond. Worked out with
    /// integers (the proleptic Gregorian calendar), so that every platform writes the same text for the same instant.
    static func string(from date: Date) -> String {
        let ms = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let day = floorDiv(ms, 86_400_000), inDay = ms - day * 86_400_000
        let (y, m, d) = civil(fromDays: day)
        let h = inDay / 3_600_000, min = inDay / 60_000 % 60, sec = inDay / 1000 % 60, milli = inDay % 1000
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", Int(y), Int(m), Int(d), Int(h), Int(min), Int(sec), Int(milli))
    }

    /// Reads "2026-11-28T14:03:22.125Z" or "2026-11-28T14:03:22Z" (one to nine digits of fraction); UTC only.
    static func date(from text: String) -> Date? {
        let u = Array(text.utf8)
        func digits(_ from: Int, _ count: Int) -> Int64? {
            guard from + count <= u.count else { return nil }
            var v: Int64 = 0
            for i in from..<(from + count) {
                guard u[i] >= 48, u[i] <= 57 else { return nil }
                v = v * 10 + Int64(u[i] - 48)
            }
            return v
        }
        func isChar(_ i: Int, _ c: Character) -> Bool { i < u.count && u[i] == c.asciiValue }
        guard u.count >= 20, let y = digits(0, 4), isChar(4, "-"), let m = digits(5, 2), isChar(7, "-"), let d = digits(8, 2), isChar(10, "T"),
              let h = digits(11, 2), isChar(13, ":"), let min = digits(14, 2), isChar(16, ":"), let sec = digits(17, 2),
              (1...12).contains(m), (1...31).contains(d), h < 24, min < 60, sec < 60 else { return nil }
        var fraction = 0.0
        var i = 19
        if isChar(i, ".") {
            i += 1
            let start = i
            var scale = 0.1
            while i < u.count, u[i] >= 48, u[i] <= 57 {
                fraction += Double(u[i] - 48) * scale
                scale /= 10
                i += 1
            }
            guard i > start, i - start <= 9 else { return nil }
        }
        guard isChar(i, "Z"), i == u.count - 1 else { return nil }
        let days = days(fromCivil: y, m, d)
        guard civil(fromDays: days) == (y, m, d) else { return nil }                    // 31 February is not a date
        return Date(timeIntervalSince1970: Double(days * 86_400 + h * 3600 + min * 60 + sec) + fraction)
    }

    private static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 { a >= 0 ? a / b : -((-a + b - 1) / b) }

    /// Days since 1970-01-01 → year, month, day (Howard Hinnant's civil_from_days).
    private static func civil(fromDays z0: Int64) -> (Int64, Int64, Int64) {
        let z = z0 + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// Year, month, day → days since 1970-01-01 (days_from_civil).
    private static func days(fromCivil y0: Int64, _ m: Int64, _ d: Int64) -> Int64 {
        let y = m <= 2 ? y0 - 1 : y0
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

// MARK: - manifest.json

struct ExchangeManifest: Codable, Equatable, Sendable {
    struct App: Codable, Equatable, Sendable {
        var name: String
        /// "1.0 (12)".
        var version: String
        /// "iOS", "macOS".
        var platform: String
    }

    /// What the person chose to put in.
    struct Contents: Codable, Equatable, Sendable {
        var videos: Bool
        var analysis: Bool
        var results: Bool
        var person: Bool
    }

    struct Counts: Codable, Equatable, Sendable {
        var days: Int
        var sessions: Int
        /// Videos the diary lists, and how many of their files are in the folder.
        var videos: Int
        var videoFiles: Int
        var results: Int
        var stamps: Int
    }

    struct File: Codable, Equatable, Sendable {
        enum Role: String, Codable, Sendable {
            case diary, person, readme, video, analysis
        }
        /// Relative to the folder, with "/" between its parts.
        var path: String
        var bytes: Int64
        /// Lowercase hexadecimal.
        var sha256: String
        var role: Role
        /// The video a file belongs to (its own file, or its pose data).
        var memoryID: UUID?
    }

    var format: String = ExchangeFormat.identifier
    /// This export, whenever it is read: importing the same folder twice can be told from importing two.
    var exportID: UUID
    var createdAt: Date
    var app: App
    /// The IANA name of the time zone the days were cut in ("America/New_York"), and its calendar ("gregorian").
    var timeZone: String
    var calendar: String
    /// The days asked for, oldest first ("yyyy-MM-dd").
    var days: [String]
    var contents: Contents
    var counts: Counts
    /// Every file of the folder but this one.
    var files: [File]
}

// MARK: - diary.json

struct ExchangeDiary: Codable, Equatable {
    /// A session of a plan the person stamped that day.
    struct PlanMark: Codable, Equatable, Hashable, Sendable {
        var planID: String
        /// The session's place in the plan, from 0.
        var session: Int
    }

    struct Analysis: Codable, Equatable, Sendable {
        enum State: String, Codable, Sendable {
            /// No pose data.
            case none
            /// The first pass only (about 15 frames per second).
            case partial
            case complete
            /// The iPhone's analysis failed.
            case failed
        }
        var state: State
        /// What made the pose data ("instanthmr-…", "yolo26l-pose…").
        var estimator: String?
        /// The pose data in this folder, if it was asked for (paths as in the manifest).
        var files: [String]
    }

    struct Video: Codable, Equatable {
        enum Kind: String, Codable, Sendable {
            /// A recorded exercise's segment.
            case exercise
            /// A test's video.
            case check
            case other
        }
        var id: UUID
        /// Its file in this folder (nil: the videos were not asked for).
        var file: String?
        var recordedAt: Date
        var durationSeconds: Double
        var kind: Kind
        var exerciseID: String?
        var sessionID: UUID?
        var planID: String?
        var checkID: UUID?
        var analysis: Analysis
        /// The album's entry for the video, as the iPhone stores it (Models/Memory.swift): everything else that is
        /// known of it — the lens, the steadiness, the measures already made.
        var memory: Memory
    }

    struct Day: Codable, Equatable {
        /// "yyyy-MM-dd".
        var date: String
        /// Exercises the person marked as done that day (the library's IDs). Kept for 60 days on the iPhone.
        var stamps: [String]
        var planMarks: [PlanMark]
        /// The recorded sessions begun that day, as stored (Models/ExerciseRecord.swift).
        var sessions: [ExerciseSessionRecord]
        var videos: [Video]
        /// Tests and questionnaires of that day, and the ability ladder's entries, as stored (Models/Checks.swift).
        var checks: [CheckRecord]
        var abilities: [AbilityEntry]
    }

    /// Names for the IDs the days use, so a reader need not have the same library: exercise ID → language → name
    /// ("en", "zh-Hans", "es"), and plan ID → name.
    struct Names: Codable, Equatable, Sendable {
        var exercises: [String: [String: String]]
        var plans: [String: String]
    }

    var format: String = ExchangeFormat.diaryIdentifier
    /// Oldest first.
    var days: [Day]
    var names: Names
}
