// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Working stand-ins for what the recorded exercise's session reaches outside itself, for Checks/linux/session-sim.sh:
// a camera that starts and finishes "video" files after a delay (or refuses, or never confirms), the live pose's
// types, the setup check, the voice (it keeps what was said), the store (it keeps what was registered) and the files'
// folder. Same names, types and labels as the app's own declarations. The session itself, Follow Along, the recorder
// and the hand control are the app's real code.
import Foundation
import Combine
import AVFoundation
import UIKit

/// Features/Checks/VoiceGuide.swift
@MainActor final class VoiceGuide {
    static var said: [String] = []
    var respectsSetting = true
    func say(_ text: String, slow: Bool = true, onStart: (() -> Void)? = nil, onFinish: (() -> Void)? = nil) {
        Self.said.append(text)
        onStart?()
        onFinish?()
    }
    func stop() {}
}

/// QuartzCore.
typealias CFTimeInterval = Double
func CACurrentMediaTime() -> CFTimeInterval { ProcessInfo.processInfo.systemUptime }

/// Live/TVDisplay.swift (what the session reads of it).
@MainActor final class TVDisplay {
    static let shared = TVDisplay()
    var connected = false
}

/// Live/LivePose.swift, Live/LivePipeline.swift
struct LiveKeypoint: Equatable, Sendable {
    var x: Float
    var y: Float
    var c: Float
    var isVisible: Bool { c >= 0.3 }
}
struct LivePose: Equatable, Sendable {
    var keypoints: [LiveKeypoint]
    subscript(_ i: Int) -> LiveKeypoint { keypoints[i] }
}
enum LJ {
    static let nose = 0, lShoulder = 5, rShoulder = 6, lElbow = 7, rElbow = 8, lWrist = 9, rWrist = 10
    static let lHip = 11, rHip = 12, lKnee = 13, rKnee = 14, lAnkle = 15, rAnkle = 16
    static let count = 17
}
struct LivePicture: @unchecked Sendable {}
struct LiveResult: Sendable {
    var hostTime: Double
    var pose: LivePose?
    var aspect: Double
    var people: Int
    var picture: LivePicture?
    var subject: Int? = nil
}
final class LivePipeline: @unchecked Sendable {
    var rate = 15.0
    var wantsPicture = true
    var onResult: (@MainActor (LiveResult) -> Void)?
    func resetSubject() {}
    /// The host clock: here the same clock as Follow Along's (ProcessInfo.systemUptime).
    static var hostNow: Double { ProcessInfo.processInfo.systemUptime }
}

/// Live/SetupCheck.swift: here a person in the picture is a good setup.
enum SetupNeed: Sendable { case wholeBody, upperBody, hands, walking }
struct SetupIssue: Identifiable, Equatable {
    enum Kind: Int, CaseIterable, Hashable {
        case noPerson, phoneFlat, turnPhone, dark, backlight, tooClose, feetCut, headCut, tooFar, offCenter, tilted, leaning
    }
    let kind: Kind
    let title: String
    let advice: String
    let icon: String
    let severity: Int
    var id: Int { kind.rawValue }
}
struct SetupReport: Equatable {
    var issues: [SetupIssue] = []
    var personFound = false
    var top: SetupIssue? { issues.first }
    var isGood: Bool { personFound }
}
@MainActor final class SetupMonitor {
    private(set) var report = SetupReport()
    func update(_ result: LiveResult, fieldOfView: Double?, need: SetupNeed, heightM: Double, facing: CameraFacing = .back, now: CFTimeInterval) {
        report.personFound = result.pose != nil
    }
    func stop() {}
}

/// Services/CameraController.swift: a camera whose files are small text files, with the real controller's order of
/// things. `startDelay` seconds after a file is asked for it says the file started — the callback first, its own
/// `recording` flag after it — or, with `startFails`, that it finished without success. A stop is taken only once the
/// file has started (as `movie.isRecording`); `stopDelay` later the file is written and reported finished, again the
/// callback before the flags, so the camera is not free for the next file inside the callback. `fileLimit`: a file
/// ends by itself at that length (the longest file). `refuses`: it does not take a file at all.
struct CaptureSteadiness: Codable, Hashable, Sendable {}
enum CameraFileEvent: Sendable {
    case started(URL, host: Double, exact: Bool)
    case finished(URL, success: Bool, reachedMax: Bool)
}
final class CameraController: ObservableObject, @unchecked Sendable {
    @Published var running = false
    @Published var recording = false
    @Published var preparing = false
    @Published var denied = false
    @Published var error: String?
    var landscape = false
    var frameRate = 30
    var live: LivePipeline?
    var listensForBeep = false
    var maxRecordingSeconds = 180.0
    var extraFreeBytes: Int64 = 0
    var onFile: (@MainActor (CameraFileEvent) -> Void)?
    private(set) var fieldOfView: Double? = 70
    var facing: CameraFacing = .back
    private(set) var lens: CaptureLens?
    private(set) var lastSteadiness: CaptureSteadiness?

