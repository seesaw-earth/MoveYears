// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The kept analysis (Services/AnalysisSafekeeping.swift) with failures injected into its file operations, and the
// SHA-256 it identifies kept files with. Plan R-02 / tests T02, T03, T10:
//   - a set-aside that fails, and whose rollback fails too: nothing kept is deleted, the journal survives, a later
//     recovery puts every file back byte for byte;
//   - putting back refuses, changing nothing, when a kept file is lost or not the one set aside;
//   - journals that cannot be used (another memory's, a newer version, unsafe or repeated names) are left alone;
//     version 1 journals are still read;
//   - a re-analysis (keep → clear → new files → fail and restore, or → commit and drop) "terminated" after every single
//     file operation, then launched twice: the earlier analysis or the new one is whole, never neither, and the second
//     launch changes nothing.
// Temporary folders only: no real album is touched.
import Foundation

/// File operations that fail on request, or stop for good after a number of changes (the app terminated: from then
/// on nothing reaches the disk).
final class FaultFileSystem: SafekeepingFileSystem {
    struct Injected: Error {}
    private let live = LiveSafekeepingFileSystem()
    /// Changes made so far (create, move, remove, write).
    private(set) var changes = 0
    /// Every change from this count on fails, and every read: the process is gone.
    var terminateAfter: Int?
    /// Fails one change: (operation, source, destination).
    var fail: ((String, URL, URL?) -> Bool)?
    var terminated: Bool { terminateAfter.map { changes >= $0 } ?? false }

    private func change(_ op: String, _ a: URL, _ b: URL? = nil, _ body: () throws -> Void) throws {
        if terminated { throw Injected() }
        if fail?(op, a, b) == true { throw Injected() }
        try body()
        changes += 1
    }
    func fileExists(_ url: URL) -> Bool { terminated ? false : live.fileExists(url) }
    func createDirectory(_ url: URL) throws { try change("mkdir", url) { try live.createDirectory(url) } }
    func move(_ from: URL, to: URL) throws { try change("move", from, to) { try live.move(from, to: to) } }
    func remove(_ url: URL) throws { try change("remove", url) { try live.remove(url) } }
    func read(_ url: URL) throws -> Data {
        if terminated { throw Injected() }
        return try live.read(url)
    }
    func write(_ data: Data, to url: URL) throws { try change("write", url) { try live.write(data, to: url) } }
    func contents(_ url: URL) throws -> [String] {
        if terminated { throw Injected() }
        return try live.contents(url)
    }
}

extension ReliabilityHarness {
    // MARK: SHA-256

    static func digest() throws {
        func hex(_ s: String) -> String { ContentDigest.hex(ContentDigest.sha256(Data(s.utf8))) }
        check(hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "SHA-256 of the empty string (FIPS 180-4)")
        check(hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA-256 of \"abc\"")
        check(hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
              == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "SHA-256 of the two-block example")
        let million = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
        check(ContentDigest.hex(ContentDigest.sha256(million)) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
              "SHA-256 of a million a's")
        var pieces = SHA256Hasher()
        for chunk in stride(from: 0, to: million.count, by: 4093) { pieces.update(million.subdata(in: chunk..<min(million.count, chunk + 4093))) }
        check(ContentDigest.hex(pieces.finalize()) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
              "the same, fed in uneven pieces")
    }

    // MARK: failures injected

