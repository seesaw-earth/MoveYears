// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The recorded exercise's recorder (Pose Control and 3D Exercise plan §8): one video file per exercise block,
// started and ended by the session, through the camera's movie output. Foundation only: the camera's callbacks come
// in as events, the work to do goes out as effects, so the rules are checked without a camera
// (Checks/linux/recorder_main.swift).
//
//   off → ready (camera running) → starting (file asked for) → recording (the camera confirmed it) → stopping
//   → back to ready; the file then goes validating → committing → saved, or kept (a part) / failed.
//
// - The start cue waits for the camera: `.report(.recording)` comes only from the camera's own "recording started"
//   callback. If it does not come within `startTimeout`, the block is given up (`.didNotStart`) and the person is
//   told; the exercise is never shown as recorded when it was not.
// - A stop asked for before the camera confirmed the start is remembered and applied as soon as it does.
// - Every callback names its file (the segment's ID): a late callback of an earlier file never ends, renames or
//   saves the current one; a file that starts after it was given up is ended at once and kept as a part.
// - Stopping is idempotent; a finished file is validated (a readable video track, a duration) and committed once.
// - `busy` until every file is saved or failed: the camera is not stopped before its file is finished.
// - A file that reaches its longest length is ended by the camera; while the exercise still runs the session starts
//   the next segment (`.split`), and the gap between the two is recorded by their start and end times.
// - A file is started a little before the movement (with the start countdown, or near the end of a rest in a continuous
//   session), so the camera's start is never waited for in silence. If the movement then does not begin — the person
//   paused, ended, or asked for more rest — the finished file holds no exercise: the session discards it (`discard`)
//   instead of saving a video of nothing.

import Foundation

enum RecorderEffect: Equatable, Sendable {
    /// Start recording to `ExerciseSessionStore.videoName(id)`.
    case beginFile(UUID)
    /// Stop recording that file.
    case endFile(UUID)
    /// Check the finished file.
    case validate(UUID)
    /// Register the file in the album and its record (LocalStore.registerRecording).
    case commit(UUID)
    case report(RecorderNotice)
}

/// What the person is told (the TV's recording line, the phone).
enum RecorderNotice: Equatable, Sendable {
    /// Recording: the start cue may come now.
    case recording(UUID)
    case saving(UUID)
    case saved(UUID)
    /// The camera did not start recording.
    case didNotStart(UUID)
    case failed(UUID)
    /// The file reached its longest length while the exercise still runs.
    case split(UUID)
    /// The file held no exercise and is not kept (the session removes it).
    case discarded(UUID)
}

struct ExerciseRecorder: Sendable {
    enum Capture: Equatable, Sendable {
        case off
        case ready
        case starting(UUID, since: Double)
        case recording(UUID)
        case stopping(UUID)
    }

    enum Stage: String, Equatable, Sendable {
        case starting, recording, stopping, validating, committing, saved, failed, discarded
    }

    struct Segment: Equatable, Sendable {
        var stage: Stage
        var startHost: Double?
        var exact = false
        var end: SegmentEnd?
    }

    private(set) var capture: Capture = .off
    private(set) var segments: [UUID: Segment] = [:]
    /// Seconds to wait for the camera's "recording started" before giving the block up.
    var startTimeout = 3.0
    private var stopWanted: SegmentEnd?

    /// A file is still being started, written, checked or saved: the camera must keep running.
    var busy: Bool {
        if case .off = capture {} else if case .ready = capture {} else { return true }
        return segments.values.contains { [.starting, .recording, .stopping, .validating, .committing].contains($0.stage) }
    }

    var current: UUID? {
        switch capture {
        case .starting(let id, _), .recording(let id), .stopping(let id): return id
        default: return nil
        }
    }

    var isRecording: Bool { if case .recording = capture { return true } else { return false } }

    // MARK: the camera

    mutating func cameraReady() {
        if case .off = capture { capture = .ready }
    }

    /// The camera stopped (the session ended, an interruption): its file, if any, ends as interrupted.
    mutating func cameraStopped() -> [RecorderEffect] {
        var out: [RecorderEffect] = []
        if let id = current {
            if segments[id]?.end == nil { segments[id]?.end = .interrupted }
            if segments[id]?.stage == .recording || segments[id]?.stage == .starting { segments[id]?.stage = .stopping }
            out.append(.endFile(id))
        }
        stopWanted = nil
        capture = .off
        return out
    }

