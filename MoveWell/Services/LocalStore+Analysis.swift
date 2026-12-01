// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The analysis queue. One job runs at a time; each job is one step for one memory:
//
//   migrate       v1.0 JSON pose files → binary tracks, plus observations from the stored 15 fps data
//   quick         ~15 fps pass → review, suggestions, posture checks (seconds after recording)
//   detail        every remaining frame at the video's own frame rate (resumable from checkpoints)
//   observations  re-run the rule engine on the stored track (context, age or rules changed)
//
// Progress is reported per video across both passes (0…1 of all its frames) and per batch
// (the videos the parent recorded or imported together), with time estimates for both.
//
// A new recording's quick pass pre-empts a running detail pass (which checkpoints and resumes
// later), so a fresh video never waits behind an older one. Steps never run on the main actor.
//
// Since "analysis when asked" (Services/AnalysisRequests.swift) a video's passes run only once the person has asked
// for it — one video, or a day's videos at once — unless "Analyse new videos automatically" is on. The gate is in
// one place, nextStep(for:): everything the queue does goes through it.

import Foundation
import UIKit
import ImageIO

enum AnalysisStep: String {
    /// hands: Apple Vision's hand points for the hand-movement test, after the body passes (Services/HandPass.swift).
    case migrate, quick, detail, hands, observations
    var showsProgress: Bool { self != .observations }
    /// The passes that read the video's frames: the ones that wait to be asked for when analysis is not automatic
    /// (AnalysisRequests.swift). A migration and the rule engine only rewrite data the app already has.
    var readsVideo: Bool {
        switch self {
        case .quick, .detail, .hands: return true
        case .migrate, .observations: return false
        }
    }
}

/// Converts frame counts reported on the analysis thread into whole-video progress (both passes)
/// with a time estimate.
final class ProgressRelay: @unchecked Sendable {
    let id: UUID
    let phase: AnalysisProgress.Phase
    /// Frames of this video already analysed before this pass.
    private let offset: Int
    /// All frames of this video (both passes).
    private let total: Int
    private let lock = NSLock()
    private var estimator = ThroughputEstimator()
    private var open = true

    init(id: UUID, phase: AnalysisProgress.Phase, offset: Int = 0, total: Int) {
        self.id = id
        self.phase = phase
        self.offset = offset
        self.total = total
    }

    var isOpen: Bool { lock.lock(); defer { lock.unlock() }; return open }
    func close() { lock.lock(); open = false; lock.unlock() }

    func report(done: Int, expected: Int) {
        lock.lock()
        guard open else { lock.unlock(); return }
        estimator.update(done: done, now: ProcessInfo.processInfo.systemUptime)
        let all = max(total, offset + max(expected, done))
        let remaining = estimator.remainingSeconds(remainingFrames: max(0, all - offset - done))
        let rate = estimator.framesPerSecond
        lock.unlock()
        let progress = AnalysisProgress(phase: phase, fraction: all > 0 ? min(1, Double(offset + done) / Double(all)) : 0,
                                        remainingSeconds: remaining, framesPerSecond: rate)
        Task { @MainActor [self] in
            guard self.isOpen else { return }
            LocalStore.shared.progressDidChange(self.id, progress)
        }
    }
}

extension LocalStore {
    // MARK: public entry points

    /// Queues whatever each memory still needs (launch, foreground, power or rule changes) — of what may run: with
    /// analysis when asked, the videos the person asked for and has not seen finished, and nothing else.
    func resumePending() {
        guard !recoveryRequired else { return }
        analysisSuspended = false
        if !analysisAsked.isEmpty { analysisAsked = analysisAsked.filter { memory($0) != nil } }   // deleted meanwhile
        for m in album.memories.sorted(by: { $0.date > $1.date }) where nextStep(for: m) != nil { enqueue(m.id) }
        startNextAnalysis()
    }

    /// A video that was just saved (recorded, imported, a recorded exercise's segment): analysed now when analysis
    /// is automatic; otherwise it waits to be asked for, and nothing is queued.
    func analyzeWhenSaved(_ id: UUID, userInitiated: Bool) {
        guard analyseAutomatically else { return }
        analyze(id, userInitiated: userInitiated, asked: false)
    }

    /// Explicit request (Analyse, Analyse this day, Retry, Analyse again). `asked`: the person asked for this video
    /// (false only for a video that automatic analysis queued by itself).
    func analyze(_ id: UUID, detail: Bool = false, userInitiated initiated: Bool = true, asked: Bool = true) {
        guard var m = memory(id) else { return }
        if asked { analysisAsked.insert(id) }
        if detail { detailRequested.insert(id) }
        if initiated {
            userInitiated.insert(id)
            joinBatch(id)
        }
        attemptedSteps = attemptedSteps.filter { !$0.hasPrefix(id.uuidString) }
        if m.analysisError != nil {
            m.analysisError = nil
            try? update(m)
        }
        analysisSuspended = false
        enqueue(id)
    }

    /// Kept for older call sites: every video now gets the full-rate pass automatically.
    func requestDetailedCheck(_ id: UUID) { analyze(id, detail: true) }

    /// Whether a memory can be analysed again now (anything but the job that is running for it).
    func canReanalyze(_ id: UUID) -> Bool { currentJob?.id != id }

    /// Videos analysed before InstantHMR became the engine are treated as new: their earlier (YOLO,
    /// Vision or v1.0) pose data is ignored and they are analysed again from scratch, automatically.
    /// So are videos analysed with an InstantHMR model this build does not contain (Small, Tiny or Nano
    /// in development builds): their later passes could not continue with the same model.
    /// Not after a re-analysis of this video failed and its earlier analysis was put back: that waits for the person.
    func needsEngineUpgrade(_ m: Memory) -> Bool {
        // A pinned analysis keeps its configuration whatever Settings choose later.
        guard m.analysisPin == nil else { return false }
        guard PoseEngine.current == .instantHMR, m.hasPoseData, m.reanalysisFailedAt == nil else { return false }
        guard let estimator = m.poseEstimator, PoseEngine.isInstantHMR(estimator) else { return true }
        return HMRConfig(estimatorID: estimator)?.isRunnable != true
    }

