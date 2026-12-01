// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The album index and every user action that changes it. The index lives in memory and is
// published immediately; album.json is written by `AlbumWriter` on a background queue (atomic,
// coalesced), so taps never wait for the disk. Heavy work (video analysis, pose files, the rule
// engine, file deletion) never runs on the main actor — see LocalStore+Analysis.swift.

import Foundation
import Combine
import AVFoundation
import UIKit
import ImageIO

/// Analysis progress lives in its own observable object so that 5 Hz progress updates only
/// re-render the views showing progress, not the whole album.
@MainActor final class AnalysisMonitor: ObservableObject {
    @Published private(set) var progress: [UUID: AnalysisProgress] = [:]
    /// Bumped when results become available (drives the "ready" haptic and banner).
    @Published private(set) var finished: Finished?
    /// The current batch (videos recorded or imported together); nil when there is none.
    @Published private(set) var batch: BatchProgress?

    struct Finished: Equatable {
        var id: UUID
        var stage: AnalysisStage
        var serial: Int
    }
    private var serial = 0

    func set(_ id: UUID, _ value: AnalysisProgress?) {
        if progress[id] != value { progress[id] = value }
    }

    func setPaused(_ paused: Bool) {
        for (id, var p) in progress where p.paused != paused {
            p.paused = paused
            progress[id] = p
        }
    }

    func setBatch(_ value: BatchProgress?) {
        if batch != value { batch = value }
    }

    func didFinish(_ id: UUID, stage: AnalysisStage) {
        serial += 1
        finished = Finished(id: id, stage: stage, serial: serial)
    }
}

@MainActor final class LocalStore: ObservableObject {
    static let shared = LocalStore()

    @Published private(set) var album = Album()
    @Published var error: String?
    @Published var analyzing: Set<UUID> = []          // set by the analysis queue (LocalStore+Analysis.swift)
    @Published private(set) var recoveryRequired = false
    /// Videos whose earlier analysis, kept during a re-analysis, could not be put back yet (a move that failed, a
    /// journal that cannot be used). Their kept files are left where they are; they are not analysed again until it
    /// is resolved — at the next launch, or when the person asks to analyse again (AnalysisSafekeeping).
    @Published var keptAnalysisProblems: Set<UUID> = []
    /// The camera is open or a video export is running; analysis is paused meanwhile.
    @Published private(set) var captureActive = false
    private var cameraActive = false
    private var exportActive = false

    let monitor = AnalysisMonitor()
    let analysisControl = AnalysisControl()
    /// The motor rule book (Motor/Resources/rules.json) describes infants and does not apply to adults, so the public
    /// MoveWell build does not run it; the engine stays as a library and runs in research builds (DisplayPolicy).
    let ruleBook: MotorRuleBook? = DisplayPolicy.showsMovementChecks ? MotorRuleBook.bundled : nil

    lazy var rulesFingerprint: String? = ruleBook?.fingerprint

    // Analysis queue state (used by LocalStore+Analysis.swift).
    var tasks: [UUID: Task<Void, Never>] = [:]
    var pendingIDs: [UUID] = []
    var currentJob: (id: UUID, step: AnalysisStep)?
    var attemptedSteps: Set<String> = []
    var detailRequested: Set<UUID> = []
    var userInitiated: Set<UUID> = []
    /// Videos are analysed as soon as they are saved. Off unless the person turns it on in Settings: a video then
    /// waits until it is asked for (Services/AnalysisRequests.swift; LocalStore.setAnalyseAutomatically).
    @Published var analyseAutomatically = UserDefaults.standard.bool(forKey: AnalysisRequests.automaticKey)
    /// The videos the person asked to analyse and has not seen finished (kept across launches, so an analysis iOS
    /// stopped carries on without being asked again).
    var analysisAsked: Set<UUID> = AnalysisRequests.loadAsked() {
        didSet { if analysisAsked != oldValue { AnalysisRequests.saveAsked(analysisAsked) } }
    }
    var motorCache: [UUID: MotorReport] = [:]
    var refreshing: Set<UUID> = []
    var backfilling = false
    var backfillingMeasures = false
    /// Arm examinations whose video estimate was made again this launch for the measures added later (backfillNeuroExtras).
    var neuroBackfilled: Set<UUID> = []
    /// The current batch: user-started videos since the queue was last idle (one progress, one Live Activity).
    var batch: [UUID] = []
    var batchFinished: Set<UUID> = []
    var batchRate: Double?
    var activeRelay: ProgressRelay?
    /// Set when background time ran out; analysis resumes when the app is active again.
    var analysisSuspended = false
    let background = BackgroundWork()
    var powerObserver: NSObjectProtocol?

