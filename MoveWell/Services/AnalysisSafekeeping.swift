// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Analysing a video again (the person's "Analyse again", or automatically after a pose-engine update) used to delete
// its pose files and clear its results first, so a new analysis that failed — or an app closed half-way — left the
// video with nothing. Now the earlier analysis is set aside, not deleted, until the new one is saved:
//
//   previous/<memory id>/journal.json   what was set aside and how far the change got
//   previous/<memory id>/<files>        the earlier pose tracks, checkpoints, 3D and hand tracks, observations
//
// The journal is written (atomically) before any file moves, and its state says what may be done with it after a
// crash at any point (LocalStore.recoverKeptAnalyses, at launch):
//
//   staging    files are being moved aside; the album may still hold the earlier results → put everything back
//   staged     moved aside and the album cleared; the new analysis is pending or running → keep, unless the album
//              holds a newer committed analysis (saved just before a crash) → discard
//   restoring  the new analysis failed, or setting aside could not be finished → finish putting it back
//
// The rules that keep a kept analysis from being lost (DATA_RECOVERY_CONTRACT.md):
//   - Nothing kept is deleted until it is verifiably back in place (`verifyRestored`) or superseded by a newer
//     committed analysis whose files exist. A rollback that fails is an error that leaves the journal and every file
//     still aside where they are; it is never cleaned up as if it had worked.
//   - The journal is checked before anything moves: its version, that it is this memory's, plain unique file names.
//     Version 2 journals also record each kept file's size and SHA-256; putting back checks them, so a file missing
//     from the folder counts as already back only if the one in its place is the same bytes.
//   - Putting back first checks that every kept file is available (aside, or back and unchanged), then changes files.
//   - "Newer" means a different committed analysis generation (Memory.analysisGeneration), not merely that the album
//     shows some analysis. Records from before generations existed fall back to the state machine (see `recovery`).
//
// File operations go through `fileSystem`, which the reliability checks replace with one that fails or "crashes" at
// a chosen operation. Only file names inside the album folder are ever used (no paths from the journal). Foundation
// only: Checks/linux/reliability_main.swift exercises every crash point and the double failures.

import Foundation

/// The file operations the kept analysis uses (replaced in the reliability checks to inject failures).
protocol SafekeepingFileSystem {
    func fileExists(_ url: URL) -> Bool
    func createDirectory(_ url: URL) throws
    func move(_ from: URL, to: URL) throws
    func remove(_ url: URL) throws
    func read(_ url: URL) throws -> Data
    /// Atomic.
    func write(_ data: Data, to url: URL) throws
    func contents(_ url: URL) throws -> [String]
}

struct LiveSafekeepingFileSystem: SafekeepingFileSystem {
    func fileExists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    func createDirectory(_ url: URL) throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    func move(_ from: URL, to: URL) throws { try FileManager.default.moveItem(at: from, to: to) }
    func remove(_ url: URL) throws { try FileManager.default.removeItem(at: url) }
    func read(_ url: URL) throws -> Data { try Data(contentsOf: url) }
    func write(_ data: Data, to url: URL) throws { try data.write(to: url, options: .atomic) }
    func contents(_ url: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path) }
}

enum AnalysisSafekeeping {
    static let directory = "previous"
    static let journalName = "journal.json"
    /// Journal versions this build reads (1: before file identities and generations).
    static let readableVersions: ClosedRange<Int> = 1...2
    static let currentVersion = 2

    /// Replaced only by the reliability checks.
    nonisolated(unsafe) static var fileSystem: any SafekeepingFileSystem = LiveSafekeepingFileSystem()

    enum State: String, Codable, Sendable { case staging, staged, restoring }

    /// A kept file's identity: what must be back, byte for byte.
    struct Artifact: Codable, Equatable, Sendable {
        var name: String
        var bytes: Int
        var sha256: String
    }