    /// Analyses the video again with the pose engine chosen in Settings. Its earlier pose data and observations are
    /// set aside, not deleted, until the new analysis is saved, and come back if it fails (keepEarlierAnalysis). The
    /// video, its notes, date and milestones are untouched.
    func reanalyze(_ id: UUID) {
        guard var m = memory(id), canReanalyze(id) else { return }
        if keptAnalysisProblems.contains(id) {
            // An earlier analysis still to be put back: that comes first (the person asking again is the retry).
            restoreEarlierAnalysis(id, failed: false)
            guard !keptAnalysisProblems.contains(id), let again = memory(id) else {
                error = tr("This video’s earlier analysis could not be put back yet, so it is not analysed again for now. Its files are kept; MoveYears tries again when it next opens.")
                return
            }
            m = again
        }
        if m.reanalysisFailedAt != nil || m.analysisError != nil {        // the person asks again
            m.reanalysisFailedAt = nil
            m.analysisError = nil
            try? update(m)
        }
        detailRequested.remove(id)
        guard keepEarlierAnalysis(id) else {
            error = keptAnalysisProblems.contains(id)
                ? tr("This video’s earlier analysis could not be put back yet, so it is not analysed again for now. Its files are kept; MoveYears tries again when it next opens.")
                : tr("This video could not be analysed again: its earlier analysis could not be kept safe first. Nothing was changed.")
            return
        }
        analyze(id)
    }

    // MARK: keeping the earlier analysis (Services/AnalysisSafekeeping.swift)

    /// What an analysis fills in: cleared when a video is analysed afresh, put back if that fails.
    private static func copyAnalysis(from old: Memory, to m: inout Memory) {
        m.report = old.report
        m.poseStorage = old.poseStorage
        m.poseEstimator = old.poseEstimator
        m.poseProcessing = old.poseProcessing
        m.analysisStage = old.analysisStage
        m.motor = old.motor
        m.kinematics = old.kinematics
        m.exerciseMeasures = old.exerciseMeasures
        m.detailDeferred = old.detailDeferred
        m.analysisGeneration = old.analysisGeneration
    }

    private static func clearAnalysis(_ m: inout Memory) {
        m.report = nil
        m.poseStorage = nil
        m.poseEstimator = nil
        m.poseProcessing = nil
        m.analysisStage = nil
        m.motor = nil
        m.kinematics = nil
        m.exerciseMeasures = nil
        m.detailDeferred = nil
        m.analysisGeneration = nil
    }

    /// What the album holds for a video now, for the kept-analysis rules (AnalysisSafekeeping.recovery).
    func currentAnalysis(_ m: Memory) -> AnalysisSafekeeping.CurrentAnalysis {
        let tracks = m.poseStorage != nil ? [PoseFiles.processed(m.id), PoseFiles.raw(m.id)]
                                          : [PoseFiles.legacyProcessed(m.id), PoseFiles.legacyRaw(m.id)]
        return .init(hasAnalysis: m.hasPoseData || m.poseEstimator != nil, generation: m.analysisGeneration,
                     artifactsPresent: tracks.contains(where: LocalFiles.exists))
    }

    /// Before a video is analysed afresh: its earlier analysis is set aside (files and album record) and its results
    /// cleared, so nothing of it is mixed into the new one, and a new analysis that fails or is interrupted can put it
    /// back. True only once the cleared album is on disk and the journal says so (staged). False otherwise, with the
    /// earlier analysis back in place — or, if even that could not be done, still kept aside and the video listed in
    /// keptAnalysisProblems (never deleted).
    func keepEarlierAnalysis(_ id: UUID) -> Bool {
        guard var m = memory(id) else { return false }
        let root = LocalFiles.root
        switch AnalysisSafekeeping.status(id, root: root) {
        case .invalid:
            keptAnalysisProblems.insert(id)                 // left alone: nothing is set aside over it
            return false
        case .valid(let kept):
            switch AnalysisSafekeeping.recovery(kept, current: currentAnalysis(m)) {
            case .keep: return true                         // kept already, no results since: a re-analysis to come
            case .discard: AnalysisSafekeeping.discard(id, root: root)      // superseded by a newer committed analysis
            case .restore:
                // An earlier rollback that did not finish: it finishes first (and must be durable) before anything new.
                guard restoreEarlierAnalysis(id, failed: false), !AnalysisSafekeeping.exists(id, root: root),
                      let again = memory(id) else { return false }
                m = again
            }
        case .none:
            if AnalysisSafekeeping.exists(id, root: root) {
                // A folder without a journal: dropped only if nothing is in it (recoverKeptAnalyses' rule).
                guard AnalysisSafekeeping.pending(root: root).first(where: { $0.id == id })?.empty == true else {
                    keptAnalysisProblems.insert(id)
                    return false
                }
                AnalysisSafekeeping.discard(id, root: root)
            }
        }
        let earlier = m
        let keeps = m.hasPoseData || m.poseEstimator != nil
        if keeps {
            guard let record = try? LocalFiles.jsonEncoder().encode(m) else { return false }
            do {
                try AnalysisSafekeeping.setAside(id, names: PoseFiles.all(id), record: record, generation: m.analysisGeneration, root: root)
            } catch AnalysisSafekeeping.SafekeepingError.rollbackIncomplete {
                keptAnalysisProblems.insert(id)             // some files are still aside, with their journal (staging)
                return false
            } catch {
                return false                                // nothing changed
            }
        } else {
            for name in PoseFiles.all(id) { LocalFiles.remove(name) }    // no results: only leftovers of an attempt
        }
        Self.clearAnalysis(&m)
        motorCache[id] = nil
        do {
            try update(m)
            // Staged only once the cleared album is on disk and the journal says so; otherwise it is undone now.
            if keeps {
                guard flushToDisk() else { throw CocoaError(.fileWriteUnknown) }
                try AnalysisSafekeeping.mark(id, .staged, root: root)
            }
        } catch {
            if keeps { abandonKeeping(id, earlier: earlier) }
            return false
        }
        return true
    }