    // What the person decides about background analysis (LocalStore+Background.swift).
    /// Analysis paused from the processing panel; kept across launches.
    @Published var analysisPausedByUser = UserDefaults.standard.bool(forKey: BackgroundPrefs.paused) {
        didSet { UserDefaults.standard.set(analysisPausedByUser, forKey: BackgroundPrefs.paused) }
    }
    /// Analyse only while the iPhone is charging; kept across launches.
    @Published var analyseOnlyWhileCharging = UserDefaults.standard.bool(forKey: BackgroundPrefs.chargingOnly) {
        didSet { UserDefaults.standard.set(analyseOnlyWhileCharging, forKey: BackgroundPrefs.chargingOnly) }
    }
    /// Charging or full (watched only while analysing only while charging).
    @Published var onExternalPower = true
    /// Test results whose video estimate arrived and has not been opened yet (record IDs; kept across launches).
    @Published var newVideoResults: Set<UUID> = BackgroundPrefs.loadNewResults() {
        didSet { BackgroundPrefs.saveNewResults(newVideoResults) }
    }
    /// The batch already announced as finished, or as paused by iOS (one notification each).
    var notifiedBatch: [UUID] = []
    var pausedNoticeBatch: [UUID] = []
    var batteryObserver: NSObjectProtocol?

    private var indexByID: [UUID: Int] = [:]
    private lazy var writer = AlbumWriter { error in
        Task { @MainActor in
            LocalStore.shared.error = tr("Changes could not be saved to storage yet; MoveYears keeps trying. %@", error.localizedDescription)
        }
    }

    init() {
        do {
            try LocalFiles.prepare()
            let file = LocalFiles.url("album.json")
            if FileManager.default.fileExists(atPath: file.path) {
                album = try Perf.measure("Album load") {
                    try LocalFiles.jsonDecoder().decode(Album.self, from: Data(contentsOf: file, options: .mappedIfSafe))
                }
                guard album.schemaVersion == 1 else { throw StoreError.unsupportedVersion }
            }
        } catch {
            recoveryRequired = true
            self.error = tr("Your album could not be opened. Existing files have been kept. %@", error.localizedDescription)
        }
        reindex()
        // Before any analysis can start: an earlier analysis kept during a re-analysis that the app did not finish.
        recoverKeptAnalyses()
        observePowerState()
        observeBattery()
    }

    enum StoreError: LocalizedError {
        case unsupportedVersion, recovery, invalidMoment, needsBirthday
        var errorDescription: String? {
            switch self {
            case .needsBirthday: return tr("Add a birth date in the profile to date videos by age.")
            case .unsupportedVersion: return tr("This album needs a newer version of the app.")
            case .recovery: return tr("The album needs to be recovered before saving.")
            case .invalidMoment: return tr("Choose a title and a clip within this video.")
            }
        }
    }

    // MARK: index

    /// Publishes the new index at once and hands it to the background writer.
    func commit(_ next: Album) throws {
        guard !recoveryRequired else { throw StoreError.recovery }
        album = next
        reindex()
        writer.submit(next)
    }

    /// Blocks until album.json is on disk. Called when the app moves to the background, and before anything that
    /// must not run ahead of the index (erasing a deleted recording's files, dropping a kept analysis). False if it
    /// could not be written (it is retried).
    @discardableResult
    func flushToDisk() -> Bool { writer.flushNow() }