    struct Journal: Codable, Equatable, Sendable {
        var version = AnalysisSafekeeping.currentVersion
        var memoryID: UUID
        var state: State
        /// The files that were set aside (names in the album folder).
        var files: [String]
        /// The memory's album record as it was (JSON): its results come back from here.
        var record: Data
        var created: Date
        /// Version 2: size and SHA-256 of each file set aside.
        var artifacts: [Artifact]?
        /// Version 2: the committed analysis generation of the record set aside (nil: an older record without one).
        var generation: UUID?
    }

    enum SafekeepingError: Error, Equatable, LocalizedError {
        /// A kept folder exists already (the caller keeps, restores or drops it first).
        case folderExists
        /// There is no journal, or it cannot be read.
        case journalUnreadable
        /// The journal is readable but not usable: another memory's, a newer version, unsafe or repeated names.
        case journalInvalid(String)
        /// Setting aside failed and some files could not be moved back: they are still in the kept folder, with the
        /// journal (state staging), and go back at the next recovery.
        case rollbackIncomplete([String])
        /// Kept files that are neither in the kept folder nor back in place unchanged: nothing was moved.
        case missing([String])
        /// Kept files whose bytes are not the ones set aside: nothing was moved.
        case changed([String])

        var errorDescription: String? {
            switch self {
            case .folderExists: return "kept analysis folder exists"
            case .journalUnreadable: return "kept analysis journal unreadable"
            case .journalInvalid(let why): return "kept analysis journal invalid: \(why)"
            case .rollbackIncomplete(let n): return "set-aside rollback incomplete: \(n.joined(separator: ", "))"
            case .missing(let n): return "kept files missing: \(n.joined(separator: ", "))"
            case .changed(let n): return "kept files changed: \(n.joined(separator: ", "))"
            }
        }
    }

    // MARK: what to do at launch

    enum Recovery: Equatable, Sendable { case restore, keep, discard }

    /// What the album holds for the memory now.
    struct CurrentAnalysis: Equatable, Sendable {
        /// The album record has analysis results (pose data, an estimator, a report).
        var hasAnalysis: Bool
        /// Its committed analysis generation (nil for results saved before generations existed).
        var generation: UUID?
        /// The files those results need are present (the pose track).
        var artifactsPresent: Bool
    }

    /// What to do with a kept analysis, from its journal and what the album holds now (nil: the memory is gone).
    static func recovery(_ journal: Journal, current: CurrentAnalysis?) -> Recovery {
        guard let current else { return .discard }
        switch journal.state {
        case .staging, .restoring: return .restore
        case .staged:
            guard current.hasAnalysis else { return .keep }                  // the new analysis is still to come
            guard current.artifactsPresent else { return .restore }          // results without their files: put back
            if let now = current.generation {
                return now == journal.generation ? .restore : .discard       // same record, its files aside → restore
            }
            // An older record without a generation: in `staged` the album was cleared on disk before, so results there
            // now were saved later — unless the kept record has a generation (then it cannot be older: put back).
            return journal.generation == nil ? .discard : .restore
        }
    }

    /// Recovery from the journal's state alone (records without generations; kept for the older checks).
    static func recovery(_ state: State, memoryExists: Bool, memoryHasAnalysis: Bool) -> Recovery {
        let j = Journal(memoryID: UUID(), state: state, files: [], record: Data(), created: Date())
        return recovery(j, current: memoryExists ? CurrentAnalysis(hasAnalysis: memoryHasAnalysis, generation: nil, artifactsPresent: true) : nil)
    }

    // MARK: reading