    /// Setting aside could not be completed durably: the earlier analysis goes back at once — files, then its record —
    /// and the kept folder goes only once that is verified and on disk. If the files cannot go back, they stay aside
    /// with the journal (restoring) and the video is listed in keptAnalysisProblems.
    private func abandonKeeping(_ id: UUID, earlier: Memory) {
        let root = LocalFiles.root
        try? AnalysisSafekeeping.mark(id, .restoring, root: root)       // if this fails, staging also means put back
        do {
            try AnalysisSafekeeping.putBack(id, current: PoseFiles.all(id), root: root)
        } catch {
            keptAnalysisProblems.insert(id)
            return
        }
        if var m = memory(id) {
            Self.copyAnalysis(from: earlier, to: &m)
            try? update(m)                                  // fails only when the album needs recovery: then unchanged
        }
        motorCache[id] = nil
        if flushToDisk(), AnalysisSafekeeping.verifyRestored(id, root: root) { AnalysisSafekeeping.discard(id, root: root) }
    }

    /// The new analysis is saved: the earlier one goes, once the album with the new results is on disk.
    func dropEarlierAnalysis(_ id: UUID) {
        let root = LocalFiles.root
        guard AnalysisSafekeeping.exists(id, root: root) else { return }
        if flushToDisk() { AnalysisSafekeeping.discard(id, root: root) }
    }

    /// The earlier analysis back in place: its files, and its results in the album. `failed`: the new analysis
    /// failed (it is then not tried again by itself). True if it was put back; the kept folder goes only once the
    /// files are verified back and the album is on disk. False if it could not be: whatever is still aside stays, the
    /// journal says restoring, and the video is listed in keptAnalysisProblems.
    @discardableResult
    func restoreEarlierAnalysis(_ id: UUID, failed: Bool) -> Bool {
        let root = LocalFiles.root
        let journal: AnalysisSafekeeping.Journal
        switch AnalysisSafekeeping.status(id, root: root) {
        case .valid(let j): journal = j
        case .invalid:
            keptAnalysisProblems.insert(id)
            return false
        case .none:
            keptAnalysisProblems.remove(id)
            return false
        }
        guard var m = memory(id) else {
            AnalysisSafekeeping.discard(id, root: root)
            keptAnalysisProblems.remove(id)
            return false
        }
        // The record is read before any file moves: an unreadable one leaves everything where it is.
        guard let old = try? LocalFiles.jsonDecoder().decode(Memory.self, from: journal.record), old.id == id else {
            keptAnalysisProblems.insert(id)
            return false
        }
        do {
            try AnalysisSafekeeping.mark(id, .restoring, root: root)
            try AnalysisSafekeeping.putBack(id, current: PoseFiles.all(id), root: root)
            Self.copyAnalysis(from: old, to: &m)
            m.analysisError = nil
            if failed { m.reanalysisFailedAt = Date() }
            motorCache[id] = nil
            try update(m)
        } catch {
            keptAnalysisProblems.insert(id)                 // left as restoring: tried again at the next launch or ask
            return false
        }
        keptAnalysisProblems.remove(id)
        if flushToDisk(), AnalysisSafekeeping.verifyRestored(id, root: root) { AnalysisSafekeeping.discard(id, root: root) }
        return true
    }

    /// The person's Retry on a video whose kept earlier analysis could not be put back: try again now.
    func retryKeptAnalysis(_ id: UUID) {
        guard keptAnalysisProblems.contains(id) else { return }
        restoreEarlierAnalysis(id, failed: false)
        if keptAnalysisProblems.contains(id) {
            error = tr("This video’s earlier analysis could not be put back yet, so it is not analysed again for now. Its files are kept; MoveYears tries again when it next opens.")
        } else if let m = memory(id), m.poseStorage == nil, m.report == nil {
            analyze(id)
        }
    }

    /// At launch, before any analysis: every kept analysis is put back, kept or dropped, as its journal and the
    /// album say (AnalysisSafekeeping.recovery). A folder whose journal cannot be used is left alone (dropped only if it
    /// holds nothing else) and its video is not analysed again in this session.
    func recoverKeptAnalyses() {
        guard !recoveryRequired else { return }
        let root = LocalFiles.root
        for entry in AnalysisSafekeeping.pending(root: root) {
            switch entry.status {
            case .none, .invalid:
                if entry.empty { AnalysisSafekeeping.discard(entry.id, root: root) }     // nothing was set aside
                else if memory(entry.id) != nil { keptAnalysisProblems.insert(entry.id) }
            case .valid(let journal):
                let m = memory(entry.id)
                switch AnalysisSafekeeping.recovery(journal, current: m.map(currentAnalysis)) {
                case .discard: AnalysisSafekeeping.discard(entry.id, root: root)
                case .keep: break
                case .restore: restoreEarlierAnalysis(entry.id, failed: journal.state == .restoring)
                }
            }
        }
    }

    /// Videos whose pose data came from another engine (or settings) than the current choice.
    func memoriesNeedingReanalysis() -> [UUID] {
        let target = PoseEngine.preferredEstimatorID ?? YOLOPoseModelProvider.estimatorID
        return album.memories.filter { $0.analysisPin == nil && $0.poseEstimator != nil && $0.poseEstimator != target && canReanalyze($0.id) }.map(\.id)
    }

    /// Analyses all of them again with the current engine; returns how many were queued.
    @discardableResult
    func reanalyzeAll() -> Int { reanalyze(ids: memoriesNeedingReanalysis()) }

    /// Analyses the chosen videos again (the album's selection); returns how many were queued.
    @discardableResult
    func reanalyze(ids: [UUID]) -> Int {
        let ok = ids.filter { memory($0) != nil && canReanalyze($0) }
        for id in ok { reanalyze(id) }
        return ok.count
    }

    // MARK: analysis when asked (Services/AnalysisRequests.swift)

    /// Where a video's analysis stands, for the day's button and the card at the top of Records.
    func analysisState(of m: Memory) -> AnalysisCandidate.State {
        if keptAnalysisProblems.contains(m.id) { return .unavailable }
        if let pin = m.analysisPin, pin.blocked != nil, !Self.canRun(pin) { return .unavailable }
        if analyzing.contains(m.id) || currentJob?.id == m.id || pendingIDs.contains(m.id) { return .inProgress }
        if m.analysisError != nil { return .failed }
        return neededStep(for: m)?.readsVideo == true ? .toAnalyse : .analysed
    }