    static func safekeepingFaults() throws {
        typealias S = AnalysisSafekeeping
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("faults-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let faulty = FaultFileSystem()
        S.fileSystem = faulty
        defer { S.fileSystem = LiveSafekeepingFileSystem(); try? fm.removeItem(at: root) }
        func put(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        func read(_ name: String) -> String? { (try? Data(contentsOf: root.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) } }
        func aside(_ id: UUID, _ name: String) -> String? {
            (try? Data(contentsOf: S.folder(id, root: root).appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) }
        }
        let id = UUID()
        let names = ["\(id).mgpose", "\(id).raw.mgpose", "\(id).motor.json", "\(id).hmr3d"]
        for n in names { try put(n, "old " + n) }
        let record = Data(#"{"note":"old results"}"#.utf8)

        // T02: the third move fails, and moving the first back fails too.
        faulty.fail = { op, from, to in
            (op == "move" && from.lastPathComponent == names[2] && to?.deletingLastPathComponent().lastPathComponent == id.uuidString)
                || (op == "move" && from.lastPathComponent == names[0] && to?.deletingLastPathComponent().path == root.path)
        }
        var outcome: Error?
        do { try S.setAside(id, names: names, record: record, generation: UUID(), root: root) } catch { outcome = error }
        faulty.fail = nil
        check(outcome as? S.SafekeepingError == .rollbackIncomplete([names[0]]), "T02: a set-aside whose rollback fails says which file is still aside")
        check(aside(id, names[0]) == "old " + names[0], "T02: that file is not deleted: still aside, its bytes unchanged")
        check(read(names[1]) == "old " + names[1] && read(names[2]) == "old " + names[2] && read(names[3]) == "old " + names[3],
              "T02: the files that could go back are back")
        check(S.journal(id, root: root)?.state == .staging, "T02: the journal survives (staging: put back at recovery)")
        try S.putBack(id, current: names, root: root)
        check(names.allSatisfy { read($0) == "old " + $0 } && S.verifyRestored(id, root: root), "T02: recovery later puts every file back, byte for byte")
        S.discard(id, root: root)

        // The journal write itself fails: nothing moves, nothing is left behind.
        faulty.fail = { op, _, _ in op == "write" }
        outcome = nil
        do { try S.setAside(id, names: names, record: record, root: root) } catch { outcome = error }
        faulty.fail = nil
        check(outcome != nil && !S.exists(id, root: root) && names.allSatisfy { read($0) == "old " + $0 }, "a journal that cannot be written: nothing moves")

        // Putting back checks every kept file first.
        let j = try S.setAside(id, names: names, record: record, root: root)
        check(j.version == 2 && j.artifacts?.count == names.count && j.artifacts?.allSatisfy { $0.sha256.hasPrefix("sha256:") } == true,
              "version 2 journal: each kept file's size and SHA-256")
        try fm.removeItem(at: S.folder(id, root: root).appendingPathComponent(names[3]))      // lost
        try put(names[0], "new, from the failed analysis")
        outcome = nil
        do { try S.putBack(id, current: names, root: root) } catch { outcome = error }
        check(outcome as? S.SafekeepingError == .missing([names[3]]), "a lost kept file is reported…")
        check(aside(id, names[1]) == "old " + names[1] && read(names[0]) == "new, from the failed analysis",
              "…and nothing is moved or removed")
        check(!S.verifyRestored(id, root: root), "not verified as restored")
        // A file "already back" that is not the one set aside counts as lost too.
        try Data("old \(names[3])".utf8).write(to: S.folder(id, root: root).appendingPathComponent(names[3]))
        try fm.moveItem(at: S.folder(id, root: root).appendingPathComponent(names[2]), to: root.appendingPathComponent(names[2]))
        try put(names[2], "another file of the same name")
        outcome = nil
        do { try S.putBack(id, current: names, root: root) } catch { outcome = error }
        check(outcome as? S.SafekeepingError == .missing([names[2]]), "a file in its place with other bytes is not taken as put back")
        try put(names[2], "old " + names[2])
        // A kept file changed while aside.
        try Data("tampered".utf8).write(to: S.folder(id, root: root).appendingPathComponent(names[1]))
        outcome = nil
        do { try S.putBack(id, current: names, root: root) } catch { outcome = error }
        check(outcome as? S.SafekeepingError == .changed([names[1]]), "a kept file whose bytes changed is not put back")
        try Data("old \(names[1])".utf8).write(to: S.folder(id, root: root).appendingPathComponent(names[1]))
        // A removal that fails half-way through putting back: retried, it finishes.
        try put("\(id).partial.mgpose", "new checkpoint")
        var failedOnce = false
        faulty.fail = { op, url, _ in
            guard !failedOnce, op == "move", url.lastPathComponent == names[1] else { return false }
            failedOnce = true
            return true
        }
        outcome = nil
        do { try S.putBack(id, current: names + ["\(id).partial.mgpose"], root: root) } catch { outcome = error }
        faulty.fail = nil
        check(outcome != nil && S.journal(id, root: root) != nil, "a move that fails while putting back keeps the journal")
        try S.putBack(id, current: names + ["\(id).partial.mgpose"], root: root)
        check(names.allSatisfy { read($0) == "old " + $0 } && read("\(id).partial.mgpose") == nil && S.verifyRestored(id, root: root),
              "putting back again finishes it")
        S.discard(id, root: root)

        // Journals that cannot be used.
        func journalFile(_ for: UUID) -> URL { S.folder(`for`, root: root).appendingPathComponent(S.journalName) }
        func writeJournal(_ j: S.Journal, as owner: UUID) throws {
            try fm.createDirectory(at: S.folder(owner, root: root), withIntermediateDirectories: true)
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            try e.encode(j).write(to: journalFile(owner))
        }
        let other = UUID()
        let base = S.Journal(memoryID: id, state: .staged, files: [names[0]], record: record, created: Date(timeIntervalSince1970: 1_700_000_000))
        var foreign = base; foreign.memoryID = other
        try writeJournal(foreign, as: id)
        try Data("kept".utf8).write(to: S.folder(id, root: root).appendingPathComponent(names[0]))
        try put(names[0], "current")
        outcome = nil
        do { try S.putBack(id, current: names, root: root) } catch { outcome = error }
        if case .invalid = S.status(id, root: root) {} else { check(false, "another memory's journal is invalid") }
        check(outcome as? S.SafekeepingError == .journalInvalid("another memory's journal") && read(names[0]) == "current",
              "another memory's journal: nothing is moved")
        var newer = base; newer.version = 9
        try writeJournal(newer, as: id)
        check(S.status(id, root: root) == .invalid("version 9"), "a newer journal version is left alone")
        var unsafe = base; unsafe.files = ["../album.json"]
        try writeJournal(unsafe, as: id)
        check(S.status(id, root: root) == .invalid("unsafe file name"), "a path in a journal is refused")
        var twice = base; twice.files = [names[0], names[0]]
        try writeJournal(twice, as: id)
        check(S.status(id, root: root) == .invalid("repeated file name"), "a repeated name is refused")
        var wrongIdentity = base; wrongIdentity.artifacts = [S.Artifact(name: names[1], bytes: 1, sha256: "sha256:00")]
        try writeJournal(wrongIdentity, as: id)
        check(S.status(id, root: root) == .invalid("identities do not match the files"), "identities that do not match the files are refused")
        // A version 1 journal (before identities and generations) is still read and put back.
        let v1 = #"{"created":"2026-11-20T10:00:00Z","files":["\#(names[0])"],"memoryID":"\#(id.uuidString)","record":"\#(record.base64EncodedString())","state":"restoring","version":1}"#
        try Data(v1.utf8).write(to: journalFile(id))
        check(S.journal(id, root: root)?.version == 1 && S.journal(id, root: root)?.artifacts == nil, "a version 1 journal is still read")
        try S.putBack(id, current: names, root: root)
        check(read(names[0]) == "kept" && S.verifyRestored(id, root: root), "…and put back")
        S.discard(id, root: root)

        // The recovery rule with generations: "newer" means another committed generation whose files exist.
        let g0 = UUID(), g1 = UUID()
        var staged = base; staged.generation = g0
        typealias C = S.CurrentAnalysis
        check(S.recovery(staged, current: C(hasAnalysis: false, generation: nil, artifactsPresent: false)) == .keep, "staged, album cleared: keep")
        check(S.recovery(staged, current: C(hasAnalysis: true, generation: g1, artifactsPresent: true)) == .discard, "staged, a newer generation committed: drop")
        check(S.recovery(staged, current: C(hasAnalysis: true, generation: g0, artifactsPresent: true)) == .restore,
              "staged, the album still holds the record set aside: put its files back")
        check(S.recovery(staged, current: C(hasAnalysis: true, generation: g1, artifactsPresent: false)) == .restore,
              "staged, results whose files are missing: not taken as newer")
        check(S.recovery(staged, current: C(hasAnalysis: true, generation: nil, artifactsPresent: true)) == .restore,
              "staged, results without a generation while the kept one has one: not taken as newer")
        var legacy = base; legacy.generation = nil
        check(S.recovery(legacy, current: C(hasAnalysis: true, generation: nil, artifactsPresent: true)) == .discard,
              "older records on both sides: the state machine decides (staged + results = newer)")
        check(S.recovery(staged, current: nil) == .discard, "the memory is gone: drop")
    }

    // MARK: termination after every file operation

    /// The album record of the fake video (what LocalStore keeps in album.json).
    struct FakeRecord: Codable, Equatable {
        var analysis: String?
        var generation: UUID?
    }

    static func safekeepingCrashPoints() throws {
        typealias S = AnalysisSafekeeping
        let fm = FileManager.default
        let id = UUID()
        let names = ["\(id).mgpose", "\(id).raw.mgpose", "\(id).motor.json", "\(id).hmr3d", "\(id).hands"]
        let partial = "\(id).partial.mgpose"
        let oldGen = UUID(), newGen = UUID()
        let oldRecord = FakeRecord(analysis: "old", generation: oldGen)
        let newRecord = FakeRecord(analysis: "new", generation: newGen)

        func run(succeed: Bool, terminateAfter: Int?) throws -> (finished: Bool, changes: Int, outcome: String) {
            let root = fm.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: root) }
            let albumURL = root.appendingPathComponent("album.json")
            for n in names.prefix(4) { try Data("old \(n)".utf8).write(to: root.appendingPathComponent(n)) }
            try JSONEncoder().encode(oldRecord).write(to: albumURL)
            let faulty = FaultFileSystem()
            faulty.terminateAfter = terminateAfter
            S.fileSystem = faulty
            func album() -> FakeRecord? { (try? faulty.read(albumURL)).flatMap { try? JSONDecoder().decode(FakeRecord.self, from: $0) } }
            func save(_ r: FakeRecord) -> Bool { (try? faulty.write(JSONEncoder().encode(r), to: albumURL)) != nil }

            // The re-analysis, as LocalStore does it (keepEarlierAnalysis → the quick pass → restore or drop).
            var finished = false
            reanalysis: do {
                guard let earlier = album() else { break reanalysis }
                guard (try? S.setAside(id, names: names, record: JSONEncoder().encode(earlier), generation: earlier.generation, root: root)) != nil else { break reanalysis }
                guard save(FakeRecord()), (try? S.mark(id, .staged, root: root)) != nil else { break reanalysis }
                for n in names.prefix(3) + [partial] {
                    guard (try? faulty.write(Data("new \(n)".utf8), to: root.appendingPathComponent(n))) != nil else { break reanalysis }
                }
                if succeed {
                    guard save(newRecord) else { break reanalysis }
                    S.discard(id, root: root)
                } else {
                    guard (try? S.mark(id, .restoring, root: root)) != nil,
                          (try? S.putBack(id, current: names + [partial], root: root)) != nil,
                          let j = S.journal(id, root: root),
                          let kept = try? JSONDecoder().decode(FakeRecord.self, from: j.record), save(kept) else { break reanalysis }
                    if S.verifyRestored(id, root: root) { S.discard(id, root: root) }
                }
                finished = !faulty.terminated
            }
            let changes = faulty.changes

            // Two launches (LocalStore.recoverKeptAnalyses), on a disk that works.
            S.fileSystem = LiveSafekeepingFileSystem()
            func current() -> S.CurrentAnalysis? {
                guard let r = (try? Data(contentsOf: albumURL)).flatMap({ try? JSONDecoder().decode(FakeRecord.self, from: $0) }) else { return nil }
                return S.CurrentAnalysis(hasAnalysis: r.analysis != nil, generation: r.generation,
                                         artifactsPresent: fm.fileExists(atPath: root.appendingPathComponent(names[0]).path))
            }
            func launch() throws {
                for entry in S.pending(root: root) {
                    guard case .valid(let j) = entry.status else {
                        if entry.empty { S.discard(entry.id, root: root) }
                        continue
                    }
                    switch S.recovery(j, current: current()) {
                    case .discard: S.discard(entry.id, root: root)
                    case .keep: break
                    case .restore:
                        try S.mark(entry.id, .restoring, root: root)
                        try S.putBack(entry.id, current: names + [partial], root: root)
                        try j.record.write(to: albumURL, options: .atomic)
                        if S.verifyRestored(entry.id, root: root) { S.discard(entry.id, root: root) }
                    }
                }
            }
            func snapshot() throws -> [String: Data] {
                var out: [String: Data] = [:]
                let e = fm.enumerator(at: root, includingPropertiesForKeys: nil)
                while let url = e?.nextObject() as? URL {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                        out[url.path.replacingOccurrences(of: root.path, with: "")] = try Data(contentsOf: url)
                    }
                }
                return out
            }
            try launch()
            let afterFirst = try snapshot()
            try launch()
            guard try snapshot() == afterFirst else { return (finished, changes, "second launch changed something") }

            let record = try JSONDecoder().decode(FakeRecord.self, from: Data(contentsOf: albumURL))
            func at(_ dir: URL, _ n: String) -> String? { (try? Data(contentsOf: dir.appendingPathComponent(n))).map { String(decoding: $0, as: UTF8.self) } }
            let kept = S.folder(id, root: root)
            let keptExists = fm.fileExists(atPath: kept.path)
            switch record.analysis {
            case "old":
                guard record == oldRecord, names.prefix(4).allSatisfy({ at(root, $0) == "old \($0)" }), at(root, names[4]) == nil,
                      at(root, partial) == nil, !keptExists else { return (finished, changes, "earlier analysis not whole") }
                return (finished, changes, "earlier")
            case "new":
                guard record == newRecord, names.prefix(3).allSatisfy({ at(root, $0) == "new \($0)" }), !keptExists
                else { return (finished, changes, "new analysis not whole") }
                return (finished, changes, "new")
            case nil:
                // Cleared and staged: the re-analysis is still to come, the earlier one whole in the kept folder.
                guard S.journal(id, root: root)?.state == .staged, names.prefix(4).allSatisfy({ at(kept, $0) == "old \($0)" })
                else { return (finished, changes, "cleared, but the earlier analysis is not kept whole") }
                return (finished, changes, "kept for the re-analysis to come")
            default:
                return (finished, changes, "unknown record")
            }
        }

        for succeed in [false, true] {
            let full = try run(succeed: succeed, terminateAfter: nil)
            check(full.finished && full.outcome == (succeed ? "new" : "earlier"),
                  succeed ? "a re-analysis that works: the new one, nothing kept" : "a re-analysis that fails: the earlier one back, nothing kept")
            var outcomes: [String: Int] = [:]
            for k in 0...full.changes {
                let r = try run(succeed: succeed, terminateAfter: k)
                guard ["earlier", "new", "kept for the re-analysis to come"].contains(r.outcome) else {
                    check(false, "terminated after \(k) of \(full.changes) changes (\(succeed ? "working" : "failing") re-analysis): \(r.outcome)")
                    return
                }
                outcomes[r.outcome, default: 0] += 1
            }
            check(true, "T10: \(succeed ? "working" : "failing") re-analysis terminated after each of its \(full.changes) file changes, launched twice: "
                  + outcomes.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ") + "; never lost, second launch idempotent")
        }
    }
}
