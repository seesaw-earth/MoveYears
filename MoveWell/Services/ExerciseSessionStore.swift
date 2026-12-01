// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Where the recorded exercise's records live (Models/ExerciseRecord.swift): one JSON file per session beside the
// album (`exercise-session-<id>.json`), written atomically, and the segment videos named after their IDs
// (`exercise-<segment ID>.mov`), so that a video found after a crash finds its session again
// (LocalStore.recoverRecordings). The launch cleanup never removes either: neither name starts with a memory's ID.

import Foundation

/// Files of the exercise records (beside the album, never inside it).
enum ExerciseSessionStore {
    static let prefix = "exercise-session-"
    /// A recorded segment's video: `exercise-<segment ID>.mov`, so that a file found after a crash finds its record.
    static let videoPrefix = "exercise-"

    static func fileName(_ id: UUID) -> String { "\(prefix)\(id.uuidString).json" }
    static func videoName(_ segment: UUID) -> String { "\(videoPrefix)\(segment.uuidString).mov" }

    /// The segment ID in a recorded exercise video's name.
    static func segmentID(fromVideo name: String) -> UUID? {
        guard name.hasPrefix(videoPrefix), name.hasSuffix(".mov") else { return nil }
        return UUID(uuidString: String(name.dropFirst(videoPrefix.count).dropLast(4)))
    }

    static func save(_ r: ExerciseSessionRecord) throws {
        try LocalFiles.write(r, to: fileName(r.id))
    }

    static func load(_ id: UUID) -> ExerciseSessionRecord? {
        guard let data = try? Data(contentsOf: LocalFiles.url(fileName(id))) else { return nil }
        return try? LocalFiles.jsonDecoder().decode(ExerciseSessionRecord.self, from: data)
    }

    /// Every record on this device (unreadable ones are left alone, never deleted).
    static func all() -> [ExerciseSessionRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: LocalFiles.root.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }.sorted().compactMap { name in
            guard let data = try? Data(contentsOf: LocalFiles.url(name)) else { return nil }
            return try? LocalFiles.jsonDecoder().decode(ExerciseSessionRecord.self, from: data)
        }
    }

    /// The record and link of a segment, found by its video's ID (recovery after a crash).
    static func link(forSegment id: UUID) -> ExerciseLink? {
        for r in all() { if let l = r.link(for: id) { return l } }
        return nil
    }
}