    func analysisCandidates() -> [AnalysisCandidate] {
        album.memories.map { AnalysisCandidate(id: $0.id, date: $0.date, state: analysisState(of: $0)) }
    }

    /// The days that have a video to analyse or one in progress, newest first.
    func analysisDays(calendar: Calendar = .current) -> [AnalysisDay] {
        AnalysisRequests.days(of: analysisCandidates(), calendar: calendar)
    }

    /// The person's "Analyse this day": every video of that day that lacks a pass — and the ones that failed
    /// before — is asked for, oldest first, as one batch (one progress, one notification). Returns how many.
    @discardableResult
    func analyzeDay(containing date: Date, calendar: Calendar = .current) -> Int {
        let day = AnalysisRequests.day(containing: date, of: analysisCandidates(), calendar: calendar)
        for id in day.request { analyze(id) }
        return day.request.count
    }

    /// "Analyse new videos automatically" (Settings). On: everything that lacks something is queued, as before. Off:
    /// what nobody asked for stops at once — the running pass checkpoints, so its video keeps what it has — and what
    /// the person asked for goes on.
    func setAnalyseAutomatically(_ on: Bool) {
        guard analyseAutomatically != on else { return }
        analyseAutomatically = on
        UserDefaults.standard.set(on, forKey: AnalysisRequests.automaticKey)
        guard !on else { resumePending(); return }
        // Not part of a batch the person is waiting for any more (no "videos are analysed" for what was stopped).
        batch.removeAll { !analysisAsked.contains($0) && !batchFinished.contains($0) }
        var i = 0
        while i < pendingIDs.count {
            if let m = memory(pendingIDs[i]), nextStep(for: m) != nil { i += 1 } else { settle(pendingIDs.remove(at: i)) }
        }
        if let job = currentJob, job.step.readsVideo, !analysisAsked.contains(job.id) {
            analysisControl.cancel()                         // jobDidFinish → nextStep is nil → settle
        } else if currentJob == nil {
            startNextAnalysis()
        }
        updateBatch()
    }

    // MARK: batch progress

    /// Videos recorded or imported together share one progress (and one system Live Activity).
    func joinBatch(_ id: UUID) {
        if !batch.isEmpty, batch.allSatisfy({ batchFinished.contains($0) || memory($0) == nil }) {
            batch = []; batchFinished = []                       // the previous batch is done: start a new one
        }
        if !batch.contains(id) { batch.append(id) }
        batchFinished.remove(id)
        updateBatch()
    }

    /// Estimated frames of a memory (weight in the batch fraction and time estimate).
    private func frameWeight(_ id: UUID) -> Double {
        guard let m = memory(id) else { return 0 }
        return max(1, m.duration * (m.videoFPS ?? 30))
    }

    func updateBatch() {
        guard !batch.isEmpty else { monitor.setBatch(nil); return }
        var total = 0.0, done = 0.0
        for id in batch {
            let w = frameWeight(id)
            total += w
            if batchFinished.contains(id) || memory(id) == nil { done += w }
            else if let p = monitor.progress[id] { done += w * p.fraction }
        }
        if let rate = monitor.progress.values.compactMap(\.framesPerSecond).first, rate > 0 { batchRate = rate }
        let remaining = batchRate.map { max(0, total - done) / $0 }
        let finished = batch.filter { batchFinished.contains($0) || memory($0) == nil }.count
        let batchProgress = BatchProgress(ids: batch, finished: finished,
                                          fraction: total > 0 ? min(1, done / total) : 0,
                                          remainingSeconds: finished == batch.count ? 0 : remaining,
                                          currentID: currentJob?.id, paused: captureActive || analysisHeld)
        monitor.setBatch(batchProgress)
        background.update(batchProgress)
    }


    func setContext(_ context: RecordingContext, for id: UUID) {
        guard var m = memory(id), m.contextTag != context else { return }
        m.contextTag = context
        do { try update(m) } catch { self.error = error.localizedDescription; return }
        refreshObservations([id])
    }

    /// Re-runs the rule engine for every memory whose observations are out of date (age changed).
    func refreshAllObservations() {
        refreshObservations(album.memories.filter(observationsStale).map(\.id))
    }

    /// Full observations for one memory (cached; loaded off the main actor).
    func motorReport(for id: UUID) async -> MotorReport? {
        if let cached = motorCache[id], cached.generatedAt == memory(id)?.motor?.generatedAt { return cached }
        let report = await Task.detached(priority: .userInitiated) { AnalysisPipeline.loadMotor(id: id) }.value
        if let report { motorCache[id] = report }
        return report
    }

    /// Fills in the kinematics summary of memories analysed before it existed (or with an older
    /// version), one at a time off the main actor. Safe to call often.
    func backfillKinematics() {
        guard !backfilling else { return }
        let todo = album.memories
            .filter { $0.poseStorage != nil && ($0.kinematics?.version ?? 0) != SessionKinematics.currentVersion && !analyzing.contains($0.id) }
            .map { (id: $0.id, aspect: $0.aspectRatio) }
        guard !todo.isEmpty else { return }
        backfilling = true
        Task { [weak self] in
            for item in todo {
                let summary = await Task.detached(priority: .utility) { AnalysisPipeline.digest(id: item.id, aspect: item.aspect)?.session }.value
                guard let self else { return }
                if let summary, var m = self.memory(item.id), !self.analyzing.contains(item.id) {
                    m.kinematics = summary
                    try? self.update(m)
                }
            }
            self?.backfilling = false
        }
    }

