// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// End-to-end checks of the analysis queue, storage and background handling (Linux, fake video/model).
import Foundation
import UIKit
import BackgroundTasks
import UserNotifications

@MainActor func wait(_ label: String, timeout: Double = 120, _ cond: () -> Bool) async {
    let start = Date()
    while !cond() {
        if Date().timeIntervalSince(start) > timeout {
            let s = LocalStore.shared
            print("STATE job=\(String(describing: s.currentJob)) pending=\(s.pendingIDs) analyzing=\(s.analyzing) suspended=\(s.analysisSuspended)")
            print("  attempted=\(s.attemptedSteps) runs=\(FakeEnv.runs.map { "\($0.id) \($0.pass) \($0.frames)" })")
            for m in s.album.memories { print("  mem \(m.filename) stage=\(String(describing: m.analysisStage)) err=\(m.analysisError ?? "-") pose=\(m.poseStorage ?? "-") motor=\(m.motor != nil)") }
            print("  progress=\(s.monitor.progress) ruleBook=\(s.ruleBook != nil)")
            fatalError("TIMEOUT: \(label)")
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    print(String(format: "  ✓ %@ (%.2f s)", label, Date().timeIntervalSince(start)))
}

func check(_ ok: Bool, _ label: String) {
    guard ok else { fatalError("FAILED: \(label)") }
    print("  ✓ \(label)")
}

@MainActor func makeVideo(_ fixture: String, _ name: String) throws -> URL {
    try LocalFiles.prepare()
    let t = try PoseBinary.decode(Data(contentsOf: FakeEnv.fixtures.appendingPathComponent("\(fixture).mgpose")))
    let url = LocalFiles.url(name)
    try "fixture:\(fixture):\(t.header.durationSeconds)".write(to: url, atomically: true, encoding: .utf8)
    return url
}

@main struct StoreHarness {
    @MainActor static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        BackgroundWork.register()
        let store = LocalStore.shared
        check(!store.recoveryRequired, "fresh album opens")
        try store.setPerson(Person(name: "Test", birthday: Date().addingTimeInterval(-72 * 365.25 * 86_400)))
        store.appDidBecomeActive()

        print("0. analysis waits to be asked for unless Settings say otherwise (section S); the sections before it check the queue as automatic analysis drives it")
        check(!store.analyseAutomatically && store.analysisAsked.isEmpty, "a new installation analyses nothing by itself")
        store.setAnalyseAutomatically(true)
        check(UserDefaults.standard.bool(forKey: AnalysisRequests.automaticKey), "the choice is kept")

        print("A. record → quick → detail (continued task on iOS 26 path)")
        let id1 = try await store.saveRecording(url: try makeVideo("tremor_bilateral_8hz_30fps", "recording-1.mov"), context: .supine)
        check(store.analyzing.contains(id1), "queued at once")
        await wait("quick results for video 1") { store.memory(id1)?.analysisStage != nil }
        var m1 = store.memory(id1)!
        check(m1.analysisStage == .quick && m1.report != nil && m1.motor != nil && m1.poseStorage == "mgpose1", "quick stage stored")
        check(m1.thumbnail == "\(id1).jpg", "thumbnail written on save")
        check(m1.motor?.ageWeeks != nil && m1.motor?.rulesFingerprint == store.rulesFingerprint, "summary carries age and rules fingerprint")
        check(BGTaskScheduler.shared.submitted.contains { $0 is BGContinuedProcessingTaskRequest }, "continued-processing task submitted for a user recording")
        await wait("detail pass running on video 1") { (store.monitor.progress[id1]?.phase == .detail) && (store.monitor.progress[id1]?.fraction ?? 0) > 0.72 }
        check(store.monitor.progress[id1]?.remainingSeconds != nil, "ETA estimated")
        let continued = BGTaskScheduler.shared.lastContinued
        check((continued?.progress.completedUnitCount ?? 0) > 650, "continued task shows batch progress (\(continued?.progress.completedUnitCount ?? -1)/1000)")

        check(store.monitor.batch?.total == 1 && (store.monitor.batch?.fraction ?? 0) > 0.4, "batch progress tracks the video (\(store.monitor.batch?.shortText ?? "-"))")

        print("B. a new recording pre-empts the detail pass")
        let id2 = try await store.saveRecording(url: try makeVideo("baseline_30fps", "recording-2.mov"), context: .supine)
        await wait("quick results for video 2") { store.memory(id2)?.analysisStage != nil }
        check(store.memory(id1)?.analysisStage == .quick, "video 1 detail not finished yet (was pre-empted)")
        check(LocalFiles.exists(PoseFiles.partial(id1)) || FakeEnv.runs.contains { $0.id == "recording-1.mov" && $0.pass == "detail" }, "pre-empted pass checkpointed")
        await wait("both videos complete", timeout: 240) {
            store.memory(id1)?.analysisStage == .complete && store.memory(id2)?.analysisStage == .complete && store.analyzing.isEmpty
        }
        check(store.monitor.batch?.isComplete == true && store.monitor.batch?.total == 2, "batch of two complete")
        let detailRuns = FakeEnv.runs.filter { $0.id == "recording-1.mov" && $0.pass == "detail" }
        check(detailRuns.count >= 2 && detailRuns.last!.skipped > 1350, "video 1 detail resumed from checkpoint (runs: \(detailRuns.map { "\($0.frames)/skip \($0.skipped)" }))")
        let r1 = await store.motorReport(for: id1)!
        let ff = r1.findings.first { $0.ruleID == "rhythm.fast_fine" }!
        check(ff.status == .detected && abs(r1.context.fs - 30) < 0.1, "8 Hz tremor detected at 30 fps after merge")
        let raw1 = try PoseStore.load(PoseStore.rawURL(for: id1)!)
        check(raw1.count == 2700 && Set(raw1.times.map(AnalysisPlan.timeKey)).count == 2700, "merged track has every frame once")
        check(!LocalFiles.exists(PoseFiles.partial(id1)), "checkpoint removed after merge")
        check(store.monitor.progress.isEmpty, "no stale progress left")
        check(store.monitor.finished?.stage == .complete, "finish signal published")
        check(continued?.completed == true, "continued task completed")
        check(UIApplication.shared.open.isEmpty, "no background task left open")
        let k1 = store.memory(id1)?.kinematics
        check(k1?.activeFraction.count == 4 && abs((k1?.analysisFPS ?? 0) - 30) < 0.1 && (k1?.trackedFraction ?? 0) > 0.9,
              "kinematics summary stored from the full-rate pass")
        var cleared = store.memory(id2)!
        cleared.kinematics = nil
        try store.update(cleared)
        store.backfillKinematics()
        await wait("kinematics backfilled") { store.memory(id2)?.kinematics != nil && !store.backfilling }
        let r2 = await store.motorReport(for: id2)!
        check(r2.findings.filter { $0.status == .detected && $0.severity >= .note }.isEmpty, "baseline video: nothing of note")

        print("C. context change re-runs only the rules")
        let runsBefore = FakeEnv.runs.count
        store.setContext(.held, for: id1)
        await wait("observations for 'held'") { store.memory(id1)?.motor?.contextTag == "held" }
        let held = await store.motorReport(for: id1)!
        check(held.findings.first { $0.ruleID == "posture.head_preference" }?.status == .abstained, "posture check abstains when held")
        check(FakeEnv.runs.count == runsBefore, "no video pass re-run")

        print("D. profile edit (MoveWell: height, sex, walking aid)")
        var person = store.album.person!
        person.heightCm = 168
        person.sex = .female
        person.walkingAid = .cane
        try store.setPerson(person)
        check(store.album.person?.heightCm == 168 && store.album.person?.walkingAid == .cane, "profile saved")

        print("E. v1.0 memory: JSON migration, then detailed check on request")
        let legacyVideo = try makeVideo("coarse_5hz_left_arm", "legacy.mov")
        let legacyID = UUID()
        let full = try PoseBinary.decode(Data(contentsOf: FakeEnv.fixtures.appendingPathComponent("coarse_5hz_left_arm.mgpose")))
        let fifteen = AnalysisPipeline.frames(from: full).enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        let legacyHeader = PoseTrackHeader(poseEstimator: YOLOPoseModelProvider.estimatorID, processing: "raw", durationSeconds: full.header.durationSeconds)
        let legacyTrack = AnalysisPipeline.track(fifteen, header: legacyHeader)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        var legacyArchive = PoseBridge.archive(from: legacyTrack)
        legacyArchive.aspectRatio = nil
        try enc.encode(legacyArchive).write(to: LocalFiles.url(PoseFiles.legacyRaw(legacyID)))
        try enc.encode(legacyArchive).write(to: LocalFiles.url(PoseFiles.legacyProcessed(legacyID)))
        let samples = PoseBridge.samples(from: legacyTrack)
        var legacy = Memory(id: legacyID, date: Date(), title: "Old", duration: full.header.durationSeconds, filename: legacyVideo.lastPathComponent)
        legacy.report = MovementEngine.report(samples: samples, duration: legacy.duration, aspect: 9.0 / 16)
        legacy.poseEstimator = YOLOPoseModelProvider.estimatorID
        var next = store.album; next.memories.append(legacy); try store.commit(next)
        store.resumePending()
        await wait("legacy migrated") { store.memory(legacyID)?.poseStorage == "mgpose1" }
        let lm = store.memory(legacyID)!
        check(!LocalFiles.exists(PoseFiles.legacyRaw(legacyID)) && LocalFiles.exists(PoseFiles.raw(legacyID)), "JSON replaced by binary track")
        check(lm.detailDeferred == nil && lm.motor != nil, "15 fps observations present; full-rate pass follows automatically")
        await wait("legacy full-rate pass complete") { store.memory(legacyID)?.analysisStage == .complete && store.analyzing.isEmpty }
        let lr = await store.motorReport(for: legacyID)!
        check(abs(lr.context.fs - 30) < 0.1, "legacy track filled to 30 fps")
        check(lr.findings.first { $0.ruleID == "rhythm.coarse" }?.status == .detected, "coarse 5 Hz shaking found after detail pass")

        print("F. delete during analysis")
        let id3 = try await store.saveRecording(url: try makeVideo("frog_leg", "recording-3.mov"))
        await wait("video 3 quick pass running") { (store.monitor.progress[id3]?.fraction ?? 0) > 0.2 && store.monitor.progress[id3]?.phase == .quick }
        try store.deleteMemory(id3)
        await wait("queue idle after delete") { store.analyzing.isEmpty && store.currentJob == nil }
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.memory(id3) == nil && PoseFiles.all(id3).allSatisfy { !LocalFiles.exists($0) } && !LocalFiles.exists("recording-3.mov"), "memory and files gone")

        print("G. background time runs out mid-detail, resumes when active")
        let id4 = try await store.saveRecording(url: try makeVideo("rhythmic_kicking_bilateral", "recording-4.mov"))
        await wait("video 4 detail running") { store.monitor.progress[id4]?.phase == .detail && (store.monitor.progress[id4]?.fraction ?? 0) > 0.65 }
        UIApplication.shared.applicationState = .background
        BGTaskScheduler.shared.lastContinued?.expirationHandler?()
        await wait("suspended") { store.analysisSuspended && store.currentJob == nil }
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(store.memory(id4)?.analysisStage == .quick && LocalFiles.exists(PoseFiles.partial(id4)), "work stopped with a checkpoint")
        check(BGTaskScheduler.shared.submitted.contains { $0.identifier == BackgroundWork.processingIdentifier }, "charging-time processing task requested")
        UIApplication.shared.applicationState = .active
        store.appDidBecomeActive()
        await wait("video 4 complete after resume") { store.memory(id4)?.analysisStage == .complete && store.analyzing.isEmpty }

        print("G2. continued task ended by the system while the app is open → work carries on")
        let id9 = try await store.saveRecording(url: try makeVideo("scissoring_16w", "recording-9.mov"))
        await wait("video 9 running") { (store.monitor.progress[id9]?.fraction ?? 0) > 0.2 }
        BGTaskScheduler.shared.lastContinued?.expirationHandler?()
        await wait("video 9 complete without suspension") { store.memory(id9)?.analysisStage == .complete && store.analyzing.isEmpty }
        check(!store.analysisSuspended, "not suspended in the foreground")

        print("G3. short background extension: watchdog stops before time runs out")
        let id10 = try await store.saveRecording(url: try makeVideo("no_hands_midline_30w", "recording-10.mov"), userInitiated: false)
        await wait("video 10 running") { (store.monitor.progress[id10]?.fraction ?? 0) > 0.2 }
        UIApplication.shared.applicationState = .background
        UIApplication.shared.backgroundTimeRemaining = 4
        store.appDidEnterBackground()
        await wait("watchdog suspended the queue", timeout: 10) { store.analysisSuspended && store.currentJob == nil }
        check(UIApplication.shared.open.isEmpty, "short task released after the checkpoint")
        UIApplication.shared.applicationState = .active
        UIApplication.shared.backgroundTimeRemaining = 30
        store.appDidBecomeActive()
        await wait("video 10 complete") { store.memory(id10)?.analysisStage == .complete && store.analyzing.isEmpty }

        print("H. model unavailable in background → no false 'no body', retried later")
        UIApplication.shared.applicationState = .background
        FakeEnv.failInferenceAt = 40
        let id5 = try await store.saveRecording(url: try makeVideo("asym_left_arm_20w", "recording-5.mov"), userInitiated: false)
        await wait("interrupted and suspended") { store.analysisSuspended && store.currentJob == nil }
        check(store.memory(id5)?.analysisError == nil && store.memory(id5)?.report == nil, "no error, nothing stored")
        UIApplication.shared.applicationState = .active
        FakeEnv.failInferenceAt = nil
        store.appDidBecomeActive()
        await wait("video 5 complete") { store.memory(id5)?.analysisStage == .complete && store.analyzing.isEmpty }

        print("I. broken video → Retry")
        let bad = LocalFiles.url("broken.mov")
        try "fixture:does_not_exist:30".write(to: bad, atomically: true, encoding: .utf8)
        let id6 = try await store.saveRecording(url: bad)
        await wait("error shown") { store.memory(id6)?.analysisError != nil && store.analyzing.isEmpty }
        store.analyze(id6)
        check(store.memory(id6)?.analysisError == nil, "retry clears the error at once")
        await wait("error shown again") { store.memory(id6)?.analysisError != nil && store.analyzing.isEmpty }

        print("J. new rules after an app update: observations recomputed once, no loop")
        store.rulesFingerprint = "previous-version"
        store.resumePending()
        await wait("queue drains", timeout: 60) { store.currentJob == nil && store.pendingIDs.isEmpty }
        store.rulesFingerprint = store.ruleBook?.fingerprint
        store.resumePending()
        await wait("queue drains again") { store.currentJob == nil && store.pendingIDs.isEmpty }

        print("K. BGProcessingTask runs queued work while charging")
        store.setContext(.supine, for: id1)                          // something cheap to do
        var deferred = store.memory(id2)!
        deferred.analysisStage = .quick; deferred.detailDeferred = nil
        try store.update(deferred)
        store.suspendAnalysis()
        let task = BGProcessingTask(identifier: BackgroundWork.processingIdentifier)
        BGTaskScheduler.shared.handlers[BackgroundWork.processingIdentifier]?(task)
        await wait("processing task completed") { task.completed == true }
        check(store.memory(id2)?.analysisStage == .complete, "queued detail finished in the processing task")

        print("M. model error in the foreground → shown once, no retry loop")
        FakeEnv.failInferenceAt = 40
        let id7 = try await store.saveRecording(url: try makeVideo("head_pref_right", "recording-7.mov"))
        await wait("foreground interruption shown as error") { store.memory(id7)?.analysisError != nil && store.analyzing.isEmpty && store.currentJob == nil }
        let quickRuns = FakeEnv.runs.filter { $0.id == "recording-7.mov" }.count
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(FakeEnv.runs.filter { $0.id == "recording-7.mov" }.count == quickRuns && quickRuns == 1, "ran once")
        FakeEnv.failInferenceAt = nil

        print("N. two quick position changes → the last one wins")
        store.setContext(.prone, for: id2)
        store.setContext(.sitting, for: id2)
        await wait("observations for 'sitting'") { store.memory(id2)?.motor?.contextTag == "sitting" && !store.refreshing.contains(id2) }

        print("O. delete during the detail pass, and launch cleanup of orphaned pose data")
        let id8 = try await store.saveRecording(url: try makeVideo("atnr_30w", "recording-8.mov"))
        await wait("video 8 detail running") { store.monitor.progress[id8]?.phase == .detail && (store.monitor.progress[id8]?.fraction ?? 0) > 0.65 }
        try store.deleteMemory(id8)
        await wait("queue idle") { store.currentJob == nil && store.analyzing.isEmpty }
        try? await Task.sleep(nanoseconds: 400_000_000)
        check(PoseFiles.all(id8).allSatisfy { !LocalFiles.exists($0) }, "no checkpoint or track left after delete")
        let stray = UUID()
        try Data([1, 2, 3]).write(to: LocalFiles.url(PoseFiles.raw(stray)))
        try Data([1]).write(to: LocalFiles.url("\(stray).jpg"))
        await store.recoverRecordings()
        check(!LocalFiles.exists(PoseFiles.raw(stray)) && !LocalFiles.exists("\(stray).jpg"), "orphaned derived files removed at launch")
        check(store.album.memories.allSatisfy { m in m.poseStorage == nil || LocalFiles.exists(PoseFiles.raw(m.id)) }, "known memories' tracks kept")

        print("R. analysing again keeps the earlier analysis until the new one is saved (AnalysisSafekeeping)")
        let root = LocalFiles.root
        let idR = try await store.saveRecording(url: try makeVideo("baseline_30fps", "recording-r.mov"), context: .supine)
        await wait("video R complete") { store.memory(idR)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty }
        let earlierR = store.memory(idR)!
        let trackBefore = try Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))
        FakeEnv.failInferenceAt = 40
        store.error = nil
        store.reanalyze(idR)
        check(AnalysisSafekeeping.journal(idR, root: root)?.state == .staged, "the earlier analysis is set aside, not deleted")
        check(store.memory(idR)?.poseStorage == nil && store.memory(idR)?.report == nil, "its results cleared for the new analysis")
        await wait("the new analysis failed") { store.currentJob == nil && store.analyzing.isEmpty && store.memory(idR)?.poseStorage != nil }
        let restoredR = store.memory(idR)!
        check(restoredR.report == earlierR.report && restoredR.motor == earlierR.motor && restoredR.analysisStage == earlierR.analysisStage
              && restoredR.poseEstimator == earlierR.poseEstimator && restoredR.kinematics == earlierR.kinematics, "a failed re-analysis puts the earlier results back")
        check((try? Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))) == trackBefore, "…and its pose track, unchanged")
        check(restoredR.analysisError == nil && restoredR.reanalysisFailedAt != nil && store.error != nil, "no error on the video, the person is told")
        check(!AnalysisSafekeeping.exists(idR, root: root), "nothing left aside")
        let runsAfterFailure = FakeEnv.runs.filter { $0.id == "recording-r.mov" }.count
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && FakeEnv.runs.filter { $0.id == "recording-r.mov" }.count == runsAfterFailure, "not tried again by itself")
        FakeEnv.failInferenceAt = nil
        store.reanalyze(idR)
        check(store.memory(idR)?.reanalysisFailedAt == nil, "asking again clears the mark")
        await wait("re-analysis complete") { store.memory(idR)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty }
        check(!AnalysisSafekeeping.exists(idR, root: root) && LocalFiles.exists(PoseFiles.processed(idR)), "a re-analysis that works replaces the earlier one")

        print("R2. launch recovery of an interrupted re-analysis")
        let kept = store.memory(idR)!
        let keptTrack = try Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))
        try AnalysisSafekeeping.setAside(idR, names: PoseFiles.all(idR), record: LocalFiles.jsonEncoder().encode(kept), root: root)
        check(!LocalFiles.exists(PoseFiles.processed(idR)), "closed while setting aside (files moved, album not changed)")
        store.recoverKeptAnalyses()
        check(store.memory(idR) == kept && (try? Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))) == keptTrack
              && !AnalysisSafekeeping.exists(idR, root: root), "staging: everything back as it was")
        check(store.keepEarlierAnalysis(idR) && store.memory(idR)?.poseStorage == nil, "closed after setting aside (album cleared)")
        store.recoverKeptAnalyses()
        check(AnalysisSafekeeping.journal(idR, root: root)?.state == .staged, "staged: kept for the analysis still to come")
        store.resumePending()
        await wait("analysed at launch") { store.memory(idR)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty }
        check(!AnalysisSafekeeping.exists(idR, root: root), "…and dropped once the new one is saved")
        let saved = store.memory(idR)!
        check(store.keepEarlierAnalysis(idR), "set aside again")
        try AnalysisSafekeeping.mark(idR, .restoring, root: root)
        try Data("half written".utf8).write(to: LocalFiles.url(PoseFiles.partial(idR)))
        store.recoverKeptAnalyses()
        let restored = store.memory(idR)!
        check(restored.poseStorage == saved.poseStorage && restored.report == saved.report && restored.reanalysisFailedAt != nil
              && !LocalFiles.exists(PoseFiles.partial(idR)) && !AnalysisSafekeeping.exists(idR, root: root),
              "restoring: put back at launch, leftovers removed")
        check(store.nextStep(for: restored) == nil, "and not analysed again by itself")

        print("R5. failures while setting aside and putting back (plan R-02: T02, T03)")
        // Analysed afresh first, so the video has a committed analysis generation.
        store.reanalyze(idR)
        await wait("video R analysed afresh") { store.memory(idR)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty }
        let committedR = store.memory(idR)!
        let committedTrack = try Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))
        check(committedR.analysisGeneration != nil, "a committed analysis has a generation")
        // T03: album.json cannot be written while the re-analysis starts: undone at once, no false success.
        let albumFile = LocalFiles.url("album.json")
        try FileManager.default.removeItem(at: albumFile)
        try FileManager.default.createDirectory(at: albumFile, withIntermediateDirectories: true)
        try Data([1]).write(to: albumFile.appendingPathComponent("blocker"))
        store.error = nil
        let runsBeforeT03 = FakeEnv.runs.count
        store.reanalyze(idR)
        check(store.error != nil && store.currentJob == nil && !store.analyzing.contains(idR) && FakeEnv.runs.count == runsBeforeT03,
              "T03: the album cannot be saved: the re-analysis does not start, and the person is told")
        let undone = store.memory(idR)!
        check(undone.report == committedR.report && undone.analysisGeneration == committedR.analysisGeneration
              && (try? Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))) == committedTrack,
              "T03: the committed results and track are back in place")
        check(AnalysisSafekeeping.journal(idR, root: root)?.state == .restoring,
              "T03: the kept folder stays until the album with the results is on disk")
        try FileManager.default.removeItem(at: albumFile)
        check(store.flushToDisk(), "the album is written once it can be")
        store.recoverKeptAnalyses()                                        // the next launch
        check(!AnalysisSafekeeping.exists(idR, root: root) && store.memory(idR)?.report == committedR.report
              && (try? Data(contentsOf: LocalFiles.url(PoseFiles.processed(idR)))) == committedTrack,
              "T03: the next launch verifies it is back, then drops the kept folder")
        // T02: a move fails while setting aside, and so does moving a file back.
        let faulty = FailingSafekeepingFS()
        let firstName = PoseFiles.raw(idR)                                 // the first of PoseFiles.all to be set aside
        var forward = 0
        faulty.fail = { op, from, to in
            guard op == "move" else { return false }
            if to?.deletingLastPathComponent().lastPathComponent == idR.uuidString {
                forward += 1
                return forward == 2                                         // the second file cannot be set aside…
            }
            return from.lastPathComponent == firstName && to?.deletingLastPathComponent().path == root.path   // …nor the first put back
        }
        AnalysisSafekeeping.fileSystem = faulty
        store.error = nil
        store.reanalyze(idR)
        AnalysisSafekeeping.fileSystem = LiveSafekeepingFileSystem()
        check(store.keptAnalysisProblems.contains(idR) && store.error != nil && store.currentJob == nil,
              "T02: setting aside failed and could not be undone: not analysed, listed as a problem, the person is told")
        check(FileManager.default.fileExists(atPath: AnalysisSafekeeping.folder(idR, root: root).appendingPathComponent(firstName).path)
              && AnalysisSafekeeping.journal(idR, root: root)?.state == .staging,
              "T02: the file that could not go back is still aside, with its journal")
        check(store.nextStep(for: store.memory(idR)!) == nil, "T02: no analysis runs over it")
        store.reanalyze(idR)                                                // asking again is the retry
        await wait("queue idle after asking again") { store.currentJob == nil && store.analyzing.isEmpty }
        check(!store.keptAnalysisProblems.contains(idR) && !AnalysisSafekeeping.exists(idR, root: root)
              && LocalFiles.exists(firstName) && store.memory(idR)?.analysisStage == .complete,
              "T02: retried on a working disk: put back, then analysed again normally")

        print("R3. deleting while album.json cannot be written: the files wait for the album")
        let idD = try await store.saveRecording(url: try makeVideo("baseline_30fps", "recording-d.mov"), context: .supine)
        await wait("video D complete") { store.memory(idD)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty }
        check(store.flushToDisk(), "album on disk")
        let albumURL = LocalFiles.url("album.json")
        try FileManager.default.removeItem(at: albumURL)
        try FileManager.default.createDirectory(at: albumURL, withIntermediateDirectories: true)
        try Data([1]).write(to: albumURL.appendingPathComponent("blocker"))
        store.error = nil
        try store.deleteMemory(idD)
        try? await Task.sleep(nanoseconds: 400_000_000)
        check(store.memory(idD) == nil && LocalFiles.exists("recording-d.mov") && LocalFiles.exists(PoseFiles.processed(idD)),
              "removed from the album, its files kept while the album cannot be saved")
        check(store.error != nil, "the person is told that changes could not be saved")
        try FileManager.default.removeItem(at: albumURL)
        check(store.flushToDisk(), "saved once it can be")
        let onDisk = try LocalFiles.jsonDecoder().decode(Album.self, from: Data(contentsOf: albumURL))
        check(!onDisk.memories.contains { $0.id == idD } && onDisk.deletedFiles?.contains("recording-d.mov") == true,
              "on disk: the recording gone, its name kept for the cleanup")
        await store.recoverRecordings()
        check(!LocalFiles.exists("recording-d.mov") && !LocalFiles.exists(PoseFiles.processed(idD)), "erased at the next launch")
        check(store.album.deletedFiles?.contains("recording-d.mov") != true, "its name dropped once erased")

        print("R4. launch cleanup: hand tracks and moment pictures nothing uses")
        let strayHands = UUID()
        try Data([1]).write(to: LocalFiles.url(PoseFiles.hands(strayHands)))
        let oldPicture = "moment-\(UUID()).jpg", newPicture = "moment-\(UUID()).jpg", usedPicture = "moment-\(UUID()).jpg"
        for name in [oldPicture, newPicture, usedPicture] { try Data([1]).write(to: LocalFiles.url(name)) }
        for name in [oldPicture, usedPicture] {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-300)], ofItemAtPath: LocalFiles.url(name).path)
        }
        var withPicture = store.album
        withPicture.moments.append(Moment(memoryID: idR, title: "kept", date: Date(), start: 0, end: 1, thumbnail: usedPicture))
        try store.commit(withPicture)
        await store.recoverRecordings()
        check(!LocalFiles.exists(PoseFiles.hands(strayHands)), "a hand track of no recording is removed")
        check(!LocalFiles.exists(oldPicture) && LocalFiles.exists(newPicture) && LocalFiles.exists(usedPicture),
              "an old unused moment picture is removed; a new one and a used one stay")

        print("P. video dates: days old, birthday edits, back to the filmed date, imports without a date")
        var d1 = store.memory(id1)!
        check(d1.dateOrigin == .recorded && d1.capturedDate == d1.date && !d1.needsDate, "recorded in the app: the recording time")
        let filmed = d1.date
        var withMoment = store.album
        let momentID = UUID()
        withMoment.moments.append(Moment(id: momentID, memoryID: id1, title: "kick", date: filmed, start: 0, end: 1))
        try store.commit(withMoment)
        let born = Calendar.current.startOfDay(for: store.album.person!.birthday)
        try store.setDate(.daysOld(days: 20), for: id1)
        d1 = store.memory(id1)!
        let expected = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: 20, to: born)!)!
        check(d1.date == expected && d1.dateSetting == .daysOld(days: 20) && d1.capturedDate == filmed, "20 days old → birthday + 20 days, filming date kept")
        check(store.album.moments.first { $0.id == momentID }?.date == expected, "its moment moved with it")
        await wait("observations re-checked for the new age") {
            guard let m = store.memory(id1), let a = m.motor?.ageWeeks else { return false }
            return abs(a - store.album.person!.analysisWeeks(on: m.date)) < 0.05 && !store.refreshing.contains(id1)
        }
        var shifted = store.album.person!
        shifted.birthday = shifted.birthday.addingTimeInterval(2 * 86_400)
        try store.setPerson(shifted)
        check(store.memory(id1)!.date == Calendar.current.date(byAdding: .day, value: 2, to: expected)!, "birthday edit moves age-based dates")
        try store.setDate(.exact(date: filmed.addingTimeInterval(-86_400)), for: id2)
        let exactDate = store.memory(id2)!.date
        var back = store.album.person!
        back.birthday = back.birthday.addingTimeInterval(-2 * 86_400)
        try store.setPerson(back)
        check(store.memory(id2)!.date == exactDate, "exact days don't follow the birthday")
        try store.setDate(nil, for: id1)
        d1 = store.memory(id1)!
        check(d1.date == filmed && d1.dateSetting == nil, "back to the date from the video")
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("staged-\(UUID().uuidString).mov")
        let t9 = try PoseBinary.decode(Data(contentsOf: FakeEnv.fixtures.appendingPathComponent("baseline_30fps.mgpose")))
        try "fixture:baseline_30fps:\(t9.header.durationSeconds)".write(to: staged, atomically: true, encoding: .utf8)
        let undatedID = try await store.importStagedVideo(from: staged)
        check(store.memory(undatedID)!.needsDate && store.memory(undatedID)!.dateOrigin == .unknown, "import without a date asks for one")
        try store.setDate(.aboutWeeks(weeks: 3), for: undatedID)
        check(!store.memory(undatedID)!.needsDate && store.memory(undatedID)!.dateIsApproximate, "rough date set")
        let datedStaged = FileManager.default.temporaryDirectory.appendingPathComponent("staged-\(UUID().uuidString).mov")
        try "fixture:baseline_30fps:\(t9.header.durationSeconds)".write(to: datedStaged, atomically: true, encoding: .utf8)
        let when = Date().addingTimeInterval(-3 * 86_400)
        let datedID = try await store.importStagedVideo(from: datedStaged, recordedDate: when)
        check(store.memory(datedID)!.date == when && store.memory(datedID)!.dateOrigin == .metadata, "import with a date in the file keeps it")
        await wait("imports analysed") { store.currentJob == nil && store.analyzing.isEmpty }

        print("K2. pause, only while charging, notifications (LocalStore+Background.swift)")
        UserDefaults.standard.set(true, forKey: BackgroundPrefs.notify)      // as if the person tapped Notify me
        let processingRequests = { BGTaskScheduler.shared.submitted.filter { $0 is BGProcessingTaskRequest }.count }
        store.setAnalysisPaused(true)
        let pausedID = try await store.saveRecording(url: try makeVideo("baseline_30fps", "recording-paused.mov"), context: .supine)
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && store.memory(pausedID)?.poseStorage == nil, "paused: a new video waits")
        check(store.processingItems().contains { $0.id == pausedID && $0.isActive }, "paused: the panel lists it as waiting")
        check(store.monitor.progress[pausedID]?.paused == true, "paused: its progress says so")
        let before = processingRequests()
        store.appDidEnterBackground()
        check(processingRequests() == before, "paused: no background task asked of iOS")
        UIApplication.shared.applicationState = .background
        store.setAnalysisPaused(false)
        await wait("continued after Continue") {
            store.memory(pausedID)?.analysisStage == .complete && store.currentJob == nil && store.analyzing.isEmpty
        }
        let done = UNUserNotificationCenter.current().history.filter { $0.identifier == AnalysisNotifier.doneID }
        check(done.count == 1, "one notification when the batch is analysed in the background")
        let text = done.map { "\($0.content.titleText) \($0.content.bodyText)" }.joined()
        check(!text.contains(where: \.isNumber), "the notification shows no number (no result)")
        UIApplication.shared.applicationState = .active
        store.appDidBecomeActive()
        check(UNUserNotificationCenter.current().delivered.isEmpty, "opening the app clears the notification")
        UIDevice.current.batteryState = .unplugged
        store.setAnalyseOnlyWhileCharging(true)
        check(UIDevice.current.isBatteryMonitoringEnabled && store.waitingForPower, "only while charging: unplugged waits")
        let chargeID = try await store.saveRecording(url: try makeVideo("baseline_30fps", "recording-charge.mov"), context: .supine)
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.memory(chargeID)?.poseStorage == nil && store.currentJob == nil, "only while charging: nothing runs unplugged")
        UIDevice.current.batteryState = .charging
        // Posted from another thread, as the system may: on Linux, Foundation waits for a `queue: .main` observer,
        // so a post from the main actor itself would never return (Apple's Foundation does not wait).
        let batteryChanged = UIDevice.batteryStateDidChangeNotification
        await Task.detached { NotificationCenter.default.post(name: batteryChanged, object: nil) }.value
        await wait("analysed once charging") { store.memory(chargeID)?.analysisStage == .complete && store.analyzing.isEmpty }
        store.setAnalyseOnlyWhileCharging(false)
        check(UNUserNotificationCenter.current().history.filter { $0.identifier == AnalysisNotifier.doneID }.count == 1,
              "no notification while MoveWell is open")

        print("M. a recorded exercise's video: registered once, analysis pinned to InstantHMR (Pose Control plan §8–9)")
        let segID = UUID()
        let link = ExerciseLink(sessionID: UUID(), attemptID: UUID(), segmentID: segID, exerciseID: "deskbreak_neck_nod")
        store.setCaptureActive(true)                                   // the session keeps the camera
        let exURL = try makeVideo("baseline_30fps", ExerciseSessionStore.videoName(segID))
        let exFirst = try await store.registerRecording(id: segID, url: exURL, exercise: link)
        let exAgain = try await store.registerRecording(id: segID, url: exURL, exercise: link)
        check(exFirst == segID && exAgain == segID && store.album.memories.filter { $0.id == segID }.count == 1,
              "CAP-05: registered once, under the recorder's ID, however often asked")
        let em = store.memory(segID)!
        check(em.exercise == link && em.analysisPin?.purpose == .exerciseMovementReview &&
              PoseEngine.isInstantHMR(em.analysisPin?.estimatorID), "the exercise link, and the analysis pinned to InstantHMR")
        check(PoseEngine.current == .yolo, "(here Settings' engine is YOLO: no InstantHMR model in this build)")
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && store.memory(segID)?.poseStorage == nil, "HMR-03: nothing is analysed while the session keeps the camera")
        store.setCaptureActive(false)
        try? await Task.sleep(nanoseconds: 300_000_000)
        await wait("queue idle after the session") { store.currentJob == nil && store.analyzing.isEmpty }
        var exHeld = store.memory(segID)!
        check(exHeld.analysisPin?.blocked == .modelUnavailable && exHeld.poseStorage == nil && exHeld.poseEstimator == nil && exHeld.report == nil,
              "HMR-01/02: without its model the pinned 3D analysis waits with its reason; no 2D result stands in for it")
        check(!FakeEnv.runs.contains { $0.id == ExerciseSessionStore.videoName(segID) }, "HMR-01: no other engine ran on the video")
        // Asked again with the hold lifted: the quick pass itself refuses to run another engine.
        exHeld.analysisPin?.blocked = nil
        try store.update(exHeld)
        store.analyze(segID, userInitiated: false)
        await wait("pinned quick pass refused") { store.currentJob == nil && store.memory(segID)?.analysisPin?.blocked != nil }
        check(store.memory(segID)?.analysisPin?.blocked == .modelUnavailable && store.memory(segID)?.poseStorage == nil &&
              store.memory(segID)?.analysisError == nil, "HMR-02: the quick pass holds it again, with no error and no result")
        check(!FakeEnv.runs.contains { $0.id == ExerciseSessionStore.videoName(segID) }, "HMR-02: still no other engine")
        check(!store.memoriesNeedingReanalysis().contains(segID) && !store.needsEngineUpgrade(store.memory(segID)!), "a pinned video is not re-analysed when Settings' engine changes")

        print("S. analysis when asked (Services/AnalysisRequests.swift): nothing reads a video until the person asks")
        store.setAnalyseAutomatically(false)
        check(!store.analyseAutomatically && !UserDefaults.standard.bool(forKey: AnalysisRequests.automaticKey), "switched off, and kept")
        let runsN = FakeEnv.runs.count
        let askA = try await store.saveRecording(url: try makeVideo("baseline_30fps", "ask-a.mov"), context: .supine)
        let askB = try await store.saveRecording(url: try makeVideo("baseline_30fps", "ask-b.mov"), context: .supine)
        let askOld = try await store.saveRecording(url: try makeVideo("rhythmic_kicking_bilateral", "ask-old.mov"),
                                                   recordedDate: Date().addingTimeInterval(-9 * 86_400), context: .supine)
        try? await Task.sleep(nanoseconds: 400_000_000)
        check(store.currentJob == nil && store.analyzing.isEmpty && store.pendingIDs.isEmpty, "saved videos are not queued")
        check([askA, askB, askOld].allSatisfy { store.memory($0)?.poseStorage == nil && store.memory($0)?.analysisError == nil } && FakeEnv.runs.count == runsN,
              "no pass ran on them, and nothing is marked as failed")
        check(store.memory(askA)?.thumbnail == "\(askA).jpg", "the video is saved with its thumbnail all the same")
        check([askA, askB, askOld].allSatisfy { store.analysisState(of: store.memory($0)!) == .toAnalyse }, "each says it is to analyse")
        let beforeN = processingRequests()
        UIApplication.shared.applicationState = .background
        store.appDidEnterBackground()
        check(processingRequests() == beforeN && !store.hasQueuedWork, "iOS is not asked for background time for videos nobody asked for")
        UIApplication.shared.applicationState = .active
        store.appDidBecomeActive()
        store.resumePending()
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && store.analyzing.isEmpty && FakeEnv.runs.count == runsN, "opening MoveWell again starts nothing")
        var days = store.analysisDays()
        // Today's videos whose analysis failed in the sections above: the broken file (I) and the one the model failed on (M).
        let failedToday = store.album.memories.filter { $0.analysisError != nil && Calendar.current.isDateInToday($0.date) }.map(\.id)
        check(Set(failedToday) == [id6, id7], "(two videos failed earlier today: the broken file and the one the model failed on)")
        check(days.count == 2 && days[0].toAnalyse == 2 && days[0].failed == 2 && days[1].request == [askOld],
              "the days with something to analyse: today (two, and the two that failed before), and nine days ago (\(days.map { "\($0.toAnalyse)+\($0.failed)" }))")
        check(Set(days[0].request) == Set(failedToday + [askA, askB]) && Array(days[0].request.suffix(2)) == [askA, askB],
              "today's request: what is to analyse and what failed, oldest first")

        store.analyze(askA)                                              // one video, from its own page
        check(store.analysisAsked == [askA] && AnalysisRequests.loadAsked() == [askA], "asking for one video is remembered, on disk too")
        check(store.analysisState(of: store.memory(askA)!) == .inProgress, "… and it says it is in progress")
        await wait("the one video asked for is analysed") { store.memory(askA)?.analysisStage == .complete && store.analyzing.isEmpty && store.currentJob == nil }
        check(store.memory(askB)?.poseStorage == nil && store.memory(askOld)?.poseStorage == nil, "… and only that one")
        check(store.analysisAsked.isEmpty && AnalysisRequests.loadAsked().isEmpty, "finished: no longer asked for")

        let asked = store.analyzeDay(containing: Date())                 // "Analyse this day"
        check(asked == 3 && store.analysisAsked == [askB, id6, id7], "Analyse this day asks for what is left of today: the video to analyse and the two that failed before")
        check(store.monitor.batch?.total == 3, "… as one batch (one progress)")
        check(store.memory(id6)?.analysisError == nil && store.memory(id7)?.analysisError == nil, "the failed ones are tried again")
        await wait("today's videos analysed", timeout: 240) {
            store.memory(askB)?.analysisStage == .complete && store.memory(id7)?.analysisStage == .complete &&
                store.memory(id6)?.analysisError != nil && store.analyzing.isEmpty && store.currentJob == nil
        }
        check(store.memory(id7)?.analysisError == nil, "the one the model had failed on is analysed now; the broken file failed again")
        check(store.memory(askOld)?.poseStorage == nil && !FakeEnv.runs.contains { $0.id == "ask-old.mov" }, "another day's video is left alone")
        days = store.analysisDays()
        check(days.count == 1 && days[0].request == [askOld], "the card now lists only the other day (a day whose only unfinished video failed is not listed)")
        check(store.analysisAsked.isEmpty, "nothing stays asked for: the broken video failed again and waits for the person")
        check(store.analyzeDay(containing: Date().addingTimeInterval(40 * 86_400)) == 0 && store.currentJob == nil, "a day without videos: nothing to ask")

        // Stopped by iOS half-way: what was asked for carries on by itself.
        store.analyze(askOld)
        await wait("its full-rate pass is running") { store.monitor.progress[askOld]?.phase == .detail && (store.monitor.progress[askOld]?.fraction ?? 0) > 0.65 }
        UIApplication.shared.applicationState = .background
        BGTaskScheduler.shared.lastContinued?.expirationHandler?()
        await wait("stopped by iOS") { store.analysisSuspended && store.currentJob == nil }
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(store.memory(askOld)?.analysisStage == .quick && AnalysisRequests.loadAsked() == [askOld] && store.hasQueuedWork,
              "stopped half-way: still asked for (on disk too), and iOS is asked for time")
        UIApplication.shared.applicationState = .active
        store.appDidBecomeActive()
        await wait("it carries on without being asked again") { store.memory(askOld)?.analysisStage == .complete && store.analyzing.isEmpty && store.currentJob == nil }
        check(store.analysisAsked.isEmpty && store.analysisDays().isEmpty, "everything asked for is analysed: no day is listed")

        // The switch in Settings, both ways.
        store.setAnalyseAutomatically(true)
        let autoID = try await store.saveRecording(url: try makeVideo("rhythmic_kicking_bilateral", "auto-on.mov"), context: .supine)
        check(store.analyzing.contains(autoID) && !store.analysisAsked.contains(autoID), "automatic: a saved video is queued at once, without having been asked for")
        await wait("its full-rate pass is running") { store.monitor.progress[autoID]?.phase == .detail && (store.monitor.progress[autoID]?.fraction ?? 0) > 0.65 }
        let told = UNUserNotificationCenter.current().history.filter { $0.identifier == AnalysisNotifier.doneID }.count
        UIApplication.shared.applicationState = .background              // so that a finished batch would be announced
        store.setAnalyseAutomatically(false)
        await wait("switched off: what nobody asked for stops") { store.currentJob == nil && store.analyzing.isEmpty }
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(store.memory(autoID)?.analysisStage == .quick && LocalFiles.exists(PoseFiles.partial(autoID)), "… keeping what it has, with a checkpoint")
        check(UNUserNotificationCenter.current().history.filter { $0.identifier == AnalysisNotifier.doneID }.count == told,
              "no “videos are analysed” for a video that was stopped")
        UIApplication.shared.applicationState = .active
        store.appDidBecomeActive()
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && store.memory(autoID)?.analysisStage == .quick, "… and it stays stopped")
        check(store.analysisDays().first?.toAnalyse == 1 && store.analysisDays().first?.request == [id6, autoID],
              "it is listed as to analyse (its full-rate pass is missing); the day's request still has the broken file")
        check(store.analyzeDay(containing: Date()) == 2, "asked for with its day")
        await wait("it goes on from the checkpoint") { store.memory(autoID)?.analysisStage == .complete && store.analyzing.isEmpty && store.currentJob == nil }
        let resumed = FakeEnv.runs.filter { $0.id == "auto-on.mov" && $0.pass == "detail" }
        check(resumed.count >= 2 && resumed.last!.skipped > 0, "resumed, not started over (runs: \(resumed.map { "\($0.frames)/skip \($0.skipped)" }))")

        // A recorded exercise's segment is saved the same way: it waits for its day.
        let waitSeg = UUID()
        let waitLink = ExerciseLink(sessionID: UUID(), attemptID: UUID(), segmentID: waitSeg, exerciseID: "deskbreak_neck_nod")
        _ = try await store.registerRecording(id: waitSeg, url: try makeVideo("baseline_30fps", ExerciseSessionStore.videoName(waitSeg)), exercise: waitLink)
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(store.currentJob == nil && !store.analyzing.contains(waitSeg) && store.memory(waitSeg)?.analysisPin != nil,
              "a recorded exercise's video is registered with its pinned analysis and not queued")
        // A deleted video is forgotten.
        let gone = try await store.saveRecording(url: try makeVideo("baseline_30fps", "ask-gone.mov"), context: .supine)
        store.setAnalysisPaused(true)
        store.analyze(gone)
        check(store.analysisAsked.contains(gone), "asked for while paused: it waits")
        try store.deleteMemory(gone)
        store.setAnalysisPaused(false)
        try? await Task.sleep(nanoseconds: 300_000_000)
        check(!store.analysisAsked.contains(gone) && !AnalysisRequests.loadAsked().contains(gone) && store.currentJob == nil, "deleted: no longer asked for")

        print("L. album on disk matches memory")
        store.flushToDisk()
        let disk = try JSONDecoder().decode(Album.self, from: Data(contentsOf: LocalFiles.url("album.json")))
        check(disk.memories.count == store.album.memories.count && disk.memories.map(\.analysisStage) == store.album.memories.map(\.analysisStage), "album.json up to date")
        check(disk.memories.allSatisfy { $0.motor == nil || $0.motor?.rulesFingerprint != nil }, "summaries stored")
        let bytes = LocalFiles.storageBytes()
        print("  storage:", bytes, "bytes;", store.album.memories.count, "memories")
        print("STORE HARNESS OK")
    }
}
