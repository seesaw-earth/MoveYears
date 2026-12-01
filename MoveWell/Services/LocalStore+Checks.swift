// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's records in the album: tests, questionnaires and the ability ladder, and the video estimates that
// follow a test's analysis. The standard value is saved the moment the test ends; the video estimate is added
// when the pose analysis has run (and replaced after the full-rate pass).

import Foundation

extension LocalStore {
    var checks: [CheckRecord] { album.checks ?? [] }

    func check(_ id: UUID) -> CheckRecord? { checks.first { $0.id == id } }

    func check(forMemory id: UUID) -> CheckRecord? {
        guard let cid = memory(id)?.checkID else { return checks.first { $0.memoryID == id } }
        return check(cid)
    }

    /// Adds or replaces a record.
    func saveCheck(_ record: CheckRecord) {
        var next = album
        var list = next.checks ?? []
        if let i = list.firstIndex(where: { $0.id == record.id }) {
            guard list[i] != record else { return }
            list[i] = record
        } else {
            list.append(record)
        }
        next.checks = list
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }

    func deleteCheck(_ id: UUID) {
        TouchTraceStore.remove(id)                 // a touchscreen test's touches go with it
        var next = album
        next.checks?.removeAll { $0.id == id }
        for i in next.memories.indices where next.memories[i].checkID == id { next.memories[i].checkID = nil }
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }

    /// The position a test's video shows (Recordings groups and filters by it).
    static func recordingContext(for kind: CheckKind) -> RecordingContext {
        switch kind {
        case .walk4m, .tug, .tugDual, .tandemWalk, .heelToeWalk: return .walking
        case .balance, .step2min, .turn180, .backScratch: return .standing
        default: return .sitting
        }
    }

    /// Saves a test's video and its record together; the analysis then adds the video estimate.
    func saveTestRecording(url: URL, record: CheckRecord, steadiness: CaptureSteadiness?, lens: CaptureLens? = nil) async throws -> UUID {
        let id = try await saveRecording(url: url, context: Self.recordingContext(for: record.kind), steadiness: steadiness, lens: lens)
        link(record, toMemory: id)
        return id
    }

    /// A test filmed earlier, chosen in Photos: the video joins Recordings as that test's recording and the record
    /// takes the filming date (or the import date when the file has none). There is no "Go" in such a video, so the
    /// analysis finds where the test starts. As for a test recorded in the app, the analysis then adds the video
    /// estimate.
    func importTestVideo(from stagedURL: URL, recordedDate: Date?, record: CheckRecord) async throws -> UUID {
        let id = try await importStagedVideo(from: stagedURL, recordedDate: recordedDate,
                                             context: Self.recordingContext(for: record.kind))
        var r = record
        r.date = recordedDate ?? memory(id)?.date ?? record.date
        r.conditions?.cueOffset = nil
        link(r, toMemory: id)
        // The first analysis pass may already have finished before the record existed.
        refreshVideoEstimates(memoryID: id)
        return id
    }

    private func link(_ record: CheckRecord, toMemory id: UUID) {
        var r = record
        r.memoryID = id
        if var m = memory(id) {
            m.checkID = r.id
            m.title = CheckCatalog.info(r.kind).title
            try? update(m)
        }
        saveCheck(r)
    }

    /// A test's records, newest first.
    func checks(of kind: CheckKind) -> [CheckRecord] {
        checks.filter { $0.kind == kind }.sorted { $0.date > $1.date }
    }

    /// Recomputes the video estimate of the test a memory recorded (after an analysis pass). Off the main actor.
    func refreshVideoEstimates(memoryID id: UUID) {
        guard let record = check(forMemory: id), record.kind.isTest, let m = memory(id), m.poseStorage != nil else { return }
        let aspect = m.aspectRatio, height = album.person?.heightM
        Task { [weak self] in
            let est = await Task.detached(priority: .utility) {
                AssessmentPipeline.estimates(for: record, memoryID: id, aspect: aspect, heightM: height)
            }.value
            guard let self, let est, var current = self.check(record.id) else { return }
            // The first estimate for a test is news (the home screen shows it until the result is opened); the
            // full-rate pass replacing it later is not.
            let first = current.video == nil
            current.video = est
            self.saveCheck(current)
            if first { self.newVideoResults.insert(record.id) }
        }
    }

    /// The arm examinations analysed before the extra measures existed (the elbow's range in finger-to-nose, the
    /// touches' rhythm, what was seen): their video estimates are made again. Safe to call often: an estimate that has
    /// its extras is left alone, and a video that yields none is tried once a launch.
    func backfillNeuroExtras() {
        for r in checks where r.kind == .armDrift && r.video != nil && r.video?.neuro == nil && !neuroBackfilled.contains(r.id) {
            guard let id = r.memoryID else { continue }
            neuroBackfilled.insert(r.id)
            refreshVideoEstimates(memoryID: id)
        }
    }

    /// Recomputes the measures of the exercise a recorded exercise's video shows (after an analysis pass). Off the
    /// main actor. Only for videos the recorded exercise filmed; a test's video has its own estimates above.
    func refreshExerciseMeasures(memoryID id: UUID) {
        guard let m = memory(id), let link = m.exercise, m.poseStorage != nil else { return }
        let duration = m.duration
        Task { [weak self] in
            let summary = await Task.detached(priority: .utility) {
                ExerciseAnalysisPipeline.summary(memoryID: id, link: link, duration: duration)
            }.value
            guard let self, var current = self.memory(id), current.poseStorage != nil else { return }
            current.exerciseMeasures = summary
            try? self.update(current)
        }
    }

    // MARK: abilities

    var abilityEntries: [AbilityEntry] { album.abilities ?? [] }

    func latestAbility(_ item: AbilityItem) -> AbilityEntry? {
        abilityEntries.filter { $0.item == item }.max { $0.date < $1.date }
    }

    func saveAbility(_ entry: AbilityEntry) {
        var next = album
        var list = next.abilities ?? []
        if let i = list.firstIndex(where: { $0.id == entry.id }) { list[i] = entry } else { list.append(entry) }
        next.abilities = list
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }

    func deleteAbility(_ id: UUID) {
        var next = album
        next.abilities?.removeAll { $0.id == id }
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }
}