    /// The measures of recorded exercises analysed before they existed (or with an older version), one at a time off
    /// the main actor. Safe to call often: a video is done once, whether or not it yields measures.
    func backfillExerciseMeasures() {
        guard !backfillingMeasures else { return }
        let todo = album.memories.filter {
            $0.exercise != nil && $0.poseStorage != nil && !analyzing.contains($0.id)
                && ($0.exerciseMeasures?.version ?? 0) != ExerciseMeasureSummary.currentVersion
        }
        guard !todo.isEmpty else { return }
        backfillingMeasures = true
        Task { [weak self] in
            for item in todo {
                guard let link = item.exercise else { continue }
                let id = item.id, duration = item.duration
                let summary = await Task.detached(priority: .utility) {
                    ExerciseAnalysisPipeline.summary(memoryID: id, link: link, duration: duration)
                }.value
                guard let self else { return }
                if var m = self.memory(id), !self.analyzing.contains(id), m.poseStorage != nil {
                    m.exerciseMeasures = summary
                    try? self.update(m)
                }
            }
            self?.backfillingMeasures = false
        }
    }

    /// Cross-session persistence of observations, oldest first.
    func motorTrends() -> [MotorTrend] {
        guard let book = ruleBook else { return [] }
        let sessions = album.memories.compactMap { m in m.motor.map { (date: m.date, summary: $0) } }.sorted { $0.date < $1.date }
        return MotorLongitudinal.trends(sessions: sessions, book: book)
    }

    func progressDidChange(_ id: UUID, _ progress: AnalysisProgress) {
        var p = progress
        p.paused = captureActive || analysisHeld
        // A video's bar never moves backwards between its steps.
        if let old = monitor.progress[id], old.fraction > p.fraction { p.fraction = old.fraction }
        monitor.set(id, p)
        updateBatch()
    }

    // MARK: what a memory needs

    /// Every video is analysed at its own frame rate, automatically.
    func wantsDetail(_ m: Memory) -> Bool { true }

    func observationsStale(_ m: Memory) -> Bool {
        guard ruleBook != nil, m.poseStorage != nil else { return false }
        guard let s = m.motor else { return true }
        if s.engine != MotorEngine.version || s.rulesFingerprint != rulesFingerprint || s.contextTag != m.context.rawValue { return true }
        switch (album.person?.analysisWeeks(on: m.date), s.ageWeeks) {
        case (nil, nil): return false
        case let (a?, b?): return abs(a - b) > 0.05
        default: return true
        }
    }

    /// What the queue may do next for a video: what it lacks (neededStep), unless that step was tried and failed in
    /// this session, or reads the video and nobody asked for it (analysis when asked; AnalysisRequests.mayRun).
    func nextStep(for m: Memory) -> AnalysisStep? {
        guard let step = neededStep(for: m), !attemptedSteps.contains(stepKey(m.id, step)) else { return nil }
        guard AnalysisRequests.mayRun(readsVideo: step.readsVideo, automatic: analyseAutomatically,
                                      asked: analysisAsked.contains(m.id)) else { return nil }
        return step
    }

    /// What a video lacks, whoever asks and whatever was tried: nil when nothing is missing, when its analysis failed
    /// (that waits for the person), or when it cannot be analysed here now.
    func neededStep(for m: Memory) -> AnalysisStep? {
        guard m.analysisError == nil, !keptAnalysisProblems.contains(m.id) else { return nil }
        // A pinned analysis that cannot run here waits (with its reason) — it never falls back to another engine.
        if let pin = m.analysisPin, pin.blocked != nil, !Self.canRun(pin) { return nil }
        let step: AnalysisStep?
        let upgrade = needsEngineUpgrade(m)
        if m.poseStorage == nil {
            step = (!upgrade && m.report != nil && PoseStore.rawURL(for: m.id) != nil) ? .migrate : .quick
        } else if upgrade {
            step = .quick                                    // analysed with another engine: start again
        } else if m.analysisStage != .complete && wantsDetail(m) {
            step = .detail
        } else if needsHandPass(m) {
            step = .hands
        } else if observationsStale(m) && !refreshing.contains(m.id) {
            step = .observations
        } else {
            step = nil
        }
        return step
    }

    private func stepKey(_ id: UUID, _ step: AnalysisStep) -> String { "\(id.uuidString).\(step.rawValue)" }

    /// The hand-movement test's video needs its hand points (once; again after it is analysed afresh).
    func needsHandPass(_ m: Memory) -> Bool {
        guard m.poseStorage != nil, let r = check(forMemory: m.id), r.kind == .handMoves,
              !(r.conditions?.segments ?? []).isEmpty else { return false }
        return !LocalFiles.exists(PoseFiles.hands(m.id))
    }

    // MARK: queue

    func enqueue(_ id: UUID) {
        guard let m = memory(id), let step = nextStep(for: m) else { return }
        if step.showsProgress {
            analyzing.insert(id)
            if monitor.progress[id] == nil { monitor.set(id, AnalysisProgress(phase: .preparing, fraction: 0, paused: captureActive || analysisHeld)) }
        }
        if currentJob?.id != id, !pendingIDs.contains(id) { pendingIDs.append(id) }
        // A new video's first results should never wait behind an older video's detail pass.
        if step == .quick || step == .migrate, let job = currentJob, job.step == .detail, job.id != id {
            analysisControl.cancel()                       // the detail pass checkpoints and is re-queued
        }
        startNextAnalysis()
    }

    func startNextAnalysis() {
        guard currentJob == nil, !analysisSuspended else { return }
        if analysisHeld {
            // Paused by the person, or waiting for the charger: nothing starts, and background time is given back.
            background.suspendAll()
            updateBatch()
            return
        }
        var chosen: (index: Int, step: AnalysisStep)?
        var i = 0
        while i < pendingIDs.count {
            guard let m = memory(pendingIDs[i]), let step = nextStep(for: m) else {
                settle(pendingIDs.remove(at: i))
                continue
            }
            if step != .detail { chosen = (i, step); break }
            if chosen == nil { chosen = (i, step) }
            i += 1
        }
        guard let chosen else { queueDidDrain(); return }
        let id = pendingIDs.remove(at: chosen.index)
        currentJob = (id, chosen.step)
        tasks[id] = Task { [weak self] in
            guard let self else { return }
            await self.perform(chosen.step, id)
            self.jobDidFinish(id)
        }
    }

