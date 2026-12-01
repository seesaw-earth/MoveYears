// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Release reliability, checked without iOS (Checks/linux/run.sh), with failures injected:
//   - AlbumWriter: a write that fails keeps its snapshot, is retried, is reported once; a newer snapshot replaces it.
//   - AnalysisSafekeeping: the earlier analysis set aside during a re-analysis comes back — or goes — correctly after
//     a crash at every step, and never leaves the album folder.
//   - The public build never scores a video estimate (DisplayPolicy without MOVEWELL_RESEARCH, CheckSummary).
//   - reliability_faults.swift: SHA-256 against FIPS 180-4's examples; the kept analysis with failures injected into
//     its file operations (a set-aside whose rollback also fails, lost or changed kept files, unusable journals) and a
//     simulated termination after every single file operation of a re-analysis, each followed by two launches.
//   - reliability_gates.swift: the unattended tier with unknown answers, the formal scoring gate, tapping attempts.
import Foundation

nonisolated(unsafe) var passed = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line, file: String = #fileID) {
    guard ok() else { print("✗ \(what) (\(file):\(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

/// CheckSummary.init?(store:) reads the store; the real one is not built here.
@MainActor final class LocalStore { var album = Album() }

@main struct ReliabilityHarness {
    @MainActor static func main() throws {
        try albumWriter()
        try digest()
        try safekeeping()
        try safekeepingFaults()
        try safekeepingCrashPoints()
        try gates()
        try publicBuild()
        print("reliability: \(passed) checks passed")
    }

    // MARK: album writes

    static func albumWriter() throws {
        try LocalFiles.prepare()
        let name = "writer-check.json"
        let target = LocalFiles.url(name)
        let errors = Counter()
        let writer = AlbumWriter(filename: name, retryDelay: { _ in 0.05 }) { _ in errors.add() }
        // A directory where the file should be: every write fails until it goes (a full or failing disk).
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data([1]).write(to: target.appendingPathComponent("blocker"))
        var first = Album(); first.deletedFiles = ["first"]
        writer.submit(first)
        check(!writer.flushNow() && writer.hasPending, "a failed write is kept pending, not dropped")
        check(errors.value == 1, "the failure is reported")
        Thread.sleep(forTimeInterval: 0.3)
        check(writer.hasPending && errors.value == 1, "retried by itself, reported once per run of failures")
        var second = Album(); second.deletedFiles = ["second"]
        writer.submit(second)
        check(!writer.flushNow() && errors.value == 1, "still failing: not reported again")
        try FileManager.default.removeItem(at: target)
        Thread.sleep(forTimeInterval: 0.5)
        check(!writer.hasPending, "written by a retry once the disk works")
        let disk = try LocalFiles.jsonDecoder().decode(Album.self, from: Data(contentsOf: target))
        check(disk.deletedFiles == ["second"], "the newer snapshot replaced the failed one")
        check(writer.flushNow(), "flushNow: everything is on disk")
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data([1]).write(to: target.appendingPathComponent("blocker"))
        writer.submit(first)
        check(!writer.flushNow() && errors.value == 2, "a new run of failures is reported again")
        try FileManager.default.removeItem(at: target)
        check(writer.flushNow() && !writer.hasPending, "flushNow writes the pending one itself")
        try? FileManager.default.removeItem(at: target)
    }

    // MARK: the earlier analysis, kept during a re-analysis

    static func safekeeping() throws {
        typealias S = AnalysisSafekeeping
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("safekeeping-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        func put(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        func read(_ name: String) -> String? { (try? Data(contentsOf: root.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) } }
        let id = UUID()
        let names = ["\(id).mgpose", "\(id).raw.mgpose", "\(id).motor.json", "\(id).hmr3d", "\(id).hands"]
        let record = Data(#"{"note":"old results"}"#.utf8)

        // Recovery rules
        check(S.recovery(.staging, memoryExists: true, memoryHasAnalysis: true) == .restore, "staging (crash while setting aside): put back")
        check(S.recovery(.staging, memoryExists: true, memoryHasAnalysis: false) == .restore, "staging with the album already cleared: put back")
        check(S.recovery(.staged, memoryExists: true, memoryHasAnalysis: false) == .keep, "staged, re-analysis still to come: keep")
        check(S.recovery(.staged, memoryExists: true, memoryHasAnalysis: true) == .discard, "staged, newer results saved: drop")
        check(S.recovery(.restoring, memoryExists: true, memoryHasAnalysis: false) == .restore, "restoring: finish putting back")
        check([S.State.staging, .staged, .restoring].allSatisfy { S.recovery($0, memoryExists: false, memoryHasAnalysis: false) == .discard },
              "the memory was deleted: drop")

        // Set aside
        for n in names.prefix(4) { try put(n, "old " + n) }                 // no hand track for this video
        let j = try S.setAside(id, names: names + ["../escape", "sub/dir", ".hidden", ""], record: record, root: root)
        check(j.state == .staging && j.files == Array(names.prefix(4)) && j.record == record, "journal: the files that exist, the record")
        check(names.allSatisfy { read($0) == nil } && S.exists(id, root: root), "files moved aside")
        check(S.journal(id, root: root) == j, "journal read back (dates included)")
        try S.mark(id, .staged, root: root)
        check(S.journal(id, root: root)?.state == .staged, "staged")
        check(S.pending(root: root).map(\.id) == [id] && S.pending(root: root).first?.empty == false, "listed at launch")

        // The new analysis wrote files, then failed: put back
        try put("\(id).mgpose", "new, half written")
        try put("\(id).partial.mgpose", "new checkpoint")
        try put("\(id).hands", "new hand track")
        try S.mark(id, .restoring, root: root)
        try S.putBack(id, current: names + ["\(id).partial.mgpose"], root: root)
        check(names.prefix(4).allSatisfy { read($0) == "old " + $0 }, "earlier files back, replacing the new ones")
        check(read("\(id).partial.mgpose") == nil && read("\(id).hands") == nil, "what only the failed analysis wrote is removed")
        try S.putBack(id, current: names, root: root)
        check(names.prefix(4).allSatisfy { read($0) == "old " + $0 }, "putting back again changes nothing (idempotent)")
        S.discard(id, root: root)
        check(!S.exists(id, root: root) && S.pending(root: root).isEmpty, "dropped")

        // Crash half-way through setting aside: two files moved, the rest not yet
        try S.setAside(id, names: names, record: record, root: root)
        let folder = S.folder(id, root: root)
        for n in names.prefix(4).suffix(2) { try fm.moveItem(at: folder.appendingPathComponent(n), to: root.appendingPathComponent(n)) }
        check(S.journal(id, root: root)?.state == .staging, "interrupted while staging")
        try S.putBack(id, current: [], root: root)                           // recovery: .restore
        S.discard(id, root: root)
        check(names.prefix(4).allSatisfy { read($0) == "old " + $0 } && read("\(id).hands") == nil, "every file where it was")

        // Crash half-way through putting back
        try S.setAside(id, names: names, record: record, root: root)
        try S.mark(id, .restoring, root: root)
        try fm.moveItem(at: folder.appendingPathComponent(names[0]), to: root.appendingPathComponent(names[0]))
        try put(names[1], "new")
        try S.putBack(id, current: names, root: root)
        S.discard(id, root: root)
        check(names.prefix(4).allSatisfy { read($0) == "old " + $0 }, "finished after an interrupted put-back")

        // A folder already there is refused (the caller keeps or drops it first)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var refused = false
        do { try S.setAside(id, names: names, record: record, root: root) } catch { refused = true }
        check(refused && names.prefix(4).allSatisfy { read($0) == "old " + $0 }, "an existing kept folder is not set aside into")
        S.discard(id, root: root)
        // A move that fails half-way while setting aside (the last name collides with the journal): nothing changes
        try put(S.journalName, "a file of that name in the album folder")
        var threw = false
        do { try S.setAside(id, names: names + [S.journalName], record: record, root: root) } catch { threw = true }
        check(threw && !S.exists(id, root: root) && names.prefix(4).allSatisfy { read($0) == "old " + $0 }
              && read(S.journalName) == "a file of that name in the album folder", "a failed set-aside leaves everything as it was")
        try fm.removeItem(at: root.appendingPathComponent(S.journalName))

        // A folder without a journal (crash before it was written), and one whose journal is unreadable
        let bare = UUID()
        try fm.createDirectory(at: S.folder(bare, root: root), withIntermediateDirectories: true)
        let junk = UUID()
        try fm.createDirectory(at: S.folder(junk, root: root), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: S.folder(junk, root: root).appendingPathComponent(S.journalName))
        try Data("kept".utf8).write(to: S.folder(junk, root: root).appendingPathComponent("\(junk).mgpose"))
        let found = Dictionary(uniqueKeysWithValues: S.pending(root: root).map { ($0.id, $0) })
        check(found[bare]?.status == S.JournalStatus.none && found[bare]?.empty == true, "no journal, nothing moved: can be dropped")
        check(found[junk].map { if case .invalid = $0.status { return true } else { return false } } == true && found[junk]?.empty == false,
              "unreadable journal with files: left alone")
        var bad = false
        do { try S.putBack(junk, current: [], root: root) } catch { bad = true }
        check(bad && read("\(junk).mgpose") == nil && fm.fileExists(atPath: S.folder(junk, root: root).appendingPathComponent("\(junk).mgpose").path),
              "nothing is moved on an unreadable journal")
    }

    // MARK: the public build's restrictions

    @MainActor static func publicBuild() throws {
        check(!DisplayPolicy.showsMovementChecks && !DisplayPolicy.videoEstimatesScore, "public build: no movement checks, no scoring from video")
        let root = ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]!
        let std = try AssessmentStandards(data: Data(contentsOf: URL(fileURLWithPath: root + "/MoveWell/Assessment/Resources/standards.json")))
        var walk = WalkEstimate()
        walk.time_s = 4
        walk.speed_mps = 1
        var video = VideoEstimates(engine: "test")
        video.walk = walk
        let fromVideo = CheckRecord(date: Date(), kind: .walk4m, video: video)
        let timed = CheckRecord(date: Date(), kind: .walk4m, timed: TimedResult(seconds: 5))
        let summary = CheckSummary(std: std, person: nil, records: [fromVideo, timed])
        check(summary.scored(fromVideo) == nil, "a video estimate alone is not a result")
        check(summary.scored(timed) == 0.8, "the helper's timer is (4 m in 5 s)")
        check(summary.latest(.walk4m) == timed, "the latest scored walk is the timed one")
        var both = timed
        both.video = video
        check(summary.scored(both) == 0.8, "with both, only the timer counts")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.lock(); n += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return n }
}