    // The simulation's controls and what it saw.
    var startDelay = 0.4
    var stopDelay = 0.15
    var startFails = false
    var refuses = false
    var fileLimit: Double?
    struct File { var name: String; var asked: Double; var started: Double?; var stopAsked: Double?; var finished: Double?; var reachedMax = false }
    private(set) var files: [File] = []
    private(set) var refused = 0
    private var current: Int?
    /// AVCaptureMovieFileOutput.isRecording.
    private var movieRecording = false

    func start() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            self.running = true
        }
    }
    func stopSession() { stopRecording(); running = false }

    @discardableResult func beginRecording(fileName: String? = nil) -> Bool {
        guard running, !recording, !preparing, !refuses, let fileName else { refused += 1; return false }
        files.append(File(name: fileName, asked: LivePipeline.hostNow))
        let i = files.count - 1
        current = i
        preparing = true
        let delay = startDelay, fails = startFails, limit = fileLimit
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            guard self.current == i else { return }
            let url = LocalFiles.url(fileName)
            if fails {
                self.current = nil
                self.files[i].finished = LivePipeline.hostNow
                self.onFile?(.finished(url, success: false, reachedMax: false))
                self.recording = false
                self.preparing = false
                return
            }
            let now = LivePipeline.hostNow
            self.files[i].started = now
            self.movieRecording = true
            self.onFile?(.started(url, host: now, exact: true))
            self.preparing = false
            self.recording = true
            if let limit {
                try? await Task.sleep(nanoseconds: UInt64(limit * 1e9))
                if self.current == i, self.files[i].stopAsked == nil { self.finish(i, reachedMax: true) }
            }
        }
        return true
    }

    func stopRecording() {
        guard movieRecording, let i = current, files[i].stopAsked == nil else { return }
        files[i].stopAsked = LivePipeline.hostNow
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(self.stopDelay * 1e9))
            if self.current == i { self.finish(i, reachedMax: false) }
        }
    }

    @MainActor private func finish(_ i: Int, reachedMax: Bool) {
        let now = LivePipeline.hostNow
        let url = LocalFiles.url(files[i].name)
        let seconds = files[i].started.map { now - $0 } ?? 0
        try? Data("sim-video:\(seconds)".utf8).write(to: url)
        files[i].finished = now
        files[i].reachedMax = reachedMax
        current = nil
        movieRecording = false
        onFile?(.finished(url, success: true, reachedMax: reachedMax))
        recording = false
        preparing = false
    }
}

/// Services/LocalStore.swift (what the recorded exercise reaches): it keeps what was registered.
enum RecordingContext: String, Codable, Sendable { case sitting, standing, other }
struct StandinPerson { var heightM: Double? }
struct StandinAlbum { var person: StandinPerson? }
@MainActor final class LocalStore: ObservableObject {
    static let shared = LocalStore()
    private(set) var album = StandinAlbum()
    private(set) var captureActive = false
    struct Registered { var id: UUID; var url: URL; var context: RecordingContext?; var exercise: ExerciseLink?; var title: String }
    private(set) var registered: [Registered] = []
    func setCaptureActive(_ active: Bool) { captureActive = active }
    @discardableResult
    func registerRecording(id: UUID, url: URL, recordedDate: Date? = nil, context: RecordingContext? = nil,
                           exercise: ExerciseLink?, steadiness: CaptureSteadiness? = nil, lens: CaptureLens? = nil,
                           title: String = "") async throws -> UUID {
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        registered.append(Registered(id: id, url: url, context: context, exercise: exercise, title: title))
        return id
    }
}

/// Services/LocalFiles.swift: a folder of the simulation's own.
enum LocalFiles {
    static let root: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("movewell-session-sim-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static func url(_ filename: String) -> URL { root.appendingPathComponent(filename) }
    static func write<T: Encodable>(_ value: T, to filename: String) throws {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        try e.encode(value).write(to: url(filename), options: .atomic)
    }
    static func jsonDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

/// Features/Exercise/ExerciseStageViews.swift (the screens' words; the session says one of them aloud).
@MainActor enum ExerciseStageWords {
    static func goodFraming(upperBody: Bool) -> String { upperBody ? "Good: head, shoulders and hands in the picture." : "Good: your whole body is in the picture." }
}