    private func jobDidFinish(_ id: UUID) {
        tasks[id] = nil
        currentJob = nil
        activeRelay?.close()
        activeRelay = nil
        if memory(id) == nil {
            // Deleted while its job ran: the job may have written a checkpoint or tracks after the
            // memory's files were removed. Pose data of a deleted video must not stay behind.
            let root = LocalFiles.root
            Task.detached(priority: .utility) {
                PoseFiles.all(id).forEach(LocalFiles.remove)
                AnalysisSafekeeping.discard(id, root: root)
            }
        }
        if let m = memory(id), nextStep(for: m) != nil {
            if !pendingIDs.contains(id) { pendingIDs.append(id) }
        } else {
            settle(id)
        }
        if analysisSuspended {
            // Release background time now instead of holding it until the system expires it.
            flushToDisk()
            background.suspendAll()
            background.scheduleProcessing(hasQueuedWork)
            // iOS stopped videos the person is waiting for: say so once (it carries on later; nothing is lost).
            if !batch.isEmpty, batchFinished.count < batch.count, pausedNoticeBatch != batch {
                pausedNoticeBatch = batch
                AnalysisNotifier.pausedByiOS()
            }
            return
        }
        startNextAnalysis()
    }

    /// The memory has nothing more to do right now.
    private func settle(_ id: UUID) {
        analyzing.remove(id)
        monitor.set(id, nil)
        userInitiated.remove(id)
        // What the person asked for is finished when no pass over the video is left (or it failed, or is gone): from
        // then on it is asked for again like any other. A pass that only failed in this session stays asked for, and
        // is tried at the next launch, as it always was.
        if analysisAsked.contains(id) {
            let left = memory(id).flatMap { $0.analysisError == nil ? neededStep(for: $0) : nil }
            if left?.readsVideo != true { analysisAsked.remove(id) }
        }
        if batch.contains(id) { batchFinished.insert(id) }
        updateBatch()
        if !batch.isEmpty, batchFinished.count == batch.count {
            background.endContinued(success: true)
            if notifiedBatch != batch {                      // once per batch, and only if the app is not in front
                notifiedBatch = batch
                AnalysisNotifier.videosReady(batch.filter { memory($0) != nil }.count)
            }
        }
    }

    private func queueDidDrain() {
        if UIApplication.shared.applicationState != .active { flushToDisk() }   // before iOS may suspend us
        background.endAll()
        backfillKinematics()
        backfillExerciseMeasures()
        backfillNeuroExtras()
    }

    /// Background time ran out: stop now (the running pass checkpoints) and resume when active.
    func suspendAnalysis() {
        analysisSuspended = true
        analysisControl.cancel()
    }

    // MARK: running a step

    private func perform(_ step: AnalysisStep, _ id: UUID) async {
        attemptedSteps.insert(stepKey(id, step))           // failures are not retried until asked or relaunched
        analysisControl.reset()
        analysisControl.setPaused(captureActive)
        if step.showsProgress {
            background.begin(for: id, userInitiated: userInitiated.contains(id), control: analysisControl)
        }
        do {
            switch step {
            case .migrate: try await migrate(id)
            case .quick: try await quickPass(id)
            case .detail: try await detailPass(id)
            case .hands: try await handPass(id)
            case .observations: try await recomputeObservations(id)
            }
            // Done: the step may run again later in this session (new context, age, request)…
            attemptedSteps.remove(stepKey(id, step))
            // …unless it made no progress (e.g. no usable track), which would otherwise loop.
            if let m = memory(id), nextStep(for: m) == step { attemptedSteps.insert(stepKey(id, step)) }
        } catch is CancellationError {
            attemptedSteps.remove(stepKey(id, step))   // pre-empted, suspended or deleted: runs again later
        } catch where UIApplication.shared.applicationState != .active {
            // In the background, failures are usually the environment (model or decoder unavailable,
            // AnalysisInterrupted): keep the checkpoint and retry once the app is active.
            attemptedSteps.remove(stepKey(id, step))
            analysisSuspended = true
        } catch {
            #if DEBUG
            print("MoveWell analysis: \(step.rawValue) failed for \(id): \(error)")
            #endif
            // A failed quick pass is shown with Retry, unless the video had an earlier analysis: that is put back.
            // Detail, migration and observation failures keep the results the memory already has and are not retried
            // until the next launch.
            if step == .quick, AnalysisSafekeeping.exists(id, root: LocalFiles.root), restoreEarlierAnalysis(id, failed: true) {
                self.error = tr("Analysing this video again did not work, so its earlier results were kept.")
            } else if step == .quick, keptAnalysisProblems.contains(id) {
                self.error = tr("This video’s earlier analysis could not be put back yet, so it is not analysed again for now. Its files are kept; MoveYears tries again when it next opens.")
            } else if step == .quick, var m = memory(id) {
                m.analysisError = tr("Summary unavailable. Your video is safe. Tap Retry.")
                try? update(m)
            }
        }
    }

    private func analysisAge(_ m: Memory) -> Double? { album.person?.analysisWeeks(on: m.date) }

    /// A pinned InstantHMR configuration this build can run.
    static func canRun(_ pin: PinnedAnalysis) -> Bool { HMRConfig(estimatorID: pin.estimatorID)?.isRunnable == true }

    /// Hold a pinned analysis with its reason (or let it go again): saved at once, no error shown, no retry loop.
    private func hold(_ id: UUID, _ reason: PinnedAnalysis.Blocked?) {
        guard var m = memory(id), m.analysisPin != nil, m.analysisPin?.blocked != reason else { return }
        m.analysisPin?.blocked = reason
        try? update(m)
    }