    // MARK: the session

    /// Start a new file. Nothing (and no start cue) unless the camera runs and no file is under way.
    mutating func start(_ id: UUID, now: Double) -> [RecorderEffect] {
        guard case .ready = capture, segments[id] == nil else { return [] }
        capture = .starting(id, since: now)
        segments[id] = Segment(stage: .starting)
        stopWanted = nil
        return [.beginFile(id)]
    }

    /// End the file under way (idempotent). Before the camera confirmed the start, the stop waits for it.
    mutating func stop(_ reason: SegmentEnd) -> [RecorderEffect] {
        switch capture {
        case .recording(let id):
            capture = .stopping(id)
            if segments[id]?.end == nil { segments[id]?.end = reason }
            segments[id]?.stage = .stopping
            return [.endFile(id)]
        case .starting:
            if stopWanted == nil { stopWanted = reason }
            return []
        default:
            return []
        }
    }

    /// Give up a start the camera has not confirmed in time.
    mutating func tick(now: Double) -> [RecorderEffect] {
        guard case .starting(let id, let since) = capture, now - since > startTimeout else { return [] }
        capture = .ready
        stopWanted = nil
        segments[id]?.end = .didNotStart
        segments[id]?.stage = .failed
        return [.endFile(id), .report(.didNotStart(id))]
    }

    // MARK: the camera's callbacks

    /// "Recording started" for file `id`, with the host time of its first frame (`exact`) or of the callback.
    mutating func started(_ id: UUID, host: Double, exact: Bool) -> [RecorderEffect] {
        guard var seg = segments[id] else { return [.endFile(id)] }           // not ours: end it
        if seg.startHost == nil || exact { seg.startHost = host; seg.exact = exact }
        guard case .starting(let cur, _) = capture, cur == id else {
            segments[id] = seg
            // Started after it was given up, or a repeated callback: a file nobody waits for is ended at once.
            if seg.stage == .failed {
                seg.stage = .stopping
                segments[id] = seg
                return [.endFile(id)]
            }
            return []
        }
        seg.stage = .recording
        segments[id] = seg
        capture = .recording(id)
        if let wanted = stopWanted {
            stopWanted = nil
            return [.report(.recording(id))] + stop(wanted)
        }
        return [.report(.recording(id))]
    }

    /// File `id` is finished (by a stop, by its longest length, or by an interruption). `reachedMax`: the camera ended
    /// it at its longest length.
    mutating func finished(_ id: UUID, reachedMax: Bool) -> [RecorderEffect] {
        guard var seg = segments[id], [.starting, .recording, .stopping, .failed].contains(seg.stage) else { return [] }
        var out: [RecorderEffect] = []
        let wasCurrent = current == id
        if seg.end == nil { seg.end = reachedMax ? .split : .interrupted }
        if seg.stage == .starting { seg.end = .didNotStart }
        seg.stage = .validating
        segments[id] = seg
        if wasCurrent {
            capture = .ready
            stopWanted = nil
        }
        out.append(.validate(id))
        if reachedMax, wasCurrent { out.append(.report(.split(id))) }
        return out
    }

    /// The finished file holds no exercise (nothing of it was labelled as movement): it is not checked, not saved and
    /// not reported as a failure. Only a finished file can be discarded; the session then removes it.
    mutating func discard(_ id: UUID) -> [RecorderEffect] {
        guard segments[id]?.stage == .validating else { return [] }
        segments[id]?.stage = .discarded
        return [.report(.discarded(id))]
    }

    /// The finished file was checked: readable, with a video track and a duration — or not.
    mutating func validated(_ id: UUID, ok: Bool) -> [RecorderEffect] {
        guard segments[id]?.stage == .validating else { return [] }
        if ok {
            segments[id]?.stage = .committing
            return [.commit(id), .report(.saving(id))]
        }
        segments[id]?.stage = .failed
        if segments[id]?.end == nil || segments[id]?.end == .completed { segments[id]?.end = .failed }
        return [.report(.failed(id))]
    }

    /// The file is in the album (or could not be put there: it stays on disk and is found again at the next launch).
    mutating func committed(_ id: UUID, ok: Bool) -> [RecorderEffect] {
        guard segments[id]?.stage == .committing else { return [] }
        segments[id]?.stage = ok ? .saved : .failed
        return [.report(ok ? .saved(id) : .failed(id))]
    }
}