    private func reindex() {
        indexByID = Dictionary(album.memories.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func memory(_ id: UUID) -> Memory? {
        guard let i = indexByID[id], i < album.memories.count, album.memories[i].id == id else {
            return album.memories.first { $0.id == id }
        }
        return album.memories[i]
    }

    func update(_ memory: Memory) throws {
        guard let index = indexByID[memory.id] ?? album.memories.firstIndex(where: { $0.id == memory.id }) else { return }
        guard album.memories[index] != memory else { return }
        var next = album
        next.memories[index] = memory
        try commit(next)
    }

    /// The parent's own "show this to the doctor" mark on a video.
    func setForDoctor(_ on: Bool, for id: UUID) {
        guard var m = memory(id), (m.forDoctor ?? false) != on else { return }
        m.forDoctor = on ? true : nil
        do { try update(m) } catch { self.error = error.localizedDescription }
    }

    func setPerson(_ person: Person) throws {
        let previous = album.person
        var next = album
        next.person = person
        // Dates given as an age ("about 3 months", from older albums) follow the birth date.
        if previous?.birthday != person.birthday {
            for i in next.memories.indices {
                guard let setting = next.memories[i].dateSetting, !(setting.isExact),
                      let d = setting.resolved(birthday: person.birthday) else { continue }
                Self.moveDate(of: next.memories[i].id, to: d, in: &next)
            }
        }
        try commit(next)
        if previous?.birthday != person.birthday { refreshAllObservations() }
    }

    // MARK: dates

    /// Sets the parent's own date for a video, or with nil goes back to the date found in the video.
    /// Moments from the video that carried its old date move with it; age-dependent observations
    /// are re-checked.
    func setDate(_ setting: DateSetting?, for id: UUID) throws {
        guard let m = memory(id) else { return }
        var next = album
        guard let i = next.memories.firstIndex(where: { $0.id == id }) else { return }
        // Keep the original date to go back to (older memories never stored it separately).
        if next.memories[i].capturedDate == nil { next.memories[i].capturedDate = m.date }
        let target: Date
        if let setting {
            guard let d = setting.resolved(birthday: album.person?.birthday) else { throw StoreError.needsBirthday }
            target = d
        } else {
            target = next.memories[i].capturedDate ?? m.date
        }
        next.memories[i].dateSetting = setting
        Self.moveDate(of: id, to: target, in: &next)
        guard next.memories[i] != m else { return }
        try commit(next)
        refreshAllObservations()
    }

    /// Moves a memory to `date`, with its moments that were on the memory's old day.
    private static func moveDate(of id: UUID, to date: Date, in album: inout Album) {
        guard let i = album.memories.firstIndex(where: { $0.id == id }) else { return }
        let old = album.memories[i].date
        album.memories[i].date = date
        guard old != date else { return }
        for k in album.moments.indices where album.moments[k].memoryID == id
            && Calendar.current.isDate(album.moments[k].date, inSameDayAs: old) {
            album.moments[k].date = date
        }
    }

    // MARK: pose data

    /// Whether smoothed pose data exists (from the album index — no disk access during rendering).
    func hasPoseTrack(_ id: UUID) -> Bool { memory(id)?.hasPoseData ?? false }

    /// The smoothed track for drawing (binary search by time); loaded off the main actor.
    func poseTrack(for id: UUID) async -> PoseTrack? {
        await Task.detached(priority: .userInitiated) { () -> PoseTrack? in
            guard let url = PoseStore.processedURL(for: id) else { return nil }
            return try? PoseStore.load(url)
        }.value
    }

    /// The review digest (made from the raw track the first time for older memories).
    func reviewDigest(for id: UUID) async -> ReviewDigest? {
        let aspect = memory(id)?.aspectRatio
        return await Task.detached(priority: .userInitiated) { AnalysisPipeline.digest(id: id, aspect: aspect) }.value
    }

    // MARK: recording & import

    /// `recordedDate` is the date found in the video (origin `.metadata` unless given); without one
    /// the file's creation date (the recording time) is used — or for imports with `origin: .unknown`,
    /// a placeholder until the parent sets the date.
    /// `steadiness` comes from the in-app camera; `forDoctor` marks a video recorded from
    /// "If something worries you".
    func saveRecording(url: URL, recordedDate: Date? = nil, origin: DateOrigin? = nil, context: RecordingContext? = nil,
                       userInitiated: Bool = true, steadiness: CaptureSteadiness? = nil, forDoctor: Bool = false,
                       lens: CaptureLens? = nil) async throws -> UUID {
        // Register the original immediately; thumbnail and analysis can be retried.
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let created: Date? = await Task.detached(priority: .utility) {
            try? LocalFiles.protect(url)
            return try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
        }.value
        let id = UUID()
        let origin = origin ?? (recordedDate != nil ? .metadata : .recorded)
        let date = recordedDate ?? (origin == .unknown ? Date() : created ?? Date())
        var memory = Memory(id: id, date: date, title: "",
                            duration: duration, filename: url.lastPathComponent)
        memory.capturedDate = date
        memory.dateOrigin = origin
        memory.contextTag = context
        memory.steadiness = steadiness
        memory.lens = lens
        if forDoctor { memory.forDoctor = true }
        var next = album
        next.memories.append(memory)
        try commit(next)
        makeThumbnail(id: id, url: url, duration: duration)
        analyzeWhenSaved(id, userInitiated: userInitiated)
        return id
    }

    /// A recorded exercise's video (Pose Control and 3D Exercise plan §8.3): registered under the ID its recorder gave
    /// it, once. Calling again with the same ID (a repeated callback, a retry after a crash) returns that memory and
    /// adds nothing. The video's analysis is fixed now — InstantHMR with today's configuration. It is queued only when
    /// analysis is automatic (the queue is paused while the session keeps the camera, so it then runs after the
    /// session); otherwise it waits until the person asks for the day or for this video.
    @discardableResult
    func registerRecording(id: UUID, url: URL, recordedDate: Date? = nil, context: RecordingContext? = nil,
                           exercise: ExerciseLink?, steadiness: CaptureSteadiness? = nil, lens: CaptureLens? = nil,
                           title: String = "") async throws -> UUID {
        if memory(id) != nil { return id }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        if memory(id) != nil { return id }                       // registered meanwhile
        try? LocalFiles.protect(url)
        let date = recordedDate ?? Date()
        // `title`: the exercise's name as the session showed it (a video found after a crash has none, and stays untitled).
        var memory = Memory(id: id, date: date, title: title, duration: duration, filename: url.lastPathComponent)
        memory.capturedDate = date
        memory.dateOrigin = .recorded
        memory.contextTag = context
        memory.steadiness = steadiness
        memory.lens = lens
        memory.exercise = exercise
        if exercise != nil { memory.analysisPin = Self.exercisePin() }
        var next = album
        next.memories.append(memory)
        try commit(next)
        makeThumbnail(id: id, url: url, duration: duration)
        analyzeWhenSaved(id, userInitiated: false)
        return id
    }

    /// The analysis a recorded exercise asks for: InstantHMR (3D) as configured now — never YOLO, whatever Settings
    /// say. Without the InstantHMR model in this build it is held, with the reason, until it can run.
    static func exercisePin(now: Date = Date()) -> PinnedAnalysis {
        let config = HMRConfig.current
        return PinnedAnalysis(purpose: .exerciseMovementReview, estimatorID: config.estimatorID, pinnedAt: now,
                              blocked: config.isRunnable ? nil : .modelUnavailable)
    }

    /// Poster frame right away, so the album shows the new video before analysis finishes.
    func makeThumbnail(id: UUID, url: URL, duration: Double) {
        Task(priority: .userInitiated) {
            guard let jpeg = await VideoAnalyzer.thumbnail(url: url, duration: duration) else { return }
            let name = "\(id).jpg"
            let ok: Bool = await Task.detached(priority: .utility) {
                (try? LocalFiles.write(jpeg, to: name)) != nil
            }.value
            guard ok, var current = memory(id) else { return }
            ThumbnailCache.shared.invalidate(name)
            current.thumbnail = name
            try? update(current)
        }
    }

    /// `recordedDate` is the capture date read from the video; nil marks the date as unknown.
    func importStagedVideo(from sourceURL: URL, recordedDate: Date? = nil, context: RecordingContext? = nil) async throws -> UUID {
        // The Photos Transferable has already copied the user-selected asset into
        // this app's temporary directory. Move that staging file into protected
        // album storage without touching the original item in Photos.
        let ext = sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension.lowercased()
        let destination = LocalFiles.url("imported-\(UUID().uuidString).\(ext)")
        do {
            try await Task.detached(priority: .userInitiated) {
                try LocalFiles.prepare()
                try FileManager.default.moveItem(at: sourceURL, to: destination)
                try LocalFiles.protect(destination)
            }.value
            return try await saveRecording(url: destination, recordedDate: recordedDate,
                                           origin: recordedDate == nil ? .unknown : .metadata, context: context)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    // MARK: moments & suggestions

    func addMoment(_ moment: Moment) async throws {
        guard let m = memory(moment.memoryID), !moment.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              moment.start.isFinite, moment.end.isFinite, moment.start >= 0,
              moment.end > moment.start, moment.end <= m.duration + 0.01 else { throw StoreError.invalidMoment }
        var saved = moment
        let filename = "moment-\(moment.id).jpg"
        let videoURL = LocalFiles.url(m.filename)
        let wrote: Bool = await Task.detached(priority: .userInitiated) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 240, height: 240)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
            guard let result = try? await generator.image(at: CMTime(seconds: moment.start, preferredTimescale: 600)),
                  let data = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.8) else { return false }
            return (try? LocalFiles.write(data, to: filename)) != nil
        }.value
        if wrote { saved.thumbnail = filename }
        guard memory(moment.memoryID) != nil else { throw StoreError.invalidMoment }
        var next = album
        next.moments.append(saved)
        try commit(next)
    }

    func confirmSuggestion(memoryID: UUID, suggestionID: UUID) async throws {
        guard let current = memory(memoryID),
              let suggestion = current.milestoneSuggestions?.first(where: { $0.id == suggestionID }),
              suggestion.status == .suggested else { return }
        let moment = Moment(memoryID: memoryID, title: suggestion.title, date: current.date,
                            start: suggestion.start, end: suggestion.end,
                            note: tr("Suggested by on-device pose analysis and saved after review."))
        try await addMoment(moment)
        guard var refreshed = memory(memoryID), var suggestions = refreshed.milestoneSuggestions,
              let index = suggestions.firstIndex(where: { $0.id == suggestionID }) else { return }
        suggestions[index].status = .confirmed
        suggestions[index].momentID = moment.id
        refreshed.milestoneSuggestions = suggestions
        try update(refreshed)
    }

    func dismissSuggestion(memoryID: UUID, suggestionID: UUID) throws {
        guard var current = memory(memoryID), var suggestions = current.milestoneSuggestions,
              let index = suggestions.firstIndex(where: { $0.id == suggestionID }) else { return }
        suggestions[index].status = .dismissed
        current.milestoneSuggestions = suggestions
        try update(current)
    }

    // MARK: deletion

    func deleteMoment(_ id: UUID) throws {
        let thumbnail = album.moments.first { $0.id == id }?.thumbnail
        var next = album
        next.moments.removeAll { $0.id == id }
        try commit(next)
        if let thumbnail {
            ThumbnailCache.shared.invalidate(thumbnail)
            Task.detached(priority: .utility) { LocalFiles.remove(thumbnail) }
        }
    }

    func deleteMemory(_ id: UUID) throws {
        guard let m = memory(id) else { return }
        tasks[id]?.cancel()
        pendingIDs.removeAll { $0 == id }
        analyzing.remove(id)
        detailRequested.remove(id)
        analysisAsked.remove(id)
        keptAnalysisProblems.remove(id)                 // its kept earlier analysis goes with it (below)
        motorCache[id] = nil
        monitor.set(id, nil)
        let momentImages = album.moments.filter { $0.memoryID == id }.compactMap(\.thumbnail)
        var next = album
        next.memories.removeAll { $0.id == id }
        next.moments.removeAll { $0.memoryID == id }
        // MoveWell: a test's standard result stays when its video is deleted; only the link and the video's
        // estimates go.
        if var checks = next.checks {
            for i in checks.indices where checks[i].memoryID == id {
                checks[i].memoryID = nil
                checks[i].video = nil
            }
            next.checks = checks
        }
        for i in (next.abilities ?? []).indices where next.abilities?[i].memoryID == id { next.abilities?[i].memoryID = nil }
        next.deletedFiles = (next.deletedFiles ?? []) + [m.filename]
        try commit(next)
        let names = [m.filename, m.thumbnail].compactMap { $0 } + PoseFiles.all(id) + momentImages
        names.forEach { ThumbnailCache.shared.invalidate($0) }
        let writer = self.writer
        let root = LocalFiles.root
        Task.detached(priority: .utility) {
            // Not before the album without this recording is on disk: a crash in between must not leave the album
            // pointing at erased files. If it cannot be written yet, the files stay (the writer keeps trying), and
            // the recording's name in deletedFiles has them erased at the next launch once it is.
            guard writer.flushNow() else { return }
            AnalysisSafekeeping.discard(id, root: root)
            var failed = false
            for name in names {
                let file = LocalFiles.url(name)
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                do { try FileManager.default.removeItem(at: file) } catch { failed = true }
            }
            if failed {
                await MainActor.run {
                    LocalStore.shared.error = tr("The memory was removed from the album, but a local file could not be erased. Cleanup will retry when the app reopens.")
                }
            }
        }
    }

    // MARK: recovery

    // Recover originals saved just before an app interruption, without duplicating
    // known recordings. This never overwrites a corrupt index.
    func recoverRecordings() async {
        guard !recoveryRequired else { return }
        let known = Set(album.memories.map(\.filename))
        let knownIDs = Set(album.memories.map(\.id.uuidString))
        let deleted = Set(album.deletedFiles ?? [])
        let momentImages = Set(album.moments.compactMap(\.thumbnail))
        let (orphans, erased): ([URL], Set<String>) = await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let files = (try? fm.contentsOfDirectory(at: LocalFiles.root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files where deleted.contains(file.lastPathComponent) { try? fm.removeItem(at: file) }
            // Derived data (pose tracks, observations, hand tracks, poster frames) of memories no longer in the album.
            let derived: Set<String> = [".raw.mgpose", ".mgpose", ".partial.mgpose", ".motor.json", ".review.json", ".poses.json", ".poses.raw.json", ".hmr3d", ".hmr3d.partial", ".hands", ".jpg"]
            for file in files {
                let name = file.lastPathComponent
                guard name.count > 36 else { continue }
                let prefix = String(name.prefix(36))
                guard UUID(uuidString: prefix) != nil, !knownIDs.contains(prefix), derived.contains(String(name.dropFirst(36))) else { continue }
                try? fm.removeItem(at: file)
            }
            // Pictures of moments no longer in the album (deleted just before the app closed). Not one written in the
            // last minute: a moment being added writes its picture before it is saved.
            let minuteAgo = Date().addingTimeInterval(-60)
            for file in files {
                let name = file.lastPathComponent
                guard name.hasPrefix("moment-"), name.hasSuffix(".jpg"), !momentImages.contains(name),
                      let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified < minuteAgo else { continue }
                try? fm.removeItem(at: file)
            }
            // Deleted recordings whose files are gone now: their names have done their job.
            let erased = Set(deleted.filter { !fm.fileExists(atPath: LocalFiles.url($0).path) })
            let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]
            let orphans = files.filter {
                videoExtensions.contains($0.pathExtension.lowercased()) && !known.contains($0.lastPathComponent) && !deleted.contains($0.lastPathComponent)
            }
            return (orphans, erased)
        }.value
        // Only names that were there before the scan: one added meanwhile (a deletion still erasing) stays.
        if !erased.isEmpty, let names = album.deletedFiles, names.contains(where: erased.contains) {
            var next = album
            next.deletedFiles = names.filter { !erased.contains($0) }
            try? commit(next)
        }
        for file in orphans {
            do {
                if let segment = ExerciseSessionStore.segmentID(fromVideo: file.lastPathComponent) {
                    // A recorded exercise's video saved just before the app closed: under its own ID, with its
                    // session and exercise if their record says so (registered once, whatever happens next).
                    try await registerRecording(id: segment, url: file, exercise: ExerciseSessionStore.link(forSegment: segment))
                } else {
                    _ = try await saveRecording(url: file, userInitiated: false)
                }
            }
            catch { self.error = tr("An interrupted recording could not be recovered; its file has been kept.") }
        }
    }

    /// Bytes used on this device by videos, pose tracks and images.
    func storageUsed() async -> Int64 {
        await Task.detached(priority: .utility) { LocalFiles.storageBytes() }.value
    }

    // MARK: camera

    /// While the camera is open, analysis pauses so recording stays smooth and cool.
    /// The camera is open: analysis waits so recording stays smooth.
    func setCaptureActive(_ active: Bool) {
        cameraActive = active
        applyForegroundPause()
    }

    /// A video export is running: analysis waits so the export (and the encoder) get the device.
    func setExportActive(_ active: Bool) {
        exportActive = active
        applyForegroundPause()
    }

    private func applyForegroundPause() {
        let active = cameraActive || exportActive
        guard captureActive != active else { return }
        captureActive = active
        analysisControl.setPaused(active)
        monitor.setPaused(active || analysisHeld)
        updateBatch()
    }
}