    private func quickPass(_ id: UUID) async throws {
        guard var m = memory(id) else { throw CancellationError() }
        if let pin = m.analysisPin {
            // Pinned (a recorded exercise): InstantHMR as configured when it was saved, or nothing yet.
            guard Self.canRun(pin) else { hold(id, .modelUnavailable); return }
            if pin.blocked != nil { hold(id, nil); m = memory(id) ?? m }
        }
        if m.hasPoseData || m.poseEstimator != nil {
            // Analysed before (another engine, or analysed again): treat it as a new video, so nothing of the
            // earlier pose data or its results is mixed in — but keep that analysis aside until this one is saved.
            guard keepEarlierAnalysis(id) else { throw CocoaError(.fileWriteUnknown) }
            guard let cleared = memory(id) else { throw CancellationError() }
            m = cleared
        }
        let url = LocalFiles.url(m.filename)
        progressDidChange(id, AnalysisProgress(phase: .preparing, fraction: 0))
        let info = try await VideoAnalyzer.probe(url: url)
        let engine = m.analysisPin?.estimatorID ?? PoseEngine.preferredEstimatorID      // nil = YOLO chain
        let plan = AnalysisPlan(nominalFPS: info.nominalFPS, duration: info.duration,
                                maxFPS: engine.flatMap(HMRConfig.init(estimatorID:))?.planMaxFPS ?? AnalysisPlan.fullMaxFPS)
        if var known = memory(id), known.videoFPS == nil {             // better batch estimates from now on
            known.videoFPS = info.nominalFPS
            try? update(known)
        }
        let quickFrames = plan.frameCount(.quick)
        let allFrames = quickFrames + (plan.needsDetailPass ? plan.frameCount(.detail) : 0)
        let relay = ProgressRelay(id: id, phase: .quick, total: allFrames)
        activeRelay = relay
        let control = analysisControl
        let result = try await Perf.timed("Analysis: quick pass") {
            try await VideoAnalyzer.run(url: url, info: info, plan: plan, pass: .quick, skip: [],
                                        control: control, estimatorID: engine,
                                        progress: { relay.report(done: $0, expected: $1) })
        }
        relay.close()
        if let pin = memory(id)?.analysisPin, result.estimator != pin.estimatorID {
            // Another engine ran (the InstantHMR model did not load): its 2D result is not kept as the 3D analysis.
            hold(id, .otherEngineRan)
            return
        }
        let savedShare = Double(quickFrames) / Double(max(1, allFrames))
        progressDidChange(id, AnalysisProgress(phase: .saving, fraction: savedShare))

        guard let current = memory(id) else { throw CancellationError() }
        let book = ruleBook, age = analysisAge(current), context = current.context
        let duration = info.duration, aspect = info.aspect, frames = result.frames
        let header = AnalysisPipeline.header(estimator: result.estimator, processing: "raw", duration: duration, aspect: aspect,
                                             captureFPS: info.nominalFPS, analysisFPS: plan.quickFPS)
        let (out, kinematics) = try await Task.detached(priority: .userInitiated) { () throws -> (AnalysisPipeline.QuickOutput, SessionKinematics?) in
            let out = try Perf.measure("Analysis: save quick results") { try AnalysisPipeline.finishQuick(id: id, frames: frames, header: header, duration: duration, aspect: aspect,
                                                       book: book, ageWeeks: age, context: context) }
            return (out, AnalysisPipeline.digest(id: id, aspect: aspect)?.session)
        }.value

        guard var cur = memory(id) else { throw CancellationError() }
        let prior = cur.milestoneSuggestions ?? []
        let resolvedKinds = Set(prior.filter { $0.status != .suggested }.map(\.kind))
        cur.milestoneSuggestions = prior.filter { $0.status != .suggested } + out.suggestions.filter { !resolvedKinds.contains($0.kind) }
        cur.report = out.report
        cur.analysisError = nil
        cur.poseEstimator = result.estimator
        cur.poseProcessing = AnalysisPipeline.usesRefiner(result.estimator) ? PoseTemporalRefiner.version : "none"
        cur.poseStorage = "mgpose1"
        cur.analysisGeneration = UUID()              // a new committed analysis (AnalysisSafekeeping)
        cur.videoFPS = info.nominalFPS
        cur.aspectRatio = aspect
        cur.motor = out.motor?.summary
        cur.kinematics = kinematics
        cur.analysisStage = plan.needsDetailPass ? .quick : .complete
        motorCache[id] = out.motor
        try update(cur)
        dropEarlierAnalysis(id)                      // the new analysis is saved: the earlier one is not needed now
        refreshVideoEstimates(memoryID: id)          // MoveWell: the test's video estimate (LocalStore+Checks)
        refreshExerciseMeasures(memoryID: id)        // a recorded exercise: its own measures (LocalStore+Checks)
        monitor.didFinish(id, stage: cur.analysisStage ?? .quick)
        if cur.thumbnail == nil { makeThumbnail(id: id, url: url, duration: duration) }
    }

    private func detailPass(_ id: UUID) async throws {
        guard let m = memory(id) else { throw CancellationError() }
        let url = LocalFiles.url(m.filename)
        progressDidChange(id, AnalysisProgress(phase: .detail, fraction: 0))
        let info = try await VideoAnalyzer.probe(url: url)
        let plan = AnalysisPlan(nominalFPS: info.nominalFPS, duration: info.duration,
                                maxFPS: m.poseEstimator.flatMap(HMRConfig.init(estimatorID:))?.planMaxFPS ?? AnalysisPlan.fullMaxFPS)
        guard plan.needsDetailPass else {                  // e.g. a 15–24 fps video: nothing to add
            var cur = m
            cur.analysisStage = .complete
            cur.detailDeferred = nil
            try update(cur)
            return
        }
        let (skip, previous) = await Task.detached(priority: .utility) {
            (AnalysisPipeline.analysedTimeKeys(id: id), AnalysisPipeline.loadPartial(id: id))
        }.value
        let header = AnalysisPipeline.header(estimator: m.poseEstimator ?? YOLOPoseModelProvider.estimatorID, processing: "raw",
                                             duration: info.duration, aspect: info.aspect,
                                             captureFPS: info.nominalFPS, analysisFPS: plan.fullFPS)
        let fullFrames = (plan.estimatedFrames + plan.fullStride - 1) / plan.fullStride
        let relay = ProgressRelay(id: id, phase: .detail, offset: min(skip.count, fullFrames), total: fullFrames)
        activeRelay = relay
        let control = analysisControl
        let estimator = m.poseEstimator
        let result = try await Perf.timed("Analysis: detail pass") {
            try await VideoAnalyzer.run(
                url: url, info: info, plan: plan, pass: .detail, skip: skip, control: control, checkpointEvery: 300,
                estimatorID: estimator,
                progress: { relay.report(done: $0, expected: $1) },
                checkpoint: { frames in AnalysisPipeline.writePartial(id: id, frames: previous + frames, header: header) })
        }
        relay.close()
        // Never mix estimators within one track (e.g. if the model fell back to Vision this time).
        if let estimator = m.poseEstimator, estimator != result.estimator { throw CocoaError(.featureUnsupported) }
        progressDidChange(id, AnalysisProgress(phase: .finishing, fraction: 1))

        guard let current = memory(id) else { throw CancellationError() }
        let book = ruleBook, age = analysisAge(current), context = current.context
        let fullFPS = plan.fullFPS, newFrames = previous + result.frames
        let aspect = info.aspect
        let (motor, kinematics) = try await Task.detached(priority: .utility) { () throws -> (MotorReport?, SessionKinematics?) in
            let motor = try AnalysisPipeline.finishDetail(id: id, newFrames: newFrames, analysisFPS: fullFPS, book: book,
                                                          ageWeeks: age, context: context)
            return (motor, AnalysisPipeline.digest(id: id, aspect: aspect)?.session)
        }.value

        guard var cur = memory(id) else { throw CancellationError() }
        cur.analysisStage = .complete
        cur.detailDeferred = nil
        cur.videoFPS = info.nominalFPS
        if let kinematics { cur.kinematics = kinematics }
        if let motor {
            cur.motor = motor.summary
            motorCache[id] = motor
        }
        try update(cur)
        refreshVideoEstimates(memoryID: id)          // full-rate tracks: tremor needs >= 20 fps
        refreshExerciseMeasures(memoryID: id)
        detailRequested.remove(id)
        monitor.didFinish(id, stage: .complete)
    }