    static func folder(_ id: UUID, root: URL) -> URL {
        root.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    static func exists(_ id: UUID, root: URL) -> Bool { fileSystem.fileExists(folder(id, root: root)) }

    enum JournalStatus: Equatable, Sendable {
        /// No journal file.
        case none
        case valid(Journal)
        /// A journal file that cannot be used (unreadable, or checks failed): left alone.
        case invalid(String)
    }

    static func status(_ id: UUID, root: URL) -> JournalStatus {
        let url = folder(id, root: root).appendingPathComponent(journalName)
        guard fileSystem.fileExists(url) else { return .none }
        guard let data = try? fileSystem.read(url) else { return .invalid("unreadable") }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let j = try? d.decode(Journal.self, from: data) else { return .invalid("not a journal") }
        if let why = problem(j, id: id) { return .invalid(why) }
        return .valid(j)
    }

    /// The journal, if there is a usable one.
    static func journal(_ id: UUID, root: URL) -> Journal? {
        if case .valid(let j) = status(id, root: root) { return j }
        return nil
    }

    /// Why a decoded journal cannot be used for this memory (nil: it can).
    static func problem(_ j: Journal, id: UUID) -> String? {
        guard readableVersions.contains(j.version) else { return "version \(j.version)" }
        guard j.memoryID == id else { return "another memory's journal" }
        guard j.files.allSatisfy(safe) else { return "unsafe file name" }
        guard Set(j.files).count == j.files.count else { return "repeated file name" }
        if let a = j.artifacts {
            guard Set(a.map(\.name)) == Set(j.files), a.count == j.files.count else { return "identities do not match the files" }
            guard a.allSatisfy({ $0.bytes >= 0 && $0.sha256.hasPrefix(ContentDigest.prefix) }) else { return "malformed identity" }
        }
        return nil
    }

    // MARK: changing

    /// Sets aside the named files that exist, with the album record, in a new folder (an existing one is refused: the
    /// caller drops, keeps or restores it first). The journal comes first. If a move fails, the files moved so far go
    /// back and the folder is removed, and the error is thrown: nothing has changed. If one of those moves back fails
    /// too, nothing is removed: the journal (staging) and the files still aside stay, and `rollbackIncomplete` is
    /// thrown, so they go back at the next recovery.
    @discardableResult
    static func setAside(_ id: UUID, names: [String], record: Data, generation: UUID? = nil, root: URL,
                         now: Date = Date()) throws -> Journal {
        let fs = fileSystem
        let dir = folder(id, root: root)
        guard !fs.fileExists(dir) else { throw SafekeepingError.folderExists }
        var seen = Set<String>()
        let present = names.filter { safe($0) && seen.insert($0).inserted && fs.fileExists(root.appendingPathComponent($0)) }
        var artifacts: [Artifact] = []
        for name in present { artifacts.append(try identity(root.appendingPathComponent(name), name: name)) }
        try fs.createDirectory(dir)
        // Whole seconds: the journal keeps ISO 8601 dates, so what is returned is what is read back.
        let created = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        let journal = Journal(memoryID: id, state: .staging, files: present, record: record, created: created,
                              artifacts: artifacts, generation: generation)
        var moved: [String] = []
        do {
            try write(journal, id: id, root: root)
            for name in present {
                try fs.move(root.appendingPathComponent(name), to: dir.appendingPathComponent(name))
                moved.append(name)
            }
        } catch {
            var stuck: [String] = []
            for name in moved.reversed() {
                do { try fs.move(dir.appendingPathComponent(name), to: root.appendingPathComponent(name)) }
                catch { stuck.append(name) }
            }
            guard stuck.isEmpty else { throw SafekeepingError.rollbackIncomplete(stuck.reversed()) }
            removeFolderHoldingNoKeptFiles(id, root: root)
            throw error
        }
        return journal
    }

    static func mark(_ id: UUID, _ state: State, root: URL) throws {
        guard case .valid(var j) = status(id, root: root) else { throw SafekeepingError.journalUnreadable }
        guard j.state != state else { return }
        j.state = state
        try write(j, id: id, root: root)
    }

    /// Puts the earlier files back where they were. `current` names the files the new analysis may have written: those
    /// the earlier analysis did not have are removed, and kept files replace any newer one of the same name. A kept
    /// file no longer in the folder counts as already back (an interrupted earlier attempt) only if the file in its
    /// place is the one set aside (version 2; version 1 journals can only check that it exists). Before anything
    /// changes, every kept file must be available; otherwise `missing` / `changed` is thrown and nothing moves.
    /// Idempotent.
    static func putBack(_ id: UUID, current: [String], root: URL) throws {
        let j: Journal
        switch status(id, root: root) {
        case .valid(let found): j = found
        case .none: throw SafekeepingError.journalUnreadable
        case .invalid(let why): throw SafekeepingError.journalInvalid(why)
        }
        let fs = fileSystem
        let dir = folder(id, root: root)
        let identities = Dictionary((j.artifacts ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var missing: [String] = [], changed: [String] = []
        for name in j.files {
            let aside = dir.appendingPathComponent(name), target = root.appendingPathComponent(name)
            if fs.fileExists(aside) {
                if let a = identities[name], !matches(aside, a) { changed.append(name) }
            } else if !fs.fileExists(target) {
                missing.append(name)
            } else if let a = identities[name], !matches(target, a) {
                missing.append(name)                                     // what is there is not the earlier file
            }
        }
        guard missing.isEmpty else { throw SafekeepingError.missing(missing) }
        guard changed.isEmpty else { throw SafekeepingError.changed(changed) }
        let kept = Set(j.files)
        for name in current where safe(name) && !kept.contains(name) {
            let url = root.appendingPathComponent(name)
            if fs.fileExists(url) { try fs.remove(url) }
        }
        for name in j.files {
            let aside = dir.appendingPathComponent(name)
            guard fs.fileExists(aside) else { continue }                // already back (checked above)
            let target = root.appendingPathComponent(name)
            if fs.fileExists(target) { try fs.remove(target) }
            try fs.move(aside, to: target)
        }
    }

    /// Every kept file is back in place (and, for version 2, unchanged) and none is left in the kept folder: only then
    /// may the folder be discarded after a restore.
    static func verifyRestored(_ id: UUID, root: URL) -> Bool {
        guard let j = journal(id, root: root) else { return false }
        let fs = fileSystem
        let dir = folder(id, root: root)
        let identities = Dictionary((j.artifacts ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return j.files.allSatisfy { name in
            let target = root.appendingPathComponent(name)
            return !fs.fileExists(dir.appendingPathComponent(name)) && fs.fileExists(target)
                && (identities[name].map { matches(target, $0) } ?? true)
        }
    }

    /// The kept analysis is no longer needed: verified back in place, superseded by a newer committed analysis, or its
    /// memory deleted. The caller decides which; nothing here checks.
    static func discard(_ id: UUID, root: URL) {
        let dir = folder(id, root: root)
        if fileSystem.fileExists(dir) { try? fileSystem.remove(dir) }
    }

    /// Every kept analysis in the album folder: its journal status, and whether the folder holds nothing but a journal.
    static func pending(root: URL) -> [(id: UUID, status: JournalStatus, empty: Bool)] {
        let base = root.appendingPathComponent(directory, isDirectory: true)
        guard let names = try? fileSystem.contents(base) else { return [] }
        return names.compactMap { name in
            guard let id = UUID(uuidString: name) else { return nil }
            let contents = (try? fileSystem.contents(folder(id, root: root))) ?? []
            return (id, status(id, root: root), contents.filter { $0 != journalName }.isEmpty)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    // MARK: private

    /// A plain file name in the album folder: no path, no parent, nothing hidden.
    static func safe(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && name != "." && name != ".." && !name.hasPrefix(".")
            && !name.contains("\0")
    }

    private static func identity(_ url: URL, name: String) throws -> Artifact {
        let data = try fileSystem.read(url)
        return Artifact(name: name, bytes: data.count, sha256: ContentDigest.sha256Hex(data))
    }

    private static func matches(_ url: URL, _ a: Artifact) -> Bool {
        guard let data = try? fileSystem.read(url) else { return false }
        return data.count == a.bytes && ContentDigest.sha256Hex(data) == a.sha256
    }

    /// After a set-aside rolled back completely: the folder holds at most the journal.
    private static func removeFolderHoldingNoKeptFiles(_ id: UUID, root: URL) {
        let dir = folder(id, root: root)
        guard let contents = try? fileSystem.contents(dir), contents.allSatisfy({ $0 == journalName }) else { return }
        try? fileSystem.remove(dir)
    }

    private static func write(_ j: Journal, id: UUID, root: URL) throws {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        try fileSystem.write(e.encode(j), to: folder(id, root: root).appendingPathComponent(journalName))
    }
}