    /// The hand points of the hand-movement test (Apple Vision, every frame of the timed parts), then its estimate.
    private func handPass(_ id: UUID) async throws {
        guard let m = memory(id), let record = check(forMemory: id) else { throw CancellationError() }
        let url = LocalFiles.url(m.filename)
        let windows = record.conditions?.segments ?? []
        progressDidChange(id, AnalysisProgress(phase: .hands, fraction: 0))
        let control = analysisControl
        let monitorRelay = ProgressRelay(id: id, phase: .hands, total: 1000)
        activeRelay = monitorRelay
        let track = try await Perf.timed("Analysis: hand pass") {
            try await HandPoseAnalyzer.run(url: url, windows: windows, control: control,
                                           progress: { monitorRelay.report(done: Int($0 * 1000), expected: 1000) })
        }
        monitorRelay.close()
        guard memory(id) != nil else { throw CancellationError() }
        let data = track.data()
        try await Task.detached(priority: .utility) { try LocalFiles.write(data, to: PoseFiles.hands(id)) }.value
        refreshVideoEstimates(memoryID: id)
        monitor.didFinish(id, stage: .complete)
    }

    /// v1.0 memories: JSON → binary, and observations from the stored 15 fps track. The full-rate
    /// pass is offered in the memory ("Run detailed check") rather than started for every old video.
    private func migrate(_ id: UUID) async throws {
        guard let m = memory(id) else { throw CancellationError() }
        progressDidChange(id, AnalysisProgress(phase: .saving, fraction: 0.5))
        let info = try? await VideoAnalyzer.probe(url: LocalFiles.url(m.filename))
        let book = ruleBook, age = analysisAge(m), context = m.context, aspect = info?.aspect
        let motor = try await Task.detached(priority: .utility) { () throws -> MotorReport? in
            try PoseStore.migrateLegacy(id)
            return try AnalysisPipeline.recomputeMotor(id: id, book: book, ageWeeks: age, context: context, aspect: aspect)
        }.value
        guard var cur = memory(id) else { throw CancellationError() }
        let plan = info.map { AnalysisPlan(nominalFPS: $0.nominalFPS, duration: $0.duration) }
        cur.poseStorage = "mgpose1"
        cur.analysisGeneration = UUID()              // a new committed analysis (AnalysisSafekeeping)
        cur.analysisStage = (plan?.needsDetailPass ?? true) ? .quick : .complete
        cur.detailDeferred = nil                               // the full-rate pass follows automatically
        cur.videoFPS = info?.nominalFPS
        cur.aspectRatio = aspect
        cur.motor = motor?.summary
        motorCache[id] = motor
        try update(cur)
    }

    private func recomputeObservations(_ id: UUID) async throws {
        guard let m = memory(id) else { return }
        let book = ruleBook, age = analysisAge(m), context = m.context, aspect = m.aspectRatio
        let motor = try await Task.detached(priority: .utility) {
            try AnalysisPipeline.recomputeMotor(id: id, book: book, ageWeeks: age, context: context, aspect: aspect)
        }.value
        guard var cur = memory(id) else { return }
        cur.motor = motor?.summary
        motorCache[id] = motor
        try update(cur)
    }

    /// Context or age edits: re-run the rule engine at once (≈0.2 s per video, CPU only), outside
    /// the queue. A memory with a running job is re-checked when that job ends.
    private func refreshObservations(_ ids: [UUID]) {
        let todo = ids.filter { $0 != currentJob?.id && !refreshing.contains($0) }
        guard !todo.isEmpty else { return }
        refreshing.formUnion(todo)
        Task { [weak self] in
            for id in todo {
                guard let self else { return }
                let before = self.memory(id).map { (context: $0.context, age: self.analysisAge($0)) }
                try? await self.recomputeObservations(id)
                self.refreshing.remove(id)
                // Changed again while this ran (e.g. a second position tap): run once more.
                if let m = self.memory(id), let before, m.context != before.context || self.analysisAge(m) != before.age {
                    self.refreshObservations([id])
                }
            }
        }
    }

    // MARK: power

    func observePowerState() {
        // Analysis runs at native frame rate regardless of Low Power Mode (it is work the parent
        // asked for); thermal state still throttles it (AnalysisControl). Leaving Low Power Mode
        // is a good moment to pick up anything that was interrupted.
        powerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if !ProcessInfo.processInfo.isLowPowerModeEnabled { LocalStore.shared.resumePending() }
            }
        }
    }
}
